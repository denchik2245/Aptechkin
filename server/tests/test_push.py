import io
import json
import threading
import unittest

from server import webpush
from server.app import handler_for
from server.auth import ApiError, AuthService, Config
from server.push import PushService, general_text

if webpush.available():
    from cryptography.hazmat.primitives import hashes, hmac as crypto_hmac
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM

# RFC 8291, appendix A.
RFC_PLAINTEXT = b'When I grow up, I want to be a watermelon'
RFC_SENDER_PRIVATE = 'yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw'
RFC_RECEIVER_PRIVATE = 'q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94'
RFC_RECEIVER_PUBLIC = 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4'
RFC_SALT = 'DGv6ra1nlYgDCS1FRnbzlw'
RFC_AUTH = 'BTBZMqHH6r4Tts7J_aSIgg'
RFC_OUTPUT = ('DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN')

APPLE = 'https://web.push.apple.com/QGuQyavXutnMH8l3xRhDDE'


def private_key(text):
    return ec.derive_private_key(int.from_bytes(webpush.b64decode(text), 'big'), ec.SECP256R1())


def decrypt(body, receiver_key, auth):
    """The browser's side of RFC 8291, to check what the server sent."""
    salt, idlen = body[:16], body[20]
    sender = body[21:21 + idlen]
    receiver = webpush._public_bytes(receiver_key)
    shared = receiver_key.exchange(ec.ECDH(), ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), sender))
    key_prk = webpush._hmac(webpush.b64decode(auth), shared)
    ikm = webpush._hmac(key_prk, b'WebPush: info\x00' + receiver + sender + b'\x01')
    prk = webpush._hmac(salt, ikm)
    cek = webpush._hmac(prk, b'Content-Encoding: aes128gcm\x00\x01')[:16]
    nonce = webpush._hmac(prk, b'Content-Encoding: nonce\x00\x01')[:12]
    record = AESGCM(cek).decrypt(nonce, body[21 + idlen:], None)
    assert record.endswith(b'\x02')
    return record[:-1]


@unittest.skipUnless(webpush.available(), 'needs the cryptography package')
class WebPushCryptoTests(unittest.TestCase):
    def test_rfc8291_example(self):
        body = webpush.encrypt(RFC_PLAINTEXT, RFC_RECEIVER_PUBLIC, RFC_AUTH,
                               sender_key=private_key(RFC_SENDER_PRIVATE), salt=webpush.b64decode(RFC_SALT))
        self.assertEqual(webpush.b64encode(body), RFC_OUTPUT)

    def test_random_keys_round_trip(self):
        receiver = ec.generate_private_key(ec.SECP256R1())
        auth = webpush.b64encode(b'0123456789abcdef')
        message = 'Я · Ибупрофен, 200 мг · 13:00'.encode()
        body = webpush.encrypt(message, webpush.b64encode(webpush._public_bytes(receiver)), auth)
        self.assertEqual(decrypt(body, receiver, auth), message)

    def test_vapid_token_is_es256_and_renewed_hourly(self):
        now = [1000000]
        vapid = webpush.Vapid(ec.generate_private_key(ec.SECP256R1()), 'https://aptechkin-app.ru/', now=lambda: now[0])
        header = vapid.authorization(APPLE)
        self.assertTrue(header.startswith('vapid t='))
        token = header[8:].split(', k=')[0]
        self.assertTrue(header.endswith(', k=' + vapid.public_key))
        head, claims, signature = token.split('.')
        payload = json.loads(webpush.b64decode(claims))
        self.assertEqual(payload['aud'], 'https://web.push.apple.com')
        self.assertEqual(payload['sub'], 'https://aptechkin-app.ru/')
        self.assertLessEqual(payload['exp'] - now[0], 24 * 3600)
        raw = webpush.b64decode(signature)
        vapid.key.public_key().verify(
            encode_dss_signature(int.from_bytes(raw[:32], 'big'), int.from_bytes(raw[32:], 'big')),
            f'{head}.{claims}'.encode(), ec.ECDSA(hashes.SHA256()))
        now[0] += 1800
        self.assertEqual(vapid.token('https://web.push.apple.com'), token)
        now[0] += 1801
        self.assertNotEqual(vapid.token('https://web.push.apple.com'), token)

    def test_only_push_services_are_accepted(self):
        for good in (APPLE, 'https://fcm.googleapis.com/fcm/send/abc', 'https://updates.push.services.mozilla.com/wpush/v2/x',
                     'https://wns2-par02p.notify.windows.com/w/?token=x'):
            self.assertTrue(webpush.valid_endpoint(good), good)
        for bad in ('http://web.push.apple.com/x', 'https://127.0.0.1/x', 'https://evilpush.apple.com.example/x',
                    'https://web.push.apple.com:8443/x', 'https://user@web.push.apple.com/x', None, 42):
            self.assertFalse(webpush.valid_endpoint(bad), bad)


@unittest.skipUnless(webpush.available(), 'needs the cryptography package')
class PushServiceTests(unittest.TestCase):
    def setUp(self):
        self.time = 2000000
        self.service = AuthService(Config(pepper='test-only-pepper-' * 3, dev_delivery=True), now=lambda: self.time)
        self.addCleanup(self.service.close)
        self.sent = []
        self.status = 201
        self.logs = []
        vapid = webpush.Vapid(ec.generate_private_key(ec.SECP256R1()), 'https://aptechkin-app.ru/', now=lambda: self.time)
        self.push = PushService(self.service, vapid, sender=self.fake_send, log=self.logs.append)
        self.receiver = ec.generate_private_key(ec.SECP256R1())
        self.subscription = {'endpoint': APPLE, 'keys': {
            'p256dh': webpush.b64encode(webpush._public_bytes(self.receiver)),
            'auth': webpush.b64encode(b'fedcba9876543210')}}

    def fake_send(self, vapid, endpoint, p256dh, auth, message, *, ttl, urgency, topic):
        self.sent.append({'endpoint': endpoint, 'message': message, 'ttl': ttl, 'urgency': urgency, 'topic': topic})
        return self.status

    def item(self, id=1, at=None, kind='intake', **extra):
        return {'id': id, 'at': at if at is not None else self.time + 600, 'kind': kind, 'tag': f'i{id}',
                'time': '13:00', 'count': 1, 'title': 'Я · Ибупрофен, 200 мг', 'body': '13:00 · 1 таблетка',
                'intakes': ['r1|2026-12-06'], **extra}

    def tick(self):
        return self.push.tick(threading.Lock())

    def test_server_keeps_and_sends_general_texts_only(self):
        device = self.push.register(self.subscription)
        # Even if a client sends names, the server neither keeps nor sends them.
        result = self.push.plan(device['deviceId'], device['secret'], [self.item()])
        self.assertEqual(result, {'planned': 1})
        stored = dict(self.service.db.execute('SELECT * FROM push_items').fetchone())
        self.assertNotIn('Ибупрофен', json.dumps(stored, ensure_ascii=False))
        self.assertEqual(self.tick(), 0)
        self.time += 600
        self.assertEqual(self.tick(), 1)
        message = self.sent[0]['message']
        self.assertEqual((message['title'], message['body']), general_text('intake', '13:00', 1))
        self.assertEqual(message['body'], '13:00 · Откройте Аптечкин, чтобы отметить приём')
        self.assertEqual((message['tag'], message['kind'], message['intakes']), ('i1', 'intake', ['r1|2026-12-06']))
        self.assertEqual((self.sent[0]['urgency'], self.sent[0]['topic'], self.sent[0]['ttl']), ('high', 'i1', 3600))
        self.assertEqual(self.tick(), 0, 'sent once')

    def test_several_intakes_and_stock_texts(self):
        device = self.push.register(self.subscription)
        self.push.plan(device['deviceId'], device['secret'],
                       [self.item(1, count=2), self.item(2, self.time + 601, kind='stock')])
        self.time += 700
        self.tick()
        self.assertEqual([push['message']['title'] for push in self.sent],
                         ['Время приёма лекарств', 'Пора пополнить запас'])

    def test_new_plan_replaces_unsent_and_does_not_repeat_sent(self):
        device = self.push.register(self.subscription)
        args = device['deviceId'], device['secret']
        self.push.plan(*args, [self.item(1, self.time + 60), self.item(2, self.time + 120), self.item(3, self.time + 180)])
        self.time += 60
        self.tick()
        # The intake was marked in the app: its repeats are gone from the plan.
        self.push.plan(*args, [self.item(1, self.time - 60 + 60), self.item(3, self.time + 120)])
        self.time += 200
        self.tick()
        self.assertEqual([push['message']['tag'] for push in self.sent], ['i1', 'i3'])

    def test_missed_pushes_are_dropped_after_their_grace(self):
        device = self.push.register(self.subscription)
        self.push.plan(device['deviceId'], device['secret'], [self.item(1), self.item(2, kind='digest')])
        self.time += 600 + 1801
        self.tick()
        self.assertEqual([push['message']['kind'] for push in self.sent], ['digest'])
        self.assertEqual(self.sent[0]['message']['title'], 'Проверьте аптечки')

    def test_gone_subscription_drops_device_and_failures_are_retried(self):
        device = self.push.register(self.subscription)
        self.push.plan(device['deviceId'], device['secret'], [self.item(1), self.item(2, self.time + 700)])
        self.time += 600
        self.status = 503
        self.tick()
        self.tick()
        self.tick()
        self.tick()
        self.assertEqual(len(self.sent), 3, 'at most three attempts')
        self.status = 410
        self.time += 100
        self.tick()
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM push_devices').fetchone()[0], 0)
        with self.assertRaises(ApiError) as caught:
            self.push.plan(device['deviceId'], device['secret'], [])
        self.assertEqual(caught.exception.code, 'unknown_device')
        self.assertTrue(all('web.push.apple.com' in line and 'Ибупрофен' not in line for line in self.logs))

    def test_register_keeps_device_and_checks_secret_and_input(self):
        device = self.push.register(self.subscription)
        again = self.push.register(self.subscription, device['deviceId'], device['secret'])
        self.assertEqual(again['deviceId'], device['deviceId'])
        # Storage lost: the same subscription comes as a new device.
        other = self.push.register(self.subscription, device['deviceId'], 'wrong')
        self.assertNotEqual(other['deviceId'], device['deviceId'])
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM push_devices').fetchone()[0], 1)
        for bad in ({'endpoint': 'https://example.com/x', 'keys': self.subscription['keys']},
                    {'endpoint': APPLE, 'keys': {'p256dh': 'AAAA', 'auth': 'AAAA'}}, None):
            with self.assertRaises(ApiError):
                self.push.register(bad)
        for bad_item in (self.item(kind='spam'), self.item(time='1300'), self.item(tag='a/b'), self.item(at='soon'),
                         self.item(count=99), self.item(at=self.time + 30 * 86400)):
            with self.assertRaises(ApiError):
                self.push.plan(other['deviceId'], other['secret'], [bad_item])
        self.assertEqual(self.push.unregister(other['deviceId'], other['secret']), {'unregistered': True})

    def test_registrations_are_rate_limited_by_address(self):
        for n in range(30):
            self.push.register({**self.subscription, 'endpoint': f'{APPLE}{n}'}, ip='1.2.3.4')
        with self.assertRaises(ApiError) as caught:
            self.push.register({**self.subscription, 'endpoint': APPLE + 'x'}, ip='1.2.3.4')
        self.assertEqual(caught.exception.code, 'try_later')

    def request(self, method, path, body=None, headers=None):
        class Connection:
            output = b''
            def makefile(self, *_):
                return io.BytesIO(request)
            def sendall(self, data):
                self.output += data
        payload = json.dumps(body).encode() if body is not None else b''
        parts = [f'{method} {path} HTTP/1.0', 'Host: 127.0.0.1:8030']
        if body is not None:
            parts += ['Content-Type: application/json', f'Content-Length: {len(payload)}']
        parts.extend(f'{key}: {value}' for key, value in (headers or {}).items())
        request = ('\r\n'.join(parts) + '\r\n\r\n').encode() + payload
        connection = Connection()
        handler_for(self.service, 8030, push=self.push)(connection, ('127.0.0.1', 9000), object())
        header, response = connection.output.split(b'\r\n\r\n', 1)
        return header.decode().split('\r\n')[0], json.loads(response)

    def test_http_routes(self):
        status, key = self.request('GET', '/api/push/key')
        self.assertIn('200', status)
        self.assertEqual(key['publicKey'], self.push.vapid.public_key)
        status, device = self.request('POST', '/api/push/register', {'subscription': self.subscription})
        self.assertIn('200', status)
        status, result = self.request('POST', '/api/push/plan',
                                      {'deviceId': device['deviceId'], 'secret': device['secret'], 'items': [self.item()]})
        self.assertEqual(result, {'planned': 1})
        status, result = self.request('POST', '/api/push/plan', {'deviceId': device['deviceId'], 'secret': 'x', 'items': []})
        self.assertIn('404', status)
        self.assertEqual(result['error'], 'unknown_device')

    def test_push_off_without_key(self):
        push = PushService(self.service, None)
        with self.assertRaises(ApiError) as caught:
            push.public_key()
        self.assertEqual((caught.exception.status, caught.exception.code), (503, 'push_not_configured'))
        self.assertEqual(push.tick(threading.Lock()), 0)


if __name__ == '__main__':
    unittest.main()
