import io
import json
import unittest
from unittest.mock import patch
from urllib.parse import parse_qs, urlparse

from server.app import handler_for
from server.auth import ApiError, AuthService, Config


class FakeYandex:
    subject = 'verified-yandex-id'
    calls = 0
    def exchange(self, code, verifier):
        self.calls += 1
        if not code or len(verifier) < 43:
            raise ValueError('bad proof')
        return self.subject


class AuthTests(unittest.TestCase):
    def setUp(self):
        self.time = 1000000
        self.yandex = FakeYandex()
        self.service = AuthService(Config(pepper='test-only-pepper-' * 3, dev_delivery=True,
            yandex_client_id='test-app', yandex_client_secret='test-secret'),
            yandex=self.yandex, now=lambda: self.time)
        self.addCleanup(self.service.close)

    def login(self, email='anna@example.test'):
        challenge = self.service.email_start(email, 'test-ip')
        return self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode'])

    def error(self, code, action):
        with self.assertRaises(ApiError) as caught:
            action()
        self.assertEqual(caught.exception.code, code)

    def test_verified_email_returns_same_account_and_tokens_are_not_stored(self):
        first = self.login()
        self.time += 61
        second = self.login()
        self.assertEqual(first['accountId'], second['accountId'])
        self.assertNotEqual(first['sessionToken'], second['sessionToken'])
        row = self.service.db.execute('SELECT * FROM sessions WHERE id=?', (first['sessionId'],)).fetchone()
        self.assertNotEqual(row['token_hash'], first['sessionToken'])
        self.assertNotEqual(row['csrf_hash'], first['csrfToken'])

    def test_wrong_codes_exhaust_attempts_and_replay_is_rejected(self):
        challenge = self.service.email_start('anna@example.test', 'ip')
        wrong = '000000' if challenge['devCode'] != '000000' else '111111'
        for _ in range(5):
            self.error('invalid_or_expired_code', lambda: self.service.email_verify(challenge['challengeId'], challenge['binding'], wrong))
        self.error('invalid_or_expired_code', lambda: self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode']))
        self.time += 61
        valid = self.service.email_start('anna@example.test', 'ip')
        self.service.email_verify(valid['challengeId'], valid['binding'], valid['devCode'])
        self.error('invalid_or_expired_code', lambda: self.service.email_verify(valid['challengeId'], valid['binding'], valid['devCode']))

    def test_code_is_bound_to_client_and_expires(self):
        challenge = self.service.email_start('anna@example.test', 'ip')
        self.error('invalid_or_expired_code', lambda: self.service.email_verify(challenge['challengeId'], 'other-device', challenge['devCode']))
        self.time += 601
        self.error('invalid_or_expired_code', lambda: self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode']))

    def test_rate_limits_cooldown_and_development_rejects_real_email(self):
        self.service.email_start('anna@example.test', 'ip')
        self.error('try_later', lambda: self.service.email_start('anna@example.test', 'ip'))
        for _ in range(4):
            self.time += 61
            self.service.email_start('anna@example.test', 'ip')
        self.time += 61
        self.error('try_later', lambda: self.service.email_start('anna@example.test', 'ip'))
        self.error('email_domain_not_enabled', lambda: self.service.email_start('real@gmail.com', 'ip'))
        actual = AuthService(Config(pepper='test-only-pepper-' * 3))
        self.addCleanup(actual.close)
        self.error('mail_transport_not_configured', lambda: actual.email_start('anna@example.test', 'ip'))

    def test_cleanup_does_not_bypass_resend_cooldown_and_csrf_can_refresh(self):
        signed = self.login()
        self.service.cleanup()
        self.error('try_later', lambda: self.service.email_start('anna@example.test', 'ip'))
        refreshed = self.service.csrf(signed['sessionToken'])['csrfToken']
        self.error('csrf_failed', lambda: self.service.require_csrf(signed['sessionToken'], signed['csrfToken']))
        self.service.require_csrf(signed['sessionToken'], refreshed)

    def test_oauth_pkce_binding_and_replay(self):
        flow = self.service.oauth_start()
        params = parse_qs(urlparse(flow['authorizationUrl']).query)
        self.assertEqual(params['code_challenge_method'], ['S256'])
        self.assertEqual(params['scope'], ['login:info'])
        self.assertNotIn('client_secret', params)
        state = params['state'][0]
        self.error('invalid_oauth_state', lambda: self.service.oauth_complete(state, 'attacker', 'code'))
        self.assertEqual(self.yandex.calls, 0)
        signed = self.service.oauth_complete(state, flow['binding'], 'code')
        self.assertTrue(signed['accountId'])
        self.error('invalid_oauth_state', lambda: self.service.oauth_complete(state, flow['binding'], 'code'))
        self.assertEqual(self.yandex.calls, 1)

    def test_linking_is_explicit_and_cannot_take_another_identity(self):
        first = self.login()
        second = self.login('bob@example.test')
        self.time += 61
        challenge = self.service.email_start('bob@example.test', 'ip', purpose='link', token=first['sessionToken'])
        self.error('identity_linked_elsewhere', lambda: self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode']))
        self.assertEqual(self.service.me(second['sessionToken'])['id'], second['accountId'])
        flow = self.service.oauth_start(token=first['sessionToken'])
        state = parse_qs(urlparse(flow['authorizationUrl']).query)['state'][0]
        linked = self.service.oauth_complete(state, flow['binding'], 'code')
        self.assertEqual(linked, {'accountId': first['accountId'], 'linked': True})
        self.assertEqual(len(self.service.me(first['sessionToken'])['identities']), 2)

    def test_last_identity_and_fresh_auth_and_revoked_link_session(self):
        signed = self.login()
        self.error('last_identity_required', lambda: self.service.unlink(signed['sessionToken'], 'email'))
        flow = self.service.oauth_start(token=signed['sessionToken'])
        state = parse_qs(urlparse(flow['authorizationUrl']).query)['state'][0]
        self.service.revoke(signed['sessionToken'], signed['sessionId'])
        self.error('reauthentication_required', lambda: self.service.oauth_complete(state, flow['binding'], 'code'))
        self.time += 61
        signed = self.login()
        self.time += 601
        self.error('reauthentication_required', lambda: self.service.delete_account(signed['sessionToken']))

    def test_accounts_cannot_revoke_each_others_sessions_and_deletion_cascades(self):
        first, second = self.login(), self.login('bob@example.test')
        self.service.revoke(first['sessionToken'], second['sessionId'])
        self.assertEqual(len(self.service.sessions(second['sessionToken'])), 1)
        self.service.delete_account(first['sessionToken'])
        self.error('session_expired', lambda: self.service.me(first['sessionToken']))
        self.assertEqual(len(self.service.me(second['sessionToken'])['identities']), 1)
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM accounts').fetchone()[0], 1)

    def request(self, path, body, headers=None, trust_proxy=False):
        class Connection:
            output = b''
            def makefile(self, *_):
                return io.BytesIO(request)
            def sendall(self, data):
                self.output += data
        payload = json.dumps(body).encode()
        parts = [f'POST {path} HTTP/1.0', 'Host: 127.0.0.1:8030', 'Content-Type: application/json', f'Content-Length: {len(payload)}']
        parts.extend(f'{key}: {value}' for key, value in (headers or {}).items())
        request = ('\r\n'.join(parts) + '\r\n\r\n').encode() + payload
        connection = Connection()
        handler_for(self.service, 8030, trust_proxy=trust_proxy)(connection, ('127.0.0.1', 9000), object())
        header, response = connection.output.split(b'\r\n\r\n', 1)
        return header.decode(), json.loads(response)

    def test_private_leaflet(self):
        owner = self.login()
        other = self.login('other@example.test')
        def call(user, csrf=True):
            return self.request('/api/account/leaflet', {}, {
                'Authorization': 'Bearer ' + user['sessionToken'],
                'X-CSRF-Token': user['csrfToken'] if csrf else '',
            })[1]
        with patch.dict('os.environ', APP_LEAFLET_ACCOUNT_ID=owner['accountId'], GIGACHAT_AUTH_KEY=''):
            self.assertFalse(self.service.me(owner['sessionToken'])['leafletSearch'])
            self.assertEqual(call(owner)['error'], 'leaflet_disabled')
            with patch.dict('os.environ', GIGACHAT_AUTH_KEY='test'), patch('server.leaflets.summary') as make:
                self.assertTrue(self.service.me(owner['sessionToken'])['leafletSearch'])
                self.assertFalse(self.service.me(other['sessionToken'])['leafletSearch'])
                self.assertEqual(call(other)['error'], 'leaflet_disabled')
                self.assertEqual(call(owner, False)['error'], 'csrf_failed')
                make.assert_not_called()
                make.return_value = {'description': 'ok'}
                self.assertEqual(call(owner), make.return_value)
                make.assert_called_once_with(owner['accountId'], {})

    def test_http_origin_csrf_and_cloud_gate(self):
        signed = self.login()
        headers, response = self.request('/api/auth/email/start', {'email': 'bob@example.test'}, {'Origin': 'https://attacker.invalid'})
        self.assertIn('403', headers)
        self.assertEqual(response['error'], 'origin_rejected')
        headers, response = self.request('/api/account/delete', {'confirmation': 'DELETE'}, {'Authorization': 'Bearer ' + signed['sessionToken']})
        self.assertEqual(response['error'], 'csrf_failed')
        headers, response = self.request('/api/account/snapshot', {'consent': True}, {
            'Authorization': 'Bearer ' + signed['sessionToken'], 'X-CSRF-Token': signed['csrfToken'],
        })
        self.assertIn('423', headers)
        self.assertEqual(response['error'], 'health_data_processing_not_enabled')
        self.assertIn('Cache-Control: no-store', headers)

    def test_rename_trims_and_rejects_empty_or_long_names(self):
        signed = self.login()
        self.assertEqual(self.service.rename(signed['sessionToken'], '  Анна ')['name'], 'Анна')
        self.error('invalid_name', lambda: self.service.rename(signed['sessionToken'], '   '))
        self.error('invalid_name', lambda: self.service.rename(signed['sessionToken'], 'А' * 41))
        self.assertEqual(self.service.me(signed['sessionToken'])['name'], 'Анна')

    def test_reauth_refreshes_the_same_session_with_the_accounts_own_address(self):
        signed = self.login()
        token = signed['sessionToken']
        self.time += 601
        self.error('reauthentication_required', lambda: self.service.delete_account(token))
        challenge = self.service.email_start('bob@example.test', 'ip', purpose='reauth', token=token)
        row = self.service.db.execute('SELECT email FROM email_challenges WHERE id=?', (challenge['challengeId'],)).fetchone()
        self.assertEqual(row['email'], 'anna@example.test')
        result = self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode'])
        self.assertEqual(result, {'accountId': signed['accountId'], 'reauthenticated': True})
        self.assertEqual(len(self.service.sessions(token)), 1)
        self.service.delete_account(token)
        self.error('session_expired', lambda: self.service.me(token))

    def test_reauth_needs_an_open_session(self):
        self.error('session_expired', lambda: self.service.email_start('', 'ip', purpose='reauth', token='missing'))

    def test_web_build_is_accepted_from_its_own_host_only(self):
        _, response = self.request('/api/auth/email/start', {'email': 'anna@example.test'}, {'Origin': 'http://127.0.0.1:8030'})
        self.assertIn('challengeId', response)
        self.time += 61
        _, response = self.request('/api/auth/email/start', {'email': 'anna@example.test'}, {'Origin': 'http://192.168.1.5:5180'})
        self.assertEqual(response['error'], 'origin_rejected')

    def test_browser_gets_the_session_only_as_an_httponly_cookie(self):
        challenge = self.service.email_start('anna@example.test', 'ip')
        body = {'challengeId': challenge['challengeId'], 'binding': challenge['binding'], 'code': challenge['devCode']}
        headers, response = self.request('/api/auth/email/verify', body, {'Origin': 'http://127.0.0.1:8030'})
        self.assertNotIn('sessionToken', response)
        self.assertIn('csrfToken', response)
        self.assertIn('aptechka_session=', headers)
        self.assertIn('HttpOnly', headers)
        self.time += 61
        challenge = self.service.email_start('anna@example.test', 'ip')
        body = {'challengeId': challenge['challengeId'], 'binding': challenge['binding'], 'code': challenge['devCode']}
        _, response = self.request('/api/auth/email/verify', body)
        self.assertIn('sessionToken', response)

    def test_older_development_database_is_migrated(self):
        import sqlite3
        db = sqlite3.connect(':memory:')
        db.executescript('''CREATE TABLE sessions (id TEXT PRIMARY KEY, account_id TEXT NOT NULL, token_hash TEXT NOT NULL UNIQUE,
            csrf_hash TEXT NOT NULL, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, last_seen_at INTEGER NOT NULL, device TEXT NOT NULL);
            CREATE TABLE email_challenges (id TEXT PRIMARY KEY, purpose TEXT CHECK(purpose IN ('signin','link')));
            INSERT INTO sessions VALUES ('s', 'a', 't', 'c', 5, 10, 5, 'd');''')
        from server.auth import migrate
        migrate(db)
        self.assertEqual(db.execute('SELECT authenticated_at FROM sessions').fetchone()[0], 5)
        self.assertIn('reauth', db.execute("SELECT sql FROM sqlite_master WHERE name='email_challenges'").fetchone()[0])
        self.assertEqual(db.execute('PRAGMA user_version').fetchone()[0], 6)
        self.assertIn('push_items', {row[0] for row in db.execute("SELECT name FROM sqlite_master")})



class AdminTests(unittest.TestCase):
    """The operator's own account: a real address, the code in the console,
    and the only account allowed to keep kits on the server."""

    def setUp(self):
        self.time = 1000000
        self.sent = []
        self.service = AuthService(Config(pepper='test-only-pepper-' * 3, dev_delivery=True,
            admin_emails=('owner@mail.test',)), now=lambda: self.time,
            admin_delivery=lambda email, code, purpose='signin': self.sent.append((email, code)))
        self.addCleanup(self.service.close)

    def login(self, email='owner@mail.test'):
        challenge = self.service.email_start(email, 'test-ip')
        code = challenge.get('devCode') or self.sent[-1][1]
        return self.service.email_verify(challenge['challengeId'], challenge['binding'], code)

    def error(self, code, action):
        with self.assertRaises(ApiError) as caught:
            action()
        self.assertEqual(caught.exception.code, code)

    def test_admin_code_goes_to_the_console_not_to_the_client(self):
        challenge = self.service.email_start(' Owner@Mail.test ', 'ip')
        self.assertNotIn('devCode', challenge)
        self.assertEqual(self.sent[0][0], 'owner@mail.test')
        signed = self.service.email_verify(challenge['challengeId'], challenge['binding'], self.sent[0][1])
        self.assertTrue(self.service.me(signed['sessionToken'])['cloudEnabled'])
        # Other real addresses are still refused in development.
        self.error('email_domain_not_enabled', lambda: self.service.email_start('other@mail.test', 'ip'))

    def test_only_admin_keeps_kits_and_revisions_guard_overwrites(self):
        tester = self.login('anna@example.test')['sessionToken']
        self.assertFalse(self.service.me(tester)['cloudEnabled'])
        self.error('health_data_processing_not_enabled', lambda: self.service.cloud_get(tester))
        self.error('health_data_processing_not_enabled', lambda: self.service.cloud_save(tester, 0, {}))

        token = self.login()['sessionToken']
        self.assertEqual(self.service.cloud_get(token), {'revision': 0, 'data': None, 'updatedAt': None})
        saved = self.service.cloud_save(token, 0, {'pharmacies': [{'id': 'home', 'name': 'Дом'}]})
        self.assertEqual(saved, {'revision': 1, 'updatedAt': self.time})
        self.error('revision_conflict', lambda: self.service.cloud_save(token, 0, {'pharmacies': []}))
        self.error('invalid_request', lambda: self.service.cloud_save(token, True, {}))
        self.assertEqual(self.service.cloud_save(token, 1, {'pharmacies': []})['revision'], 2)
        self.assertEqual(self.service.cloud_get(token)['data'], {'pharmacies': []})

    def test_deleting_the_account_deletes_its_kits(self):
        token = self.login()['sessionToken']
        self.service.cloud_save(token, 0, {'pharmacies': []})
        self.service.delete_account(token)
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM cloud_documents').fetchone()[0], 0)

    def test_http_cloud_routes_need_the_session_and_csrf(self):
        signed = self.login()
        auth = {'Authorization': 'Bearer ' + signed['sessionToken']}
        _, response = AuthTests.request(self, '/api/cloud/save', {'baseRevision': 0, 'data': {}}, auth)
        self.assertEqual(response['error'], 'csrf_failed')
        _, response = AuthTests.request(self, '/api/cloud/save', {'baseRevision': 0, 'data': {'a': 1}},
                                        {**auth, 'X-CSRF-Token': signed['csrfToken']})
        self.assertEqual(response['revision'], 1)


class ConsentTests(unittest.TestCase):
    """Cloud for everyone: the health-data consent signed with a code."""

    def setUp(self):
        self.time = 1000000
        self.service = AuthService(Config(pepper='test-only-pepper-' * 3, dev_delivery=True, cloud_for_all=True,
            health_consent=('2026-12-06', 'a' * 64)), now=lambda: self.time)
        self.addCleanup(self.service.close)

    def login(self, email='anna@example.test'):
        challenge = self.service.email_start(email, 'test-ip')
        return self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode'])['sessionToken']

    def sign(self, token, version='2026-12-06'):
        self.time += 1
        challenge = self.service.email_start('', 'ip', purpose='consent', token=token,
                                             document={'document': 'health', 'version': version})
        return self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode'], ip='203.0.113.5')

    def error(self, code, action):
        with self.assertRaises(ApiError) as caught:
            action()
        self.assertEqual(caught.exception.code, code)

    def test_cloud_opens_only_after_the_signed_consent(self):
        token = self.login()
        me = self.service.me(token)
        self.assertTrue(me['cloudOffered'])
        self.assertFalse(me['cloudEnabled'])
        self.assertEqual(me['healthConsentVersion'], '2026-12-06')
        self.error('health_data_processing_not_enabled', lambda: self.service.cloud_get(token))
        result = self.sign(token)
        self.assertEqual(result['consent'], {'version': '2026-12-06', 'signedAt': self.time, 'current': True})
        self.assertTrue(self.service.me(token)['cloudEnabled'])
        self.assertEqual(self.service.cloud_save(token, 0, {'pharmacies': []})['revision'], 1)
        row = self.service.db.execute('SELECT * FROM consents').fetchone()
        self.assertEqual((row['email'], row['version'], row['sha256'], row['ip'], row['method']),
                         ('anna@example.test', '2026-12-06', 'a' * 64, '203.0.113.5', 'email_otp'))

    def test_consent_code_right_after_sign_in_does_not_wait_for_the_pause(self):
        token = self.login()
        self.assertTrue(self.sign(token)['consent']['current'])
        self.time += 1
        self.error('try_later', lambda: self.service.email_start('anna@example.test', 'ip'))

    def test_code_signs_only_the_current_edition_once(self):
        token = self.login()
        self.time += 61
        self.error('consent_document_changed', lambda: self.service.email_start(
            '', 'ip', purpose='consent', token=token, document={'document': 'health', 'version': '2025-01-01'}))
        challenge = self.service.email_start('', 'ip', purpose='consent', token=token,
                                             document={'document': 'health', 'version': '2026-12-06'})
        self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode'])
        self.error('invalid_or_expired_code', lambda: self.service.email_verify(
            challenge['challengeId'], challenge['binding'], challenge['devCode']))

    def test_new_edition_closes_the_cloud_until_signed_again(self):
        token = self.login()
        self.sign(token)
        self.service.config = Config(pepper='test-only-pepper-' * 3, dev_delivery=True, cloud_for_all=True,
                                     health_consent=('2027-01-01', 'b' * 64))
        me = self.service.me(token)
        self.assertFalse(me['cloudEnabled'])
        self.assertFalse(me['healthConsent']['current'])
        self.time += 60
        self.sign(token, '2027-01-01')
        self.assertTrue(self.service.me(token)['cloudEnabled'])

    def test_revoking_deletes_the_cloud_copy_and_keeps_the_proof(self):
        token = self.login()
        self.sign(token)
        self.service.cloud_save(token, 0, {'pharmacies': []})
        me = self.service.revoke_consent(token)
        self.assertFalse(me['cloudEnabled'])
        self.assertIsNone(me['healthConsent'])
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM cloud_documents').fetchone()[0], 0)
        self.assertIsNotNone(self.service.db.execute('SELECT revoked_at FROM consents').fetchone()[0])

    def test_deleted_account_keeps_the_revoked_proof_for_three_years(self):
        token = self.login()
        self.sign(token)
        self.service.delete_account(token)
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM consents WHERE revoked_at IS NOT NULL').fetchone()[0], 1)
        self.time += 3 * 365 * 86400 + 1
        self.service.cleanup()
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM consents').fetchone()[0], 0)

    def test_without_cloud_for_all_signing_is_unavailable(self):
        self.service.config = Config(pepper='test-only-pepper-' * 3, dev_delivery=True, health_consent=('2026-12-06', 'a' * 64))
        token = self.login()
        self.assertFalse(self.service.me(token)['cloudOffered'])
        self.time += 61
        self.error('health_data_processing_not_enabled', lambda: self.service.email_start(
            '', 'ip', purpose='consent', token=token, document={'document': 'health', 'version': '2026-12-06'}))

    def test_production_accepts_any_mail_domain_but_development_does_not(self):
        sent = []
        service = AuthService(Config(pepper='test-only-pepper-' * 3, allowed_email_domains=('*',), mode='production'),
                              delivery=lambda email, code, purpose: sent.append((email, purpose)), now=lambda: self.time)
        self.addCleanup(service.close)
        challenge = service.email_start('ivan@yandex.ru', 'ip')
        self.assertNotIn('devCode', challenge)
        self.assertEqual(sent, [('ivan@yandex.ru', 'signin')])
        self.error('email_domain_not_enabled', lambda: self.service.email_start('ivan@yandex.ru', 'ip'))

    def test_http_signing_needs_csrf_and_takes_the_ip_from_the_proxy(self):
        challenge = self.service.email_start('anna@example.test', 'ip')
        signed = self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode'])
        auth = {'Authorization': 'Bearer ' + signed['sessionToken']}
        self.time += 61
        body = {'purpose': 'consent', 'document': {'document': 'health', 'version': '2026-12-06'}}
        _, response = AuthTests.request(self, '/api/auth/email/start', body, auth)
        self.assertEqual(response['error'], 'csrf_failed')
        _, started = AuthTests.request(self, '/api/auth/email/start', body, {**auth, 'X-CSRF-Token': signed['csrfToken']})
        verify = {'challengeId': started['challengeId'], 'binding': started['binding'], 'code': started['devCode']}
        _, response = AuthTests.request(self, '/api/auth/email/verify', verify,
                                        {**auth, 'X-CSRF-Token': signed['csrfToken'], 'X-Forwarded-For': '198.51.100.7'},
                                        trust_proxy=True)
        self.assertTrue(response['consent']['current'])
        self.assertEqual(self.service.db.execute('SELECT ip FROM consents').fetchone()[0], '198.51.100.7')
        _, response = AuthTests.request(self, '/api/account/consent/revoke', {},
                                        {**auth, 'X-CSRF-Token': signed['csrfToken']})
        self.assertFalse(response['cloudEnabled'])

    def test_consent_edition_is_read_from_the_published_page(self):
        from server.app import load_consent
        edition, digest = load_consent('web/legal')
        self.assertRegex(edition, r'^\d{4}-\d{2}-\d{2}$')
        self.assertEqual(len(digest), 64)
        self.assertIsNone(load_consent('missing-folder'))


if __name__ == '__main__':
    unittest.main()
