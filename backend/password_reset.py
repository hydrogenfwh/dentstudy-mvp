"""Support-initiated password resets. Issuance is never an HTTP operation."""
import hashlib
from pathlib import Path
import re
import secrets
import time

PATH = '/v1/auth/reset-password'
TTL = 30 * 60


def initialize(db):
    db.execute('''CREATE TABLE IF NOT EXISTS password_resets(
        user_id TEXT PRIMARY KEY NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        token_hash TEXT UNIQUE,
        expires_at INTEGER NOT NULL,
        completed_at INTEGER,
        CHECK ((token_hash IS NULL) = (completed_at IS NOT NULL)))''')


def _digest(token):
    return hashlib.sha256(token.encode('ascii')).hexdigest()


def issue(db, email):
    """Pass the result directly to the registered mailbox via a trusted mailer."""
    db.execute('BEGIN IMMEDIATE')
    row = db.execute('SELECT id FROM users WHERE email=?', (email,)).fetchone()
    if not row:
        raise ValueError('No registered recipient')
    token = secrets.token_urlsafe(32)
    db.execute('''INSERT INTO password_resets(user_id,token_hash,expires_at)
                  VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET
                    token_hash=excluded.token_hash, expires_at=excluded.expires_at,
                    completed_at=NULL''', (row[0], _digest(token), int(time.time()) + TTL))
    db.commit()
    return token


def redeem(db, data, password_hash):
    token, password = data.get('token'), data.get('password')
    if not isinstance(token, str) or not re.fullmatch(r'[A-Za-z0-9_-]{43}', token):
        return 'invalid_link'
    if (not isinstance(password, str) or not 10 <= len(password) <= 200
            or re.search(r'[\ud800-\udfff]', password)):
        return 'invalid_password'
    digest = _digest(token)
    # Invalid requests never trigger a password derivation or acquire a write lock.
    row = db.execute('''SELECT user_id FROM password_resets
                        WHERE token_hash=? AND expires_at>? AND completed_at IS NULL''',
                     (digest, int(time.time()))).fetchone()
    if not row:
        return 'invalid_link'
    salt = secrets.token_hex(16)
    encoded = password_hash(password, salt)
    db.execute('BEGIN IMMEDIATE')
    now = int(time.time())
    # Recheck under the write lock. A second visit, a replacement link, or expiry
    # while hashing must not mutate the account. The caller rolls back on errors.
    used = db.execute('''UPDATE password_resets SET token_hash=NULL, completed_at=?
                         WHERE user_id=? AND token_hash=? AND expires_at>?
                           AND completed_at IS NULL''', (now, row[0], digest, now))
    if used.rowcount != 1:
        db.rollback()
        return 'invalid_link'
    changed = db.execute('UPDATE users SET salt=?,password=? WHERE id=?',
                         (salt, encoded, row[0]))
    if changed.rowcount != 1:
        db.rollback()
        return 'invalid_link'
    db.execute('DELETE FROM sessions WHERE user_id=?', (row[0],))
    db.commit()
    return None


def page(handler):
    nonce = secrets.token_urlsafe(24)
    html = Path(__file__).with_suffix('.html').read_text(encoding='utf-8')
    data = html.replace('__NONCE__', nonce).encode('utf-8')
    handler.send_response(200)
    handler.send_header('Content-Type', 'text/html; charset=utf-8')
    handler.send_header('Content-Length', str(len(data)))
    handler.send_header('X-Robots-Tag', 'noindex, nofollow, noarchive')
    handler.send_header('Cache-Control', 'no-store')
    handler.send_header('X-Content-Type-Options', 'nosniff')
    handler.send_header('X-Frame-Options', 'DENY')
    handler.send_header('Referrer-Policy', 'no-referrer')
    handler.send_header('Content-Security-Policy',
                        f"default-src 'none'; script-src 'nonce-{nonce}'; style-src 'nonce-{nonce}'; "
                        "connect-src 'self'; frame-ancestors 'none'; form-action 'none'; base-uri 'none'")
    handler.end_headers()
    handler.wfile.write(data)
