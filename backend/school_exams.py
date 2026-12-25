"""Serve recalled exam documents from a private, content-addressed archive."""
from datetime import datetime
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import re
from threading import Lock
from urllib.parse import urlsplit
from zoneinfo import ZoneInfo

PREFIX = '/v1/school-exams/'
ARCHIVE = Path(__file__).resolve().parent / 'school_private' / 'exams.json'
BEIJING = ZoneInfo('Asia/Shanghai')
_LOCK = Lock()


@lru_cache(maxsize=1)
def _load(path, revision):
    # Cache immutable source data only. An atomic archive replacement changes
    # the revision even if the new file has the same size and timestamp.
    data = json.loads(path.read_text(encoding='utf-8'))
    if not isinstance(data, dict):
        raise ValueError('Invalid archive')
    exams = {}
    for key, record in data.items():
        if (not isinstance(record, dict) or not isinstance(record.get('id'), str)
                or not record['id'] or not isinstance(record.get('text'), str)):
            raise ValueError('Invalid exam')
        body = {'id': record['id'], 'text': record['text']}
        encoded = json.dumps(body, ensure_ascii=False, separators=(',', ':')).encode()
        if hashlib.sha256(encoded).hexdigest() != key:
            raise ValueError('Exam digest mismatch')
        exams[key] = (body, record.get('claimedYears'))
    return exams


def _recent(years, year):
    # All years in a combined document must be within the free window.
    return (isinstance(years, list) and bool(years)
            and all(type(y) is int and year - 2 <= y <= year for y in years))


def serve(h, db):
    path = urlsplit(h.path).path
    match = re.fullmatch(PREFIX + r'body/([0-9a-f]{64})\.json', path)
    if not match and path != PREFIX + 'access':
        return h.respond(404, {'error': 'not_found'})
    try:
        with _LOCK:
            stat = ARCHIVE.stat()
            exams = _load(ARCHIVE, (stat.st_dev, stat.st_ino, stat.st_mtime_ns, stat.st_size))
    except (OSError, ValueError):
        return h.respond(503, {'error': 'unavailable'})

    try:
        uid = h.user(db)
    except PermissionError:
        uid = None
    vip = uid is not None and h.has_active_vip(db, uid)
    year = datetime.now(BEIJING).year
    if not match:
        allowed = [key for key, (_, years) in exams.items() if vip or _recent(years, year)]
        return h.respond(200, {'allowed': allowed, 'vip': vip, 'year': year})
    key = match[1]
    if key not in exams:
        return h.respond(404, {'error': 'not_found'})
    body, years = exams[key]
    if not vip and not _recent(years, year):
        return h.respond(403, {'error': 'vip_required'})
    return h.respond(200, body)
