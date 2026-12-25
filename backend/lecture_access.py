"""Per-page lecture delivery using the site's existing signed reader cookie."""
from collections import OrderedDict
from contextlib import closing
import json
import os
from pathlib import Path
import re
import sqlite3
import threading
import time
from urllib.parse import parse_qs, urlsplit

import teeth_access

PREFIX = '/v1/teeth/lectures/'
ROOT = Path(os.environ.get('DENTSTUDY_LECTURE_DIR', Path(__file__).resolve().parent / 'lecture_private'))
TRIAL = 20
_GUARD = threading.Lock()
_LIMITS = OrderedDict()
MAX_CLIENTS = 8192


def _allow(key, cost, rate, burst):
    with _GUARD:
        now = time.monotonic()
        last, left = _LIMITS.pop(key, (now, burst))
        tokens = min(burst, max(0, now - last) * rate + left)
        allowed = tokens >= cost
        _LIMITS[key] = (now, tokens - cost if allowed else tokens)
        if len(_LIMITS) > MAX_CLIENTS:
            _LIMITS.popitem(last=False)
        return allowed


def _reply(h, status, value, mime='application/json; charset=utf-8'):
    binary = value if isinstance(value, bytes) else json.dumps(
        value, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    h.send_response(status)
    h.send_header('Content-Type', mime)
    h.send_header('Content-Length', str(len(binary)))
    h.send_header('Cache-Control', 'private, no-store, max-age=0')
    h.send_header('Vary', 'Cookie')
    h.send_header('Cross-Origin-Resource-Policy', 'same-origin')
    h.send_header('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'")
    h.send_header('X-Content-Type-Options', 'nosniff')
    h.send_header('X-Robots-Tag', 'noindex, noarchive, noimageindex')
    if status == 429:
        h.send_header('Retry-After', '5')
    h.end_headers()
    h.wfile.write(binary)


def _lookup(con, book, args, upto):
    q = args.get('q', [''])[0].strip().lower()
    school = args.get('school', [''])[0]
    year = args.get('year', [''])[0]
    kind = args.get('kind', [''])[0]
    if (len(q) > 60 or kind not in ('', 'term', 'exam') or len(school) > 12 or
            (year and not re.fullmatch(r'\d{4}', year))):
        raise ValueError('Invalid query')
    if not (q or school or year or kind):
        return []
    sql = 'SELECT p,anchor,txt,kind FROM hits WHERE book=? AND p<=?'
    params = [book, upto]
    for field, value in [('school', school), ('year', year), ('kind', kind)]:
        if value:
            sql += ' AND ' + field + '=?'
            params.append(value)
    for part in q.split()[:6]:
        sql += ' AND instr(lower(txt),?)>0'
        params.append(part)
    sql += ' ORDER BY p,rowid LIMIT 50'
    result = []
    for p, anchor, text, typ in con.execute(sql, params):
        at = max(0, text.lower().find(q.split()[0]) - 14) if q else 0
        excerpt = ('…' if at else '') + text[at:at+68] + ('…' if len(text) > at+68 else '')
        result.append([p, anchor, excerpt, typ])
    return result


def serve(h, db):
    err = lambda code, msg: _reply(h, code, {'error': msg})
    url = urlsplit(h.path)
    key = url.path[len(PREFIX):]
    if not teeth_access._same_origin(h.headers, issue=True):
        return err(403, 'same_origin_only')
    image = re.fullmatch(r'([a-z]+)/image/([1-9]\d{0,2})/([1-9]\d{0,3})', key)
    if not image and h.headers.get('X-DentStudy-Reader') != '1':
        return err(403, 'reader_required')
    if h.headers.get('Sec-Fetch-Dest', '') not in ('empty', 'image', ''):
        return err(403, 'reader_required')
    # A busy campus network can share a public address. Limit each account separately as well.
    cost = .23 if image else 1.8 if key.endswith('/find') else .25 if key == 'access' else 1
    remote = h.assistant_requester_hash()
    if not _allow(('ip', remote), cost, 4, 110):
        return err(429, 'slow_down')
    state = teeth_access._access(db, h.headers)
    if not _allow(('reader', state['userId'] or remote), cost, 1.1 if state['userId'] else 2, 38 if state['userId'] else 55):
        return err(429, 'slow_down')
    # No client-provided tier, page count or account ID is authoritative.
    uid = state['userId']
    status = dict(vip=state['vip'], remainingSeconds=state['remainingSeconds'],
                  viewer=uid if uid is not None else 'guest', trial=TRIAL)
    if key == 'access':
        return _reply(h, 200, status)
    try:
        dbfile = ROOT / 'books.sqlite3'
        if not dbfile.is_file() or dbfile.is_symlink():
            return err(503, 'unavailable')
        with closing(sqlite3.connect(dbfile.resolve().as_uri() + '?mode=ro&immutable=1', uri=True)) as con:
            catalog = json.loads(con.execute('SELECT body FROM catalog').fetchone()[0])
            if key == 'catalog':
                return _reply(h, 200, dict(**status, books=catalog))
            course = next((v for v in catalog if v['id'] == key.split('/')[0]), None)
            if course is None:
                return err(404, 'not_found')
            book = course['id']
            upto = course['pages'] if state['vip'] else TRIAL
            if key == book + '/find':
                args = parse_qs(url.query, max_num_fields=5)
                return _reply(h, 200, dict(**status, results=_lookup(con, book, args, upto)))
            page = re.fullmatch(r'([a-z]+)/page/([1-9]\d{0,2})', key)
            if not page and not image:
                return err(404, 'not_found')
            p = int((page or image)[2])
            if p > course['pages']:
                return err(404, 'not_found')
            if p > upto:
                return _reply(h, 403, dict(**status, error='vip_required'))
            if image:
                row = con.execute('SELECT data FROM images WHERE book=? AND p=? AND i=?',
                                  (book, p, int(image[3]))).fetchone()
                if row:
                    return _reply(h, 200, row[0], 'image/jpeg')
            else:
                row = con.execute('SELECT html FROM pages WHERE book=? AND p=?', (book, p)).fetchone()
                if row:
                    return _reply(h, 200, dict(**status, book=book, p=p, body=row[0]))
            return err(404, 'not_found')
    except ValueError:
        return err(400, 'invalid_query')
    except (sqlite3.Error, OSError):
        return err(503, 'unavailable')
