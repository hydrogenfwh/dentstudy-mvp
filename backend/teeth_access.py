"""Restricted same-origin tooth viewer. No application bearer is exposed to the viewer."""
from datetime import datetime, timezone
import hashlib
import hmac
import json
import math
from pathlib import Path
import re
import secrets
import time
from urllib.parse import urlsplit

_ROOT = Path(__file__).resolve().parent / 'teeth_private'
_KEY = secrets.token_bytes(32)  # This deployment uses one ThreadingHTTPServer process.
_NAME = '__Secure-ds_teeth'
_PREFIX = '/v1/teeth/'
_ASSETS = {
    'models/16.1050137a08d3.bin', 'models/21.4939d378acb1.bin',
    'models/22.b262cc02f9c7.bin', 'models/35.4dd6519a81a6.bin',
    'models/44.19711fc20aa6.bin',
    'preview/16.68946833e1c1.bin', 'preview/21.03f6b42a5a7b.bin',
    'preview/22.f5948d7e859f.bin', 'preview/35.fc4bd02f0524.bin',
    'preview/44.f87a5966ebaf.bin',
} | {f'images/{tooth}-{view}.png' for tooth in ('16', '21', '22', '35', '44')
     for view in ('layers', 'view0', 'view1', 'view2', 'view3', 'view4')}


def _same_origin(headers, *, issue=False):
    """Never let an unrelated site trigger a viewer login, switch or logout."""
    site = headers.get('Sec-Fetch-Site', '')
    if site and site != 'same-origin':
        return False
    origin = headers.get('Origin')
    referrer = headers.get('Referer')
    if origin or referrer:
        host = headers.get('Host', '').lower()
        if not host or (origin and origin.lower() != 'https://' + host):
            return False
        if referrer:
            try:
                ref = urlsplit(referrer)
            except ValueError:
                return False
            if ref.scheme != 'https' or ref.netloc.lower() != host:
                return False
    return bool(site or origin or referrer or not issue)


def _sign(digest):
    return hmac.digest(_KEY, digest.encode('ascii'), 'sha256').hex()


def cookie(handler, token=None):
    if not _same_origin(handler.headers, issue=True):
        return None
    value = ''
    if token:
        digest = hashlib.sha256(token.encode()).hexdigest()
        value = digest + '.' + _sign(digest)
    age = 30 * 86400 if token else 0
    return (f'{_NAME}={value}; Max-Age={age}; Path=/api/v1/teeth/; '
            'Secure; HttpOnly; SameSite=Strict')


def from_bearer(handler):
    return cookie(handler, handler.headers.get('Authorization', '').removeprefix('Bearer '))


def _digest(headers):
    found = [v.strip().partition('=')[2] for v in headers.get('Cookie', '').split(';')
             if v.strip().startswith(_NAME + '=')]
    if len(found) != 1 or not re.fullmatch(r'[a-f0-9]{64}\.[a-f0-9]{64}', found[0]):
        return None
    digest, tag = found[0].split('.')
    if hmac.compare_digest(_sign(digest), tag):
        return digest
    return None


def _access(db, headers):
    guest = dict(vip=False, loggedIn=False, remainingSeconds=0, userId=None)
    digest = _digest(headers)
    if not digest:
        return guest
    now = time.time()
    utc = datetime.fromtimestamp(now, timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')
    # Same active predicate as Handler.profile. One snapshot ties the current
    # session, entitlement and its expiry together even during a status change.
    row = db.execute("""SELECT s.user_id, s.expires, v.user_id AS vip_uid, v.expires_at
        FROM sessions s LEFT JOIN vip_memberships v ON v.user_id=s.user_id
            AND v.status='active' AND (v.expires_at IS NULL OR v.expires_at>?)
        WHERE s.token=? AND s.expires>?""", (utc, digest, now)).fetchone()
    if not row:
        return guest
    seconds = 0
    if row['vip_uid'] is not None:
        deadline = row['expires']
        if row['expires_at'] is not None:
            try:
                expiry = datetime.fromisoformat(row['expires_at'].replace('Z', '+00:00'))
                if expiry.tzinfo is None:
                    raise ValueError
                deadline = min(deadline, expiry.timestamp())
            except (TypeError, ValueError, OverflowError, OSError):
                deadline = now
        seconds = max(0, math.ceil(deadline - time.time()))
    return dict(vip=seconds > 0, loggedIn=True, remainingSeconds=seconds, userId=row['user_id'])


def _send(handler, status, body, mime='application/json; charset=utf-8'):
    if isinstance(body, dict):
        body = json.dumps(body).encode()
    handler.send_response(status)
    handler.send_header('Content-Type', mime)
    handler.send_header('Content-Length', str(len(body)))
    handler.send_header('Cache-Control', 'private, no-store')
    handler.send_header('Vary', 'Cookie')
    handler.send_header('Cross-Origin-Resource-Policy', 'same-origin')
    handler.send_header('X-Content-Type-Options', 'nosniff')
    handler.end_headers()
    handler.wfile.write(body)


def serve(handler, db):
    key = handler.path.partition('?')[0].removeprefix(_PREFIX)
    if key != 'access' and key not in _ASSETS:
        return _send(handler, 404, {'error': 'not_found'})
    if not _same_origin(handler.headers):
        return _send(handler, 403, {'error': 'same_origin_only'})
    state = _access(db, handler.headers)
    if key == 'access':
        return _send(handler, 200, state)
    expected = handler.headers.get('X-DentStudy-User')
    if not state['vip'] or (expected is not None and expected != state['userId']):
        return _send(handler, 403, {'error': 'vip_required'})
    file = _ROOT / key
    try:
        if file.resolve(strict=True) != file or not file.is_file():
            return _send(handler, 404, {'error': 'not_found'})
        data = file.read_bytes()
    except (OSError, RuntimeError):
        return _send(handler, 404, {'error': 'not_found'})
    mime = 'image/png' if key.endswith('.png') else 'application/octet-stream'
    return _send(handler, 200, data, mime)
