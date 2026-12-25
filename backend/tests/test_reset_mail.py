"""Self-service recovery over loopback with a temporary database and a fake mailer."""
from email.message import EmailMessage
import re
import time
import unittest
from unittest import mock

import reset_mail
import server
import test_password_reset


FORGOT = '/v1/auth/forgot-password'
ACCEPTED = (200, {'ok': True})
LINK = 'https://dentstudy.uno/api/v1/auth/reset-password#'


class ResetMailTests(unittest.TestCase):
    def setUp(self):
        cfg = dict(sender='sender@gmail.com', app_password='a' * 16, rate_key='0' * 64)
        for name, value in [('send', None), ('config', cfg)]:
            patch = mock.patch.object(reset_mail, name, return_value=value)
            setattr(self, name, patch.start())
            self.addCleanup(patch.stop)
        # Reuse only the fixture, not the existing test methods.
        self.api = test_password_reset.PasswordResetTests()
        self.addCleanup(self.api.doCleanups)
        self.api.setUp()
        self.address = self.api.account['email']

    def request(self, address):
        return self.api.call(FORGOT, {'email': address})

    def jobs(self):
        with server.connect() as db:
            return db.execute('SELECT * FROM reset_mail_jobs').fetchall()

    def delivered_token(self):
        cfg, message = self.send.call_args.args
        self.assertTrue(cfg == self.config.return_value)
        self.assertIsInstance(message, EmailMessage)
        self.assertEqual([a.addr_spec for a in message['To'].addresses], [self.address])
        self.assertIsNone(message['Cc'])
        self.assertIsNone(message['Bcc'])
        self.assertIn('DENTSTUDY', message['Subject'])
        self.assertEqual(message.get_content_type(), 'multipart/alternative')
        plain = message.get_body(('plain',)).get_content()
        html = message.get_body(('html',)).get_content()
        found = re.findall(re.escape(LINK) + r'([a-zA-Z0-9_-]{43})(?=\s|$)', plain)
        self.assertEqual(len(found), 1)
        self.assertTrue(f'href="{LINK}{found[0]}"' in html)
        self.assertFalse(cfg['app_password'] in plain or cfg['app_password'] in html)
        return found[0]

    def test_unknown_known_and_throttled_have_identical_public_response(self):
        self.assertEqual(self.request('missing@example.test'), ACCEPTED)
        self.assertFalse(self.jobs())
        self.assertEqual(self.request('  ' + self.address.upper() + '  '), ACCEPTED)
        queued = self.jobs()
        self.assertEqual(len(queued), 1)
        self.assertEqual(queued[0]['user_id'], self.api.uid)
        self.assertEqual(self.request(self.address), ACCEPTED)
        self.assertTrue(self.jobs() == queued)
        self.send.assert_not_called()
        reset_mail.deliver_one(server.connect)
        self.assertFalse(self.jobs())
        self.assertEqual(self.request(self.address), ACCEPTED)
        self.assertFalse(self.jobs())
        reset_mail.deliver_one(server.connect)
        self.assertEqual(self.send.call_count, 1)

    def test_invalid_request_and_missing_configuration_do_not_queue(self):
        for value in (None, '', [], 'invalid', 'a@b.test,c@d.test', self.address + '\r\nBcc: other@example.test'):
            self.assertEqual(self.request(value)[0], 400)
        for header in ({'Content-Type': 'text/plain'}, {'Sec-Fetch-Site': 'cross-site'}):
            self.assertEqual(self.api.call(FORGOT, {'email': self.address}, **header)[0], 400)
        self.config.return_value = None
        for address in (self.address, 'unknown@example.test'):
            self.assertEqual(self.request(address)[0], 503)
        self.assertFalse(self.jobs())
        reset_mail.deliver_one(server.connect)
        self.send.assert_not_called()

    def test_delivery_uses_registered_recipient_and_profile_name(self):
        with server.connect() as db:
            db.execute('UPDATE profiles SET nickname=? WHERE user_id=?', ('小齿同学', self.api.uid))
        status = self.api.call(FORGOT, {'email': self.address, 'to': 'other@example.test',
                                       'nickname': 'other', 'redirect': 'https://example.test/'})
        self.assertEqual(status, ACCEPTED)
        self.send.assert_not_called()
        reset_mail.deliver_one(server.connect)
        self.assertEqual(self.send.call_count, 1)
        self.assertFalse(self.jobs())
        token = self.delivered_token()
        message = self.send.call_args.args[1]
        for kind in ('plain', 'html'):
            body = message.get_body((kind,)).get_content()
            self.assertTrue('小齿同学' in body and '30' in body and 'https://example.test/' not in body)
        self.assertEqual(self.api.login(self.api.old)[0], 200)
        self.assertEqual(self.api.redeem(token), ACCEPTED)
        self.assertEqual(self.api.redeem(token), (400, {'error': 'invalid_link'}))
        self.assertEqual(self.api.login(self.api.new)[0], 200)

    def test_temporary_failure_retries_without_activating_unsent_link(self):
        self.assertEqual(self.request(self.address), ACCEPTED)
        original = self.jobs()[0]
        self.send.side_effect = OSError('simulated mail outage')
        with self.assertLogs('dentstudy.recovery', level='WARNING'):
            reset_mail.deliver_one(server.connect)
        failed = self.delivered_token()
        pending = self.jobs()
        self.assertEqual(len(pending), 1)
        self.assertTrue(pending[0]['job_id'] == original['job_id'])
        self.assertEqual(pending[0]['attempts'], 1)
        self.assertGreater(pending[0]['due'], int(time.time()))
        self.assertEqual(self.api.redeem(failed), (400, {'error': 'invalid_link'}))
        self.send.side_effect = None
        reset_mail.deliver_one(server.connect)
        self.assertEqual(self.send.call_count, 1)
        with server.connect() as db:
            db.execute('UPDATE reset_mail_jobs SET due=0')
        reset_mail.deliver_one(server.connect)
        self.assertEqual(self.send.call_count, 2)
        self.assertFalse(self.jobs())
        self.assertEqual(self.api.redeem(self.delivered_token()), ACCEPTED)

    def test_password_change_during_delivery_cancels_pending_link(self):
        prior = self.api.issue()
        self.assertEqual(self.request(self.address), ACCEPTED)

        def change_before_delivery_returns(cfg, message):
            self.assertEqual(self.api.redeem(prior), ACCEPTED)

        self.send.side_effect = change_before_delivery_returns
        reset_mail.deliver_one(server.connect)
        self.assertEqual(self.send.call_count, 1)
        self.assertFalse(self.jobs())
        self.assertEqual(self.api.redeem(self.delivered_token()), (400, {'error': 'invalid_link'}))
        self.assertEqual(self.api.login(self.api.new)[0], 200)


if __name__ == '__main__':
    unittest.main()
