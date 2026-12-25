"""Email-only password recovery. This module never returns credentials to a client."""
from contextlib import closing
from email.message import EmailMessage
from email.utils import formatdate, make_msgid
import hashlib
import hmac
import html
import json
import logging
import os
from pathlib import Path
import re
import secrets
import smtplib
import sqlite3
import ssl
import stat
import threading
import time

import password_reset


PATH = '/v1/auth/forgot-password'
_LINK = 'https://dentstudy.uno/api' + password_reset.PATH + '#'
_WAKE = threading.Event()
_RETRIES = (10, 30, 90, 180)
_LOG = logging.getLogger('dentstudy.recovery')


def config():
    """Read on each request so a verified rotation never needs a service restart."""
    path = Path(os.environ.get('DENTSTUDY_RESET_MAIL_FILE', '/etc/dentstudy/reset-mail.json'))
    try:
        with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW), 'rb') as f:
            info = os.fstat(f.fileno())
            if (not stat.S_ISREG(info.st_mode) or info.st_mode & 0o077
                    or info.st_uid not in (os.geteuid(), 0) or info.st_size > 4096):
                return None
            data = json.load(f)
        if (re.fullmatch(r'[a-z0-9.]+@gmail\.com', data['sender'])
                and re.fullmatch(r'[A-Za-z0-9]{16}', data['app_password'])
                and re.fullmatch(r'[a-f0-9]{64}', data['rate_key'])):
            return data
    except (OSError, TypeError, KeyError, ValueError):
        return None


def initialize(db):
    db.execute('''CREATE TABLE IF NOT EXISTS reset_mail_jobs(
        user_id TEXT PRIMARY KEY NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        job_id TEXT UNIQUE NOT NULL, created INTEGER NOT NULL,
        due INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0)''')
    db.execute('''CREATE TABLE IF NOT EXISTS reset_mail_limits(
        bucket TEXT NOT NULL, stamp INTEGER NOT NULL)''')
    db.execute('''CREATE INDEX IF NOT EXISTS reset_mail_bucket
                  ON reset_mail_limits(bucket,stamp)''')
    db.execute('''CREATE TRIGGER IF NOT EXISTS reset_mail_cancel_on_change
                  AFTER UPDATE OF password,email ON users BEGIN
                    DELETE FROM reset_mail_jobs WHERE user_id=OLD.id;
                  END''')


def valid_email(address):
    # Only a single mailbox, never a header or a list of recipients.
    return (isinstance(address, str) and len(address) <= 254 and '..' not in address
            and bool(re.fullmatch(r"[a-z0-9!#$%&'*+/=?^_~|{}.-]{1,64}@[a-z0-9-]+(?:\.[a-z0-9-]+)+",
                                  address)))


def request(db, address, requester):
    """Identical responses for existing, missing and rate-limited accounts."""
    if not isinstance(address, str) or '\n' in address or '\r' in address:
        return 400, {'error': 'invalid_email'}
    address = address.strip().lower()
    if not valid_email(address):
        return 400, {'error': 'invalid_email'}
    cfg = config()
    if not cfg:
        return 503, {'error': 'mail_unavailable'}

    def keyed(value):
        return hmac.digest(cfg['rate_key'].encode(), value.encode(), 'sha256').hex()

    now = int(time.time())
    ip, inbox = keyed('ip:' + requester), keyed('mail:' + address)
    ok = 200, {'ok': True}
    db.execute('BEGIN IMMEDIATE')
    db.execute('DELETE FROM reset_mail_limits WHERE stamp<=?', (now - 86400,))

    def at_limit(key, window, count):
        return db.execute('SELECT count(*) FROM reset_mail_limits WHERE bucket=? AND stamp>?',
                          (key, now - window)).fetchone()[0] >= count

    if (at_limit(ip, 900, 12) or at_limit('*', 3600, 600)
            or at_limit(inbox, 60, 1) or at_limit(inbox, 3600, 5)):
        db.commit()
        return ok
    db.executemany('INSERT INTO reset_mail_limits VALUES(?,?)',
                   [(key, now) for key in (ip, inbox, '*')])
    if not at_limit('outgoing', 86400, 350):
        # Nothing from the request controls the destination, link host or mail body.
        inserted = db.execute('''INSERT OR IGNORE INTO reset_mail_jobs(user_id,job_id,created,due)
            SELECT id,?,?,? FROM users WHERE email=?''',
                              (secrets.token_hex(16), now, now, address))
        if inserted.rowcount:
            db.execute('INSERT INTO reset_mail_limits VALUES(?,?)', ('outgoing', now))
    db.commit()
    _WAKE.set()
    return ok


def letter(sender, recipient, nickname, token):
    name = ' '.join((nickname or '').split())[:40]
    # Names are untrusted profile content. Prevent links or controls in the greeting.
    if not name or not re.fullmatch(r'[\w \-·]+', name):
        name = '同学'
    link = _LINK + token
    greeting = f'{name}，您好！'
    intro = '我们收到了您在 DENTSTUDY 的密码重置申请。请点击下方链接，为您的学习账号设置新密码。'
    validity = '本链接 30 分钟内有效，仅可使用一次。保存新密码后，请在各设备上重新登录。您的学习记录和会员权益会保留。'
    safety = '如果您没有申请重置密码，请忽略这封邮件，原密码依然有效。请勿将链接转发给他人。'
    message = EmailMessage()
    message['From'] = f'DENTSTUDY <{sender}>'
    message['To'] = recipient
    message['Subject'] = 'DENTSTUDY · 重置您的登录密码'
    message['Date'] = formatdate(localtime=False)
    message['Message-ID'] = make_msgid(domain='dentstudy.uno')
    message['Auto-Submitted'] = 'auto-generated'
    message.set_content('\n\n'.join([greeting, intro, link, validity, safety,
                                      '祝您学习顺利，备考顺心！', 'DENTSTUDY 团队']))
    message.add_alternative(f"""<!doctype html><html lang="zh-CN"><body>
<div style="max-width:520px;margin:auto;padding:28px 20px;font:16px/1.8 sans-serif;color:#183e3b">
<div style="color:#086c63;font-size:19px;font-weight:bold;letter-spacing:1.5px">DENTSTUDY</div>
<p style="margin-top:28px">{html.escape(greeting)}</p>
<p>{intro}</p>
<p style="margin:24px 0"><a href="{link}" style="display:inline-block;padding:10px 26px;background:#076e64;color:#fff;border-radius:10px;text-decoration:none">设置新密码</a></p>
<p>{validity}</p><p>{safety}</p>
<p style="margin-top:24px">祝您学习顺利，备考顺心！</p><p>DENTSTUDY 团队</p>
<div style="border-top:1px solid #dfebe8;color:#58716f;font-size:13px;padding-top:16px;overflow-wrap:anywhere">
若按钮无法打开，请复制完整链接到浏览器<br><a href="{link}" style="color:#086c63;word-break:break-all">{link}</a>
</div></div></body></html>""", subtype='html')
    return message


def send(cfg, message):
    """TLS and Google authentication are mandatory. No SMTP debug output."""
    with closing(smtplib.SMTP('smtp.gmail.com', 587, timeout=12)) as client:
        client.starttls(context=ssl.create_default_context())
        client.login(cfg['sender'], cfg['app_password'])
        client.send_message(message, from_addr=cfg['sender'],
                            to_addrs=[message['To'].addresses[0].addr_spec])


def deliver_one(connect):
    now = int(time.time())
    with closing(connect()) as db:
        if not db.execute('SELECT 1 FROM reset_mail_jobs WHERE due<=? LIMIT 1', (now,)).fetchone():
            return False
        cfg = config()
        if not cfg:
            return False
        # Claim a single delivery. No DB lock is held during network I/O.
        db.execute('BEGIN IMMEDIATE')
        db.execute('DELETE FROM reset_mail_jobs WHERE created<=?', (now - 900,))
        row = db.execute('''SELECT j.job_id,j.user_id,j.attempts,u.email,p.nickname
            FROM reset_mail_jobs j JOIN users u ON u.id=j.user_id
            LEFT JOIN profiles p ON p.user_id=u.id
            WHERE j.due<=? ORDER BY j.due LIMIT 1''', (now,)).fetchone()
        if not row:
            db.commit()
            return False
        job, uid, attempts, recipient, nickname = row
        db.execute('UPDATE reset_mail_jobs SET due=?, attempts=attempts+1 WHERE job_id=?',
                   (now + 180, job))
        db.commit()
    token = secrets.token_urlsafe(32)
    try:
        if not valid_email(recipient):
            raise ValueError('Invalid recipient')
        send(cfg, letter(cfg['sender'], recipient, nickname, token))
    except (OSError, smtplib.SMTPException, ValueError) as exc:
        transient = (not isinstance(exc, (ValueError, smtplib.SMTPRecipientsRefused))
                     and getattr(exc, 'smtp_code', 400) < 500)
        retry = transient and attempts < len(_RETRIES)
        _LOG.warning('Recovery mail error (%s), retry=%s', type(exc).__name__, retry)
        with closing(connect()) as db:
            if retry:
                db.execute('UPDATE reset_mail_jobs SET due=? WHERE job_id=?',
                           (int(time.time()) + _RETRIES[attempts], job))
            else:
                db.execute('DELETE FROM reset_mail_jobs WHERE job_id=?', (job,))
            db.commit()
        return True
    with closing(connect()) as db:
        db.execute('BEGIN IMMEDIATE')
        # Activate only after Gmail accepts the email. A concurrent password
        # change or account deletion cancels the job, including during SMTP.
        if db.execute('DELETE FROM reset_mail_jobs WHERE job_id=? AND user_id=?',
                      (job, uid)).rowcount:
            db.execute('''INSERT INTO password_resets(user_id,token_hash,expires_at)
                          VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET
                          token_hash=excluded.token_hash, expires_at=excluded.expires_at,
                          completed_at=NULL''',
                       (uid, hashlib.sha256(token.encode()).hexdigest(),
                        int(time.time()) + password_reset.TTL))
        db.commit()
    return True


def worker(connect):
    while True:
        _WAKE.clear()
        try:
            if deliver_one(connect):
                continue
        except Exception as exc:
            _LOG.error('Recovery worker unavailable (%s)', type(exc).__name__)
        _WAKE.wait(15)
