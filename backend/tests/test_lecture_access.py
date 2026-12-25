"""Exercise the actual GET dispatcher and reader policy without sockets or application data."""
from collections import OrderedDict
from contextlib import closing
from datetime import datetime, timezone
import hashlib
from http.client import HTTPResponse
import io
import json
from pathlib import Path
import sqlite3
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock
from urllib.parse import urlencode

import lecture_access
import server
import teeth_access


class LectureAccessTests(unittest.TestCase):
    host = 'reader.test'
    now = 1_900_000_000

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.file = self.root / 'books.sqlite3'
        self.catalog = [{'id': book, 'pages': 22, 'toc': [['I', 'Start', 1, 'intro']]}
                        for book in ('alpha', 'beta')]
        with closing(sqlite3.connect(self.file)) as books:
            books.executescript("""
                CREATE TABLE catalog(body TEXT);
                CREATE TABLE pages(book TEXT,p INTEGER,html TEXT,PRIMARY KEY(book,p));
                CREATE TABLE images(book TEXT,p INTEGER,i INTEGER,data BLOB,PRIMARY KEY(book,p,i));
                CREATE TABLE hits(book TEXT,p INTEGER,anchor TEXT,kind TEXT,school TEXT,year TEXT,txt TEXT);
            """)
            books.execute('INSERT INTO catalog VALUES (?)', (json.dumps(self.catalog),))
            for book in ('alpha', 'beta'):
                for page in range(1, 23):
                    text = f'{book} body {page}'
                    books.execute('INSERT INTO pages VALUES (?,?,?)', (book, page, text))
                for page, image in ((20, 1), (21, 2)):
                    books.execute('INSERT INTO images VALUES (?,?,?,?)',
                                  (book, page, image, f'{book} image {page}'.encode()))
                    books.execute('INSERT INTO hits VALUES (?,?,?,?,?,?,?)',
                                  (book, page, 'a', 'exam', 'school', '2025',
                                   f'{book} sample {page} Mixed Case ' + 'x' * 100))
            books.executemany('INSERT INTO hits VALUES (?,?,?,?,?,?,?)',
                              [('alpha', 5, f'b{i}', 'term', '', '', f'word {i}') for i in range(60)])
            books.commit()
        self.db = sqlite3.connect(':memory:')
        self.addCleanup(self.db.close)
        self.db.row_factory = sqlite3.Row
        self.db.executescript("""
            CREATE TABLE sessions(token TEXT PRIMARY KEY,user_id TEXT,expires INTEGER);
            CREATE TABLE vip_memberships(user_id TEXT PRIMARY KEY,status TEXT,expires_at TEXT);
        """)
        self.time = self.now
        self.ticks = 0
        patches = [
            mock.patch.object(server, 'connect', return_value=self.db),
            mock.patch.object(server.Handler, 'log_request'),
            mock.patch.object(server, 'AI_API_KEY', 'local-only'),
            mock.patch.object(lecture_access, 'ROOT', self.root),
            mock.patch.object(lecture_access, '_LIMITS', OrderedDict()),
            mock.patch.object(lecture_access, 'time', SimpleNamespace(monotonic=lambda: self.ticks)),
            mock.patch.object(teeth_access, 'time', SimpleNamespace(time=lambda: self.time)),
        ]
        for patch in patches:
            patch.start()
            self.addCleanup(patch.stop)
        self.cookies = {}
        for user in ('ordinary', 'member'):
            token = 'synthetic-' + user
            digest = hashlib.sha256(token.encode()).hexdigest()
            self.db.execute('INSERT INTO sessions VALUES (?,?,?)', (digest, user, self.now + 600))
            fake = SimpleNamespace(headers={'Sec-Fetch-Site': 'same-origin'})
            self.cookies[user] = teeth_access.cookie(fake, token).split(';', 1)[0]
        until = datetime.fromtimestamp(self.now + 120, timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
        self.db.execute("INSERT INTO vip_memberships VALUES ('member','active',?)", (until,))

    def get(self, path, status=200, user=None, headers=None, ip='192.0.2.1'):
        image = '/image/' in path
        fields = {'Host': self.host, 'Sec-Fetch-Site': 'same-origin',
                  'Sec-Fetch-Dest': 'image' if image else 'empty'}
        if not image:
            fields['X-DentStudy-Reader'] = '1'
        if user:
            fields['Cookie'] = self.cookies[user]
        fields.update(headers or {})
        raw = ''.join(f'{k}: {v}\r\n' for k, v in fields.items() if v is not None)
        request = f'GET /v1/teeth/lectures/{path} HTTP/1.0\r\n{raw}\r\n'.encode()
        output = bytearray()
        sock = SimpleNamespace(makefile=lambda *_: io.BytesIO(request), sendall=output.extend)
        server.Handler(sock, (ip, 5000), None)
        with HTTPResponse(SimpleNamespace(makefile=lambda *_: io.BytesIO(output))) as r:
            r.begin()
            body = r.read()
            self.assertEqual(r.status, status, path)
            self.assertEqual(int(r.getheader('Content-Length')), len(body))
            self.assertIn('no-store', r.getheader('Cache-Control'))
            self.assertEqual(r.getheader('Vary'), 'Cookie')
            self.assertEqual(r.getheader('Cross-Origin-Resource-Policy'), 'same-origin')
            self.assertEqual(r.getheader('X-Content-Type-Options'), 'nosniff')
            self.assertIsNone(r.getheader('Access-Control-Allow-Origin'))
            if status == 429:
                self.assertGreater(int(r.getheader('Retry-After')), 0)
            if image and status == 200:
                self.assertEqual(r.getheader('Content-Type'), 'image/jpeg')
                return body
            self.assertIn('application/json', r.getheader('Content-Type'))
            data = json.loads(body)
            if status != 200:
                self.assertIn('error', data)
                self.assertTrue({'body', 'results', 'books'}.isdisjoint(data))
            return data

    def check_trial(self, user, viewer):
        self.assertEqual(self.get('access', user=user),
                         {'viewer': viewer, 'vip': False, 'trial': 20, 'remainingSeconds': 0})
        for book in ('alpha', 'beta'):
            for p in (1, 20):
                self.assertEqual(self.get(f'{book}/page/{p}', user=user)['body'], f'{book} body {p}')
            self.assertEqual(self.get(f'{book}/image/20/1', user=user), f'{book} image 20'.encode())
            for path in ('page/21', 'image/21/2'):
                self.assertEqual(self.get(f'{book}/{path}', 403, user)['error'], 'vip_required')
            hits = self.get(f'{book}/find?q=sample', user=user)['results']
            self.assertEqual([h[0] for h in hits], [20])
            self.assertTrue(hits[0][2].startswith(book))

    def test_guest_and_nonmember_each_have_per_book_trials(self):
        self.check_trial(None, 'guest')
        self.check_trial('ordinary', 'ordinary')

    def test_each_trial_page_is_readable_in_sequence(self):
        for user in (None, 'ordinary'):
            for page in range(1, 21):
                self.assertEqual(self.get(f'alpha/page/{page}', user=user)['p'], page)
            self.get('alpha/page/21', 403, user)

    def test_membership_expiry_rechecks_same_cookie(self):
        status = self.get('access', user='member')
        self.assertTrue(status['vip'])
        self.assertEqual(status['remainingSeconds'], 120)
        self.time += 119
        self.assertEqual(self.get('alpha/page/21', user='member')['remainingSeconds'], 1)
        self.time += 1
        self.check_trial('member', 'member')

    def test_session_expiry_caps_lifetime_membership(self):
        self.db.execute('UPDATE vip_memberships SET expires_at=NULL')
        self.assertEqual(self.get('access', user='member')['remainingSeconds'], 600)
        self.time += 600
        self.check_trial('member', 'guest')

    def test_revocation_and_logout_deny_previous_session(self):
        self.get('beta/image/21/2', user='member')
        self.db.execute("UPDATE vip_memberships SET status='revoked'")
        self.check_trial('member', 'member')
        self.db.execute("UPDATE vip_memberships SET status='active'")
        self.get('alpha/page/21', user='member')
        self.db.execute("DELETE FROM sessions WHERE user_id='member'")
        self.check_trial('member', 'guest')

    def test_member_pages_images_and_search_are_scoped_to_one_book(self):
        for book in ('alpha', 'beta'):
            self.assertEqual(self.get(f'{book}/page/22', user='member')['body'], f'{book} body 22')
            self.assertEqual(self.get(f'{book}/image/21/2', user='member'), f'{book} image 21'.encode())
            self.get(f'{book}/image/20/2', 404, 'member')
            self.get(f'{book}/page/23', 404, 'member')
            hits = self.get(f'{book}/find?q=sample', user='member')['results']
            self.assertEqual([h[0] for h in hits], [20, 21])
            self.assertTrue(all(h[2].startswith(book) for h in hits))

    def test_catalog_and_metadata_do_not_deliver_page_content(self):
        self.assertEqual(self.get('catalog')['books'], self.catalog)
        for path in ('alpha', 'alpha/page/0', 'alpha/page/01', 'alpha/page/20/1',
                     'alpha/images', 'gamma/page/1', 'books.sqlite3'):
            self.get(path, 404, 'member')
        self.get('alpha/image/20/0', 403, 'member')
        self.get('alpha/image/20/0', 404, 'member', {'X-DentStudy-Reader': '1'})
        self.get('alpha/page/21?vip=true&trial=22', 403, 'ordinary',
                 {'X-DentStudy-User': 'member'})
        self.assertEqual(self.get('alpha/find?q=sample+21&vip=true')['results'], [])

    def test_search_filters_order_limit_and_excerpt(self):
        q = urlencode(dict(q='CASE mixed', school='school', year='2025', kind='exam'))
        hits = self.get('alpha/find?' + q)['results']
        self.assertEqual(len(hits), 1)
        self.assertEqual(hits[0][:2], [20, 'a'])
        self.assertLessEqual(len(hits[0][2]), 70)
        for suffix in ('', '?year=2011', '?school=other', '?q=absent', '?q=mixed&kind=term'):
            self.assertEqual(self.get('alpha/find' + suffix)['results'], [])
        hits = self.get('alpha/find?kind=term')['results']
        self.assertEqual([h[1] for h in hits], [f'b{i}' for i in range(50)])

    def test_invalid_searches_do_not_return_hits(self):
        for query in ('q=' + 'x' * 61, 'kind=other', 'year=202', 'school=' + 'x' * 13,
                      'q=a&q=b&q=c&q=d&q=e&q=f'):
            self.assertEqual(self.get('alpha/find?' + query, 400)['error'], 'invalid_query')

    def test_same_origin_required_for_reader_and_images(self):
        for path in ('access', 'catalog', 'alpha/page/21', 'alpha/find?q=sample', 'alpha/image/21/2'):
            for hdr in ({'Sec-Fetch-Site': 'cross-site'}, {'Origin': 'https://other.test'},
                        {'Referer': 'https://other.test/'}, {'Sec-Fetch-Site': None}):
                self.assertEqual(self.get(path, 403, 'member', hdr)['error'], 'same_origin_only')
        self.get('alpha/page/20', headers={'Sec-Fetch-Site': None, 'Origin': 'https://' + self.host})
        self.get('alpha/image/20/1', headers={'Sec-Fetch-Site': None,
                                             'Referer': 'https://' + self.host + '/lectures/'})

    def test_documents_and_missing_reader_header_are_denied(self):
        for path in ('access', 'catalog', 'alpha/page/21', 'alpha/find?q=sample'):
            self.get(path, 403, 'member', {'X-DentStudy-Reader': None})
        for path in ('alpha/page/21', 'alpha/image/21/2'):
            self.get(path, 403, 'member', {'Sec-Fetch-Dest': 'document'})

    def test_reader_rate_limit_follows_account_then_recovers(self):
        for _ in range(21):
            self.get('alpha/find?q=word', user='member')
        self.get('alpha/find?q=word', 429, 'member', ip='192.0.2.5')
        self.get('alpha/page/1', user='ordinary')
        self.ticks += 5
        self.get('alpha/find?q=word', user='member')

    def test_shared_network_budget_and_recovery(self):
        for user, count in (('member', 38), ('ordinary', 38), (None, 34)):
            for _ in range(count):
                self.get('alpha/page/1', user=user)
        self.get('alpha/page/1', 429)
        self.get('alpha/page/1', ip='192.0.2.5')
        self.ticks += 5
        self.get('alpha/page/1')

    def test_missing_database_does_not_create_a_new_file(self):
        self.file.unlink()
        self.get('catalog', 503)
        self.assertFalse(self.file.exists())


if __name__ == '__main__':
    unittest.main()
