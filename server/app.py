"""HTTP adapter of the account API.

Listens on 127.0.0.1 only. In production a reverse proxy (deploy/Caddyfile)
terminates HTTPS on the public address and passes /api/* here; see
deploy/README.md. Development: tools/run_api.js.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import smtplib
import ssl
import sys
import threading
from email.message import EmailMessage
from email.utils import formatdate, make_msgid
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from server import leaflets, webpush
from server.auth import ApiError, AuthService, Config
from server.push import PushService

LETTERS = {
    'signin': ('Код входа в Аптечкин', 'Код для входа в «Аптечкин»: {code}\n\nДействует 10 минут. Никому не сообщайте код. '
               'Если вы не входили в приложение, просто удалите это письмо.'),
    'link': ('Код подтверждения почты', 'Код, чтобы привязать эту почту к аккаунту «Аптечкина»: {code}\n\nДействует 10 минут. '
             'Никому не сообщайте код.'),
    'reauth': ('Код подтверждения', 'Код, чтобы подтвердить действие в аккаунте «Аптечкина»: {code}\n\nДействует 10 минут. '
               'Если это были не вы, никому не сообщайте код.'),
    'consent': ('Подписание согласия', 'Код, чтобы подписать согласие на обработку данных о здоровье и включить сохранение '
                'аптечек в облаке «Аптечкина»: {code}\n\nВвод кода — ваша простая электронная подпись под согласием. '
                'Действует 10 минут. Никому не сообщайте код.'),
}


def smtp_delivery(email, code, purpose='signin'):
    host, sender = os.environ['SMTP_HOST'], os.environ['SMTP_FROM']
    subject, text = LETTERS.get(purpose, LETTERS['signin'])
    message = EmailMessage()
    message['From'], message['To'], message['Subject'] = sender, email, subject
    message['Date'] = formatdate(localtime=True)
    message['Message-ID'] = make_msgid(domain=sender.rsplit('@', 1)[-1].strip('> '))
    message.set_content(text.format(code=code))
    port = int(os.environ.get('SMTP_PORT', '465'))
    context = ssl.create_default_context()
    if os.environ.get('SMTP_STARTTLS') == '1':
        with smtplib.SMTP(host, port, timeout=10) as client:
            client.starttls(context=context)
            client.login(os.environ['SMTP_USER'], os.environ['SMTP_PASSWORD'])
            client.send_message(message)
    else:
        with smtplib.SMTP_SSL(host, port, context=context, timeout=10) as client:
            client.login(os.environ['SMTP_USER'], os.environ['SMTP_PASSWORD'])
            client.send_message(message)


def load_consent(legal_dir):
    """(edition, SHA-256) of health-consent.html, or None if it is missing."""
    path = Path(legal_dir) / 'health-consent.html'
    if not path.is_file():
        return None
    content = path.read_bytes()
    match = re.search(rb'<meta name="document-version" content="([^"]+)"', content)
    if not match:
        return None
    return match.group(1).decode(), hashlib.sha256(content).hexdigest()


def handler_for(service: AuthService, port: int, extra_origins=(), *, secure_cookies=False, trust_proxy=False,
                push: PushService | None = None, lock=None):
    allowed_origins = {f'http://127.0.0.1:{port}', *extra_origins}
    secure = '; Secure' if secure_cookies else ''
    # The service holds one SQLite connection: requests read their bodies
    # concurrently, then take turns inside the service (and with the push
    # sender thread, which shares the lock).
    lock = lock or threading.Lock()
    push = push or PushService(service, None)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            # The default access logger would expose OAuth codes in the request URL.
            pass

        def _cookie(self, name):
            cookie = SimpleCookie()
            cookie.load(self.headers.get('Cookie', ''))
            return cookie[name].value if name in cookie else ''

        def _token(self):
            header = self.headers.get('Authorization', '')
            return header[7:] if header.startswith('Bearer ') else self._cookie('aptechka_session')

        def _client_ip(self):
            # Behind the proxy every request comes from 127.0.0.1; Caddy sets
            # X-Forwarded-For to the real address (the last entry is its own).
            forwarded = self.headers.get('X-Forwarded-For', '')
            if trust_proxy and forwarded:
                return forwarded.split(',')[-1].strip()[:64]
            return self.client_address[0]

        def _response(self, status, body, cookies=()):
            payload = json.dumps(body, ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.send_header('Content-Length', str(len(payload)))
            self.send_header('Cache-Control', 'no-store')
            self.send_header('X-Content-Type-Options', 'nosniff')
            self.send_header('Referrer-Policy', 'no-referrer')
            self.send_header('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'")
            for cookie in cookies:
                self.send_header('Set-Cookie', cookie)
            self.end_headers()
            self.wfile.write(payload)

        def _clear_session_cookie(self):
            return f'aptechka_session=; HttpOnly; SameSite=Strict; Path=/api; Max-Age=0{secure}'

        def _session_response(self, result, *, callback=False, browser=False):
            cookies = []
            if 'sessionToken' in result:
                cookies.append(f"aptechka_session={result['sessionToken']}; HttpOnly; SameSite=Strict; Path=/api; Max-Age=2592000{secure}")
            if browser:
                # A page gets the session only as the HttpOnly cookie; the bearer
                # token in the body is for native clients, which send no Origin.
                result = {key: value for key, value in result.items() if key != 'sessionToken'}
            if callback:
                cookies.append(f'aptechka_oauth=; HttpOnly; SameSite=Lax; Path=/api/auth/yandex/callback; Max-Age=0{secure}')
                result = {key: value for key, value in result.items() if key not in ('sessionToken', 'csrfToken')}
            self._response(200, result, cookies)

        def do_GET(self):
            try:
                with lock:
                    self._get()
            except ApiError as error:
                self._response(error.status, {'error': error.code})
            except Exception:
                self._response(500, {'error': 'internal_error'})

        def _get(self):
            service.cleanup()
            parsed = urlparse(self.path)
            if parsed.path == '/api/health':
                self._response(200, {'mode': service.config.mode, 'cloudEnabled': service.config.cloud_for_all})
            elif parsed.path == '/api/auth/providers':
                self._response(200, {'region': 'RU', 'providers': [
                    {'id': 'email', 'enabled': service.config.dev_delivery or service.delivery is not None},
                    {'id': 'yandex', 'enabled': bool(service.config.yandex_client_id and service.config.yandex_client_secret)},
                    {'id': 'vk', 'enabled': False, 'reason': 'not_configured'},
                    {'id': 'google', 'enabled': False, 'reason': 'disabled_for_ru'},
                    {'id': 'apple', 'enabled': False, 'reason': 'distribution_review_required'},
                ]})
            elif parsed.path == '/api/account':
                self._response(200, service.me(self._token()))
            elif parsed.path == '/api/account/sessions':
                self._response(200, {'sessions': service.sessions(self._token())})
            elif parsed.path == '/api/account/csrf':
                self._response(200, service.csrf(self._token()))
            elif parsed.path == '/api/cloud':
                self._response(200, service.cloud_get(self._token()))
            elif parsed.path == '/api/kits':
                self._response(200, service.kits.list(self._token()))
            elif parsed.path == '/api/push/key':
                self._response(200, push.public_key())
            elif parsed.path == '/api/auth/yandex/callback':
                query = parse_qs(parsed.query)
                result = service.oauth_complete(query.get('state', [''])[0], self._cookie('aptechka_oauth'), query.get('code', [''])[0])
                self._session_response(result, callback=True)
            else:
                raise ApiError(404, 'not_found')

        def do_POST(self):
            try:
                # No wildcard CORS, redirects, or trust in X-Forwarded-For at this layer.
                origin = self.headers.get('Origin')
                # The web build reaches the API on its own origin (tools/serve_web.js
                # or the HTTPS proxy keep Host), so a page is accepted from the
                # host it was requested at. Native clients send no Origin.
                host = self.headers.get('Host', '')
                same_host = origin in (f'http://{host}', f'https://{host}')
                if origin is not None and origin not in allowed_origins and not same_host:
                    raise ApiError(403, 'origin_rejected')
                if self.headers.get('Content-Type', '').split(';')[0] != 'application/json':
                    raise ApiError(415, 'json_required')
                path = urlparse(self.path).path
                length = int(self.headers.get('Content-Length', '0'))
                # Kits with every package, course and intake fit in a few hundred KB;
                # a photo is at most 1.5 MB (2 MB in base64).
                limits = {'/api/cloud/save': 8 * 1024 * 1024, '/api/kits/save': 4 * 1024 * 1024,
                          '/api/kits/share': 4 * 1024 * 1024, '/api/photos/upload': 2200 * 1024}
                limit = limits.get(path, 131072)
                if not 0 < length <= limit:
                    raise ApiError(413, 'invalid_body_size')
                body = json.loads(self.rfile.read(length))
                if not isinstance(body, dict):
                    raise ApiError(400, 'invalid_json')
                if path == '/api/account/leaflet':
                    token = self._token()
                    with lock:
                        service.require_csrf(token, self.headers.get('X-CSRF-Token', ''))
                        account = service.leaflet_account(token)
                    # Do not block sign-in, sync or other users during external I/O.
                    result = leaflets.summary(account, body)
                    with lock:
                        service.leaflet_account(token)
                    self._response(200, result)
                    return
                with lock:
                    self._post(path, body, origin)
            except ApiError as error:
                self._response(error.status, {'error': error.code})
            except (KeyError, ValueError, TypeError):
                self._response(400, {'error': 'invalid_request'})
            except Exception:
                self._response(500, {'error': 'internal_error'})

        def _post(self, path, body, origin):
            token = self._token()
            protected = (path.startswith(('/api/account', '/api/cloud', '/api/kits', '/api/photos'))
                         or path in ('/api/auth/logout', '/api/invites/accept')
                         or body.get('purpose') in ('link', 'reauth', 'consent'))
            if protected:
                service.require_csrf(token, self.headers.get('X-CSRF-Token', ''))
            service.cleanup()
            if path == '/api/auth/email/start':
                self._response(200, service.email_start(body.get('email'), self._client_ip(), purpose=body.get('purpose', 'signin'),
                                                        token=token, document=body.get('document')))
            elif path == '/api/auth/email/verify':
                result = service.email_verify(body['challengeId'], body['binding'], body['code'],
                                              device=body.get('device', 'Development device'), ip=self._client_ip())
                self._session_response(result, browser=origin is not None)
            elif path == '/api/auth/yandex/start':
                if body.get('purpose', 'signin') not in ('signin', 'link'):
                    raise ApiError(400, 'invalid_purpose')
                linking = body.get('purpose') == 'link'
                result = service.oauth_start(token=token if linking else '')
                binding = result.pop('binding')
                self._response(200, result, [f'aptechka_oauth={binding}; HttpOnly; SameSite=Lax; Path=/api/auth/yandex/callback; Max-Age=600{secure}'])
            elif path == '/api/auth/logout':
                session = service._session(token)
                service.revoke(token, session['id'])
                self._response(200, {'signedOut': True}, [self._clear_session_cookie()])
            elif path == '/api/push/register':
                self._response(200, push.register(body.get('subscription'), body.get('deviceId'), body.get('secret'),
                                                  ip=self._client_ip()))
            elif path == '/api/push/plan':
                self._response(200, push.plan(body.get('deviceId'), body.get('secret'), body.get('items')))
            elif path == '/api/push/unregister':
                self._response(200, push.unregister(body.get('deviceId'), body.get('secret')))
            elif path == '/api/cloud/save':
                self._response(200, service.cloud_save(token, body.get('baseRevision'), body.get('data')))
            elif path.startswith(('/api/kits', '/api/invites', '/api/photos')):
                self._response(200, self._kits(path, body, token))
            elif path == '/api/account/name':
                self._response(200, service.rename(token, body.get('name')))
            elif path == '/api/account/consent/revoke':
                self._response(200, service.revoke_consent(token))
            elif path == '/api/account/sessions/revoke':
                service.revoke(token, body['sessionId'])
                self._response(200, {'revoked': True})
            elif path == '/api/account/identities/unlink':
                service.unlink(token, body['provider'])
                self._response(200, {'unlinked': True})
            elif path == '/api/account/delete':
                if body.get('confirmation') != 'DELETE':
                    raise ApiError(400, 'confirmation_required')
                service.delete_account(token)
                self._response(200, {'deleted': True}, [self._clear_session_cookie()])
            elif path in ('/api/account/snapshot', '/api/account/health-consent'):
                # A client checkbox/flag is NOT evidence of consent: it is signed
                # with a code (purpose 'consent').
                raise ApiError(423, 'health_data_processing_not_enabled')
            else:
                raise ApiError(404, 'not_found')

        def _kits(self, path, body, token):
            kits = service.kits
            kit = body.get('kitId')
            routes = {
                '/api/kits/share': lambda: kits.share(token, kit, body.get('data')),
                '/api/kits/save': lambda: kits.save(token, kit, body.get('baseRevision'), body.get('data')),
                '/api/kits/delete': lambda: kits.delete(token, kit),
                '/api/kits/leave': lambda: kits.leave(token, kit),
                '/api/kits/invite': lambda: kits.invite(token, kit, body.get('role')),
                '/api/kits/invite/revoke': lambda: kits.revoke_invite(token, kit, body.get('inviteId')),
                '/api/kits/member': lambda: kits.set_role(token, kit, body.get('accountId'), body.get('role')),
                '/api/kits/member/remove': lambda: kits.remove_member(token, kit, body.get('accountId')),
                '/api/invites/preview': lambda: kits.preview(body.get('token'), token),
                '/api/invites/accept': lambda: kits.accept(token, body.get('token')),
                '/api/invites/decline': lambda: kits.decline(body.get('token')),
                '/api/photos/upload': lambda: kits.upload_photo(token, body.get('id'), body.get('contentType'), body.get('data')),
                '/api/photos/get': lambda: kits.photo(token, body.get('id')),
                '/api/photos/delete': lambda: kits.delete_photo(token, body.get('id')),
            }
            if path not in routes:
                raise ApiError(404, 'not_found')
            return routes[path]()

    return Handler


def _list(name, default=''):
    return tuple(item.strip() for item in os.environ.get(name, default).split(',') if item.strip())


def _vapid(database: Path):
    """The VAPID key (`APP_VAPID_KEY`, by default next to the database),
    made on the first start. None without the `cryptography` package."""
    if not webpush.available():
        return None
    path = Path(os.environ.get('APP_VAPID_KEY', str(database.parent / 'vapid.pem')))
    return webpush.Vapid.from_file(path, os.environ.get('APP_PUSH_SUBJECT', 'https://aptechkin-app.ru/'))


def _push_loop(push: PushService, lock, stop: threading.Event):
    """Sends the pushes whose time has come, every 15 seconds."""
    rounds = 0
    while not stop.wait(15):
        try:
            push.tick(lock)
            rounds += 1
            if rounds % 240 == 0:
                with lock:
                    push.cleanup()
                    push.auth.kits.collect_photos()
        except Exception as error:  # the loop must survive anything
            print(f'Push sender: {type(error).__name__}', flush=True)


def main():
    port = int(os.environ.get('APP_PORT', '8030'))
    database = Path(os.environ.get('APP_DATABASE', 'server/.data/accounts.sqlite'))
    database.parent.mkdir(parents=True, exist_ok=True)
    production = os.environ.get('APP_MODE') == 'production'
    dev_mail = os.environ.get('APP_DEV_MAIL') == '1'
    delivery = smtp_delivery if os.environ.get('SMTP_HOST') else None
    secure_cookies = os.environ.get('APP_SECURE_COOKIES') == '1'
    if production:
        # Refuse to start half-configured rather than leak test behaviour.
        problems = [text for bad, text in [
            (dev_mail, 'APP_DEV_MAIL must be off'),
            (delivery is None, 'SMTP_HOST and the other SMTP_* variables are required'),
            (not secure_cookies, 'APP_SECURE_COOKIES=1 is required (HTTPS)'),
        ] if bad]
        if problems:
            sys.exit('Production configuration: ' + '; '.join(problems))
    legal_dir = os.environ.get('APP_LEGAL_DIR', 'web/legal')
    consent = load_consent(legal_dir)
    redirect = os.environ.get('YANDEX_REDIRECT_URI', f'http://127.0.0.1:{port}/api/auth/yandex/callback')
    config = Config(
        pepper=os.environ.get('APP_PEPPER', ''), database=str(database),
        dev_delivery=dev_mail and not production,
        allowed_email_domains=tuple(item.lower() for item in _list('APP_EMAIL_DOMAINS', 'example.test')),
        yandex_client_id=os.environ.get('YANDEX_CLIENT_ID', ''),
        yandex_client_secret=os.environ.get('YANDEX_CLIENT_SECRET', ''),
        yandex_redirect_uri=redirect,
        admin_emails=tuple(item.lower() for item in _list('APP_ADMIN_EMAILS')),
        cloud_for_all=os.environ.get('APP_CLOUD_FOR_ALL') == '1',
        health_consent=consent,
        mode='production' if production else 'development',
    )
    service = AuthService(config, delivery=delivery)
    database.chmod(0o600)
    push = PushService(service, _vapid(database))
    lock = threading.Lock()
    handler = handler_for(service, port, _list('APP_ALLOWED_ORIGINS'), secure_cookies=secure_cookies,
                          trust_proxy=os.environ.get('APP_TRUST_PROXY') == '1', push=push, lock=lock)
    stop = threading.Event()
    threading.Thread(target=_push_loop, args=(push, lock, stop), daemon=True, name='push').start()
    # Only loopback: the public side is the HTTPS proxy.
    server = ThreadingHTTPServer(('127.0.0.1', port), handler)
    server.daemon_threads = True
    cloud = 'everyone with the signed consent' if config.cloud_for_all else f'{len(config.admin_emails)} admin account(s) only'
    edition = consent[0] if consent else f'not found in {legal_dir}'
    pushes = 'on' if push.enabled else 'off (no `cryptography` package)'
    print(f'Account API ({config.mode}): http://127.0.0.1:{port}; cloud: {cloud}; health consent: {edition}; '
          f'web push: {pushes}', flush=True)
    try:
        server.serve_forever()
    finally:
        stop.set()
        server.server_close()
        service.close()


if __name__ == '__main__':
    main()
