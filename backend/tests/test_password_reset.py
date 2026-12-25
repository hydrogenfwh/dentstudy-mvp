"""End-to-end recovery tests. All users and mail tokens belong to a temporary DB."""
from concurrent.futures import ThreadPoolExecutor
from http.server import ThreadingHTTPServer
import json
from pathlib import Path
import re
import secrets
import tempfile
import threading
import time
import unittest
from unittest import mock
from urllib import error, request

import password_reset
import server


RESET = '/v1/auth/reset-password'


class PasswordResetTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name)
        patch = mock.patch.multiple(server, DB=root / 'test.sqlite',
                                    SUBMISSIONS=root / 'submissions',
                                    ADMIN_EMAIL='author@example.test')
        patch.start()
        self.addCleanup(patch.stop)
        server.initialize()
        http = ThreadingHTTPServer(('127.0.0.1', 0), server.Handler)
        thread = threading.Thread(target=http.serve_forever, args=(0.03,), daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(http.server_close)
        self.addCleanup(http.shutdown)
        self.url = f'http://127.0.0.1:{http.server_port}'
        self.old = secrets.token_urlsafe(18)
        self.new = secrets.token_urlsafe(18)
        self.account = self.register('student@example.test')
        self.uid = self.account['userId']

    def call(self, path, body=None, session=None, **headers):
        if session:
            headers['Authorization'] = 'Bearer ' + session['token']
        headers.setdefault('Content-Type', 'application/json')
        data = json.dumps(body).encode() if body is not None else None
        req = request.Request(self.url + path, data=data, headers=headers)
        try:
            with request.urlopen(req, timeout=10) as response:
                return response.status, json.load(response)
        except error.HTTPError as response:
            with response:
                return response.code, json.load(response)

    def register(self, email):
        status, account = self.call('/v1/auth/register', {'email': email, 'password': self.old})
        self.assertEqual(status, 200)
        return account

    def login(self, password):
        return self.call('/v1/auth/login', {'email': self.account['email'], 'password': password})

    def issue(self):
        with server.connect() as db:
            token = password_reset.issue(db, self.account['email'])
        self.assertTrue(bool(re.fullmatch(r'[A-Za-z0-9_-]{43}', token)))
        return token

    def redeem(self, token, password=None):
        return self.call(RESET, {'token': token, 'password': self.new if password is None else password})

    def test_visiting_page_does_not_change_account_or_consume_link(self):
        token = self.issue()
        nonces = set()
        for _ in range(2):
            with request.urlopen(self.url + RESET, timeout=5) as response:
                self.assertEqual(response.status, 200)
                headers = response.headers
                self.assertEqual(headers.get_content_type(), 'text/html')
                self.assertIn('no-store', headers['Cache-Control'])
                self.assertEqual(headers['Referrer-Policy'], 'no-referrer')
                csp = headers['Content-Security-Policy']
                self.assertIn("frame-ancestors 'none'", csp)
                nonce = re.search(r"script-src 'nonce-([^']+)'", csp).group(1)
                nonces.add(nonce)
                html = response.read().decode()
                self.assertTrue(html.count(f'nonce="{nonce}"') >= 2)
                self.assertFalse(token in html or self.account['email'] in html)
        self.assertEqual(len(nonces), 2)
        self.assertEqual(self.call('/v1/profile', session=self.account)[0], 200)
        self.assertEqual(self.login(self.old)[0], 200)
        self.assertEqual(self.redeem(token), (200, {'ok': True}))

    def test_reissue_expiration_replay_and_request_validation(self):
        first, token = self.issue(), self.issue()
        invalid = (400, {'error': 'invalid_link'})
        for unusable in (first, None, '', secrets.token_urlsafe(32)):
            self.assertEqual(self.redeem(unusable), invalid)
        for password in ('a' * 9, 'b' * 201, 10, '\ud800' * 10):
            self.assertEqual(self.redeem(token, password), (400, {'error': 'invalid_password'}))
        for headers in ({'Content-Type': 'text/plain'}, {'Sec-Fetch-Site': 'cross-site'}):
            self.assertEqual(self.call(RESET, {'token': token, 'password': self.new}, **headers), invalid)
        self.assertEqual(self.redeem(token, 'a' * 10), (200, {'ok': True}))
        self.assertEqual(self.redeem(token), invalid)
        replacement = self.issue()
        with server.connect() as db:
            db.execute('UPDATE password_resets SET expires_at=? WHERE user_id=?',
                       (int(time.time()) - 1, self.uid))
        self.assertEqual(self.redeem(replacement), invalid)
        self.assertEqual(self.login('a' * 10)[0], 200)
        self.assertEqual(self.redeem(self.issue(), 'b' * 200), (200, {'ok': True}))

    def test_invalidates_only_target_sessions_preserves_account_data(self):
        other = self.register('other@example.test')
        status, second = self.login(self.old)
        self.assertEqual(status, 200)
        with server.connect() as db:
            db.execute('INSERT INTO events VALUES(?,?,?)', (self.uid, 'event', '{}'))
            db.execute('''INSERT INTO payment_orders
                (id,user_id,provider,amount_fen,status,created_at,membership_plan)
                VALUES(?,?,?,?,?,?,?)''', ('test', self.uid, 'alipay', 100, 'created', 'now', 'month'))

        def records():
            with server.connect() as db:
                return [db.execute(f'SELECT * FROM {table} WHERE user_id=?', (self.uid,)).fetchall()
                        for table in ('vip_memberships', 'profiles', 'events', 'payment_orders')]

        before = records()
        self.assertTrue(all(before))
        self.assertEqual(self.redeem(self.issue()), (200, {'ok': True}))
        self.assertEqual(records(), before)
        with server.connect() as db:
            self.assertEqual(db.execute('SELECT count(*) FROM sessions WHERE user_id=?',
                                        (self.uid,)).fetchone()[0], 0)
            row = db.execute('SELECT * FROM password_resets WHERE user_id=?', (self.uid,)).fetchone()
            self.assertTrue(row['token_hash'] is None and row['completed_at'] is not None)
        for session in (self.account, second):
            self.assertEqual(self.call('/v1/profile', session=session)[0], 401)
        self.assertEqual(self.call('/v1/profile', session=other)[0], 200)
        self.assertEqual(self.login(self.old)[0], 401)
        status, fresh = self.login(self.new)
        self.assertEqual(status, 200)
        self.assertEqual(fresh['userId'], self.uid)
        self.assertEqual(self.call('/v1/profile', session=fresh)[0], 200)

    def test_concurrent_requests_have_one_winner(self):
        token = self.issue()
        choices = [secrets.token_urlsafe(18) for _ in range(2)]
        gate = threading.Barrier(2, timeout=5)

        def submit(choice):
            gate.wait()
            return self.redeem(token, choice)[0]

        with ThreadPoolExecutor(max_workers=2) as pool:
            codes = list(pool.map(submit, choices))
        self.assertEqual(sorted(codes), [200, 400])
        self.assertEqual(self.login(choices[codes.index(400)])[0], 401)
        self.assertEqual(self.login(choices[codes.index(200)])[0], 200)

    def test_author_sees_only_status(self):
        admin = self.register(server.ADMIN_EMAIL)
        path = '/v1/admin/users'
        self.assertEqual(self.call(path)[0], 401)
        self.assertEqual(self.call(path, session=self.account)[0], 401)

        def check(expected):
            code, directory = self.call(path, session=admin)
            self.assertEqual(code, 200)
            user = next(item for item in directory['users'] if item['id'] == self.uid)
            self.assertTrue(set(user) <= {'id', 'email', 'nickname', 'avatar', 'university',
                                          'updatedAt', 'vipBadge', 'passwordResetStatus'})
            self.assertEqual(user.get('passwordResetStatus'), expected)

        check(None)
        token = self.issue()
        check('pending')
        with server.connect() as db:
            row = db.execute('SELECT * FROM password_resets WHERE user_id=?', (self.uid,)).fetchone()
            self.assertTrue(row['token_hash'] and token not in tuple(row))
            self.assertTrue(1790 <= row['expires_at'] - int(time.time()) <= 1800)
            db.execute('UPDATE password_resets SET expires_at=0 WHERE user_id=?', (self.uid,))
        check('expired')
        self.assertEqual(self.redeem(self.issue())[0], 200)
        check('completed')

    def test_deleting_account_retires_link_even_if_email_is_reused(self):
        token = self.issue()
        status, _ = self.call('/v1/account/delete', {'confirmation': 'DELETE', 'password': self.old},
                              session=self.account)
        self.assertEqual(status, 200)
        self.register(self.account['email'])
        self.assertEqual(self.redeem(token), (400, {'error': 'invalid_link'}))
        with server.connect() as db:
            self.assertEqual(db.execute('SELECT count(*) FROM password_resets').fetchone()[0], 0)


if __name__ == '__main__':
    unittest.main()
