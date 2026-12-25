"""Verify exam access through the GET dispatcher with synthetic, local data."""
from datetime import datetime, timedelta, timezone
import hashlib
from http.client import HTTPResponse
import io
import json
from pathlib import Path
import sqlite3
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest import mock

import school_exams
import server


class SchoolExamTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.archive = Path(tmp.name) / 'exams.json'
        self.records = {}
        self.keys = {}
        for name, years in {
            'old': [2023], 'first': [2024], 'second': [2025], 'current': [2026],
            'combined': [2024, 2026], 'mixed': [2023, 2025], 'future': [2027],
            'unknown': [], 'missing': None, 'invalid': [2026, '2025'],
        }.items():
            body = {'id': name, 'text': '模拟内容 ' + name}
            digest = hashlib.sha256(json.dumps(
                body, ensure_ascii=False, separators=(',', ':')).encode()).hexdigest()
            self.keys[name] = digest
            self.records[digest] = {**body, 'source': 'internal'}
            if years is not None:
                self.records[digest]['claimedYears'] = years
        self.archive.write_text(json.dumps(self.records), encoding='utf-8')
        self.db = sqlite3.connect(':memory:')
        self.addCleanup(self.db.close)
        self.db.row_factory = sqlite3.Row
        self.db.executescript("""
            CREATE TABLE sessions(token TEXT PRIMARY KEY,user_id TEXT,expires INTEGER);
            CREATE TABLE vip_memberships(user_id TEXT PRIMARY KEY,status TEXT,expires_at TEXT);
            INSERT INTO vip_memberships VALUES ('member','active',NULL);
        """)
        for uid in ('member', 'ordinary'):
            digest = hashlib.sha256(('test-' + uid).encode()).hexdigest()
            self.db.execute('INSERT INTO sessions VALUES (?,?,?)', (digest, uid, time.time() + 600))

        self.now = datetime(2026, 12, 31, 15, 59, 59, tzinfo=timezone.utc)
        for patch in (
            mock.patch.object(school_exams, 'ARCHIVE', self.archive),
            mock.patch.object(school_exams, 'datetime',
                              SimpleNamespace(now=lambda tz: self.now.astimezone(tz))),
            mock.patch.object(server, 'connect', return_value=self.db),
            mock.patch.object(server.Handler, 'log_request'),
        ):
            patch.start()
            self.addCleanup(patch.stop)
        self.addCleanup(school_exams._load.cache_clear)

    def get(self, path, status=200, user=None):
        auth = f'Authorization: Bearer test-{user}\r\n' if user else ''
        raw = (f'GET /v1/school-exams/{path} HTTP/1.0\r\n'
               f'Host: exams.test\r\n{auth}X-DentStudy-VIP: true\r\n\r\n').encode()
        output = bytearray()
        sock = SimpleNamespace(makefile=lambda *_: io.BytesIO(raw), sendall=output.extend)
        server.Handler(sock, ('192.0.2.1', 5000), None)
        with HTTPResponse(SimpleNamespace(makefile=lambda *_: io.BytesIO(output))) as response:
            response.begin()
            self.assertEqual(response.status, status, path)
            self.assertIn('no-store', response.getheader('Cache-Control'))
            return json.loads(response.read())

    def body(self, name, status=200, user=None):
        path = f'body/{self.keys[name]}.json?vip=true&year=2024&user=member'
        reply = self.get(path, status, user)
        if status == 200:
            self.assertEqual(reply, {'id': name, 'text': '模拟内容 ' + name})
        else:
            self.assertEqual(reply, {'error': 'vip_required'})

    def test_guest_ordinary_and_invalid_session_get_only_recent_exams(self):
        recent = ['first', 'second', 'current', 'combined']
        for user in (None, 'ordinary', 'invalid'):
            self.assertEqual(self.get('access?vip=true&year=2023', user=user),
                             {'year': 2026, 'vip': False, 'allowed': [self.keys[k] for k in recent]})
            for name in self.keys:
                self.body(name, 200 if name in recent else 403, user)

    def test_member_can_view_all_bodies_without_internal_fields(self):
        self.assertEqual(self.get('access', user='member'),
                         {'year': 2026, 'vip': True, 'allowed': list(self.records)})
        for name in self.keys:
            self.body(name, user='member')

    def test_body_rechecks_membership_and_session_after_access(self):
        for query in (
            "UPDATE vip_memberships SET status='revoked'",
            "UPDATE vip_memberships SET expires_at='2000-01-01T00:00:00Z'",
            "UPDATE sessions SET expires=0",
            "DELETE FROM sessions",
        ):
            self.db.execute("UPDATE vip_memberships SET status='active',expires_at=NULL")
            self.db.execute("UPDATE sessions SET expires=?", (time.time() + 600,))
            self.assertTrue(self.get('access', user='member')['vip'])
            self.body('old', user='member')
            self.db.execute(query)
            self.body('old', 403, 'member')
            self.body('current', user='member')
            self.assertFalse(self.get('access', user='member')['vip'])

    def test_beijing_new_year_rolls_window_without_reloading_archive(self):
        self.body('first')
        self.body('future', 403)
        self.now += timedelta(seconds=1)
        self.body('first', 403)
        self.body('combined', 403)
        self.body('future')
        self.assertEqual(self.get('access'), {
            'year': 2027, 'vip': False,
            'allowed': [self.keys[k] for k in ('second', 'current', 'future')]})
        self.assertEqual(school_exams._load.cache_info().misses, 1)

    def test_unknown_documents_and_invalid_paths(self):
        for path in ('body/' + '0'*64 + '.json', 'body/' + '0'*63 + '.json',
                     'body/../exams.json', 'exams.json', 'access/'):
            self.assertEqual(self.get(path, 404, 'member'), {'error': 'not_found'})

    def test_archive_replacement_missing_and_integrity_failure(self):
        self.body('first')
        replacement = self.archive.with_name('new.json')
        record = self.records[self.keys['first']]
        record['claimedYears'] = [2023]
        replacement.write_text(json.dumps(self.records), encoding='utf-8')
        replacement.replace(self.archive)
        self.body('first', 403)
        self.archive.unlink()
        self.assertEqual(self.get('access', 503), {'error': 'unavailable'})
        record['text'] = 'unexpected content'
        self.archive.write_text(json.dumps(self.records), encoding='utf-8')
        self.assertEqual(self.get('access', 503, 'member'), {'error': 'unavailable'})


if __name__ == '__main__':
    unittest.main()
