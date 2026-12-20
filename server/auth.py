"""Executable development foundation. Only synthetic accounts should be used.

Tokens and one-time codes are HMAC hashed at rest; no provider token is persisted.
Public deployment requires the production controls documented in docs/accounts.md.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import time
import uuid
from contextlib import contextmanager
from dataclasses import dataclass
from urllib.parse import urlencode
from urllib.request import Request, urlopen


class ApiError(Exception):
    def __init__(self, status: int, code: str):
        self.status, self.code = status, code
        super().__init__(code)


@dataclass(frozen=True)
class Config:
    pepper: str
    database: str = ':memory:'
    dev_delivery: bool = False
    allowed_email_domains: tuple[str, ...] = ('example.test',)
    # The operator's own addresses (APP_ADMIN_EMAILS). Their codes go to the
    # server console, not to the client, and only their accounts may keep
    # kits in the cloud until the legal conditions of docs/accounts.md are met.
    admin_emails: tuple[str, ...] = ()
    # Cloud storage for every account that signed the health-data consent
    # (APP_CLOUD_FOR_ALL=1). Off: only admin accounts keep kits on the server.
    cloud_for_all: bool = False
    # The consent document the server accepts signatures for: its edition
    # (`document-version` of web/legal/health-consent.html) and SHA-256 of
    # the file. None — signing is unavailable.
    health_consent: tuple[str, str] | None = None
    # `('*',)` in allowed_email_domains — any domain (production with real mail).
    mode: str = 'development'
    yandex_client_id: str = ''
    yandex_client_secret: str = ''
    yandex_redirect_uri: str = 'http://127.0.0.1:8030/api/auth/yandex/callback'

    def __post_init__(self):
        if len(self.pepper.encode()) < 32:
            raise ValueError('APP_PEPPER must contain at least 32 bytes')
        if not self.yandex_redirect_uri.startswith(('https://', 'http://127.0.0.1:')):
            raise ValueError('OAuth redirect URI must be HTTPS or loopback in development')


SCHEMA = '''
PRAGMA foreign_keys = ON;
CREATE TABLE IF NOT EXISTS accounts (
  id TEXT PRIMARY KEY, name TEXT NOT NULL, created_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS identities (
  provider TEXT NOT NULL CHECK(provider IN ('email','yandex')),
  subject TEXT NOT NULL, account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  created_at INTEGER NOT NULL, PRIMARY KEY(provider, subject), UNIQUE(account_id, provider)
);
CREATE TABLE IF NOT EXISTS sessions (
  id TEXT PRIMARY KEY, account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  token_hash TEXT NOT NULL UNIQUE, csrf_hash TEXT NOT NULL, created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL, last_seen_at INTEGER NOT NULL, device TEXT NOT NULL,
  authenticated_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS email_challenges (
  id TEXT PRIMARY KEY, email TEXT NOT NULL, code_hash TEXT NOT NULL, binding_hash TEXT NOT NULL,
  purpose TEXT NOT NULL CHECK(purpose IN ('signin','link','reauth','consent')), session_id TEXT,
  created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0,
  consumed INTEGER NOT NULL DEFAULT 0, document TEXT
);
CREATE TABLE IF NOT EXISTS oauth_challenges (
  state_hash TEXT PRIMARY KEY, binding_hash TEXT NOT NULL, verifier TEXT NOT NULL,
  session_id TEXT, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL,
  consumed INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS rate_events (key_hash TEXT NOT NULL, occurred_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS rate_events_key ON rate_events(key_hash, occurred_at);
CREATE TABLE IF NOT EXISTS cloud_documents (
  account_id TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
  revision INTEGER NOT NULL, data TEXT NOT NULL, updated_at INTEGER NOT NULL
);
-- Proof of signed consents (152-FZ art. 9 part 3). No foreign key: the
-- record outlives the account (revoked_at is set) and is purged 3 years later.
CREATE TABLE IF NOT EXISTS consents (
  id TEXT PRIMARY KEY, account_id TEXT NOT NULL, email TEXT NOT NULL,
  document TEXT NOT NULL, version TEXT NOT NULL, sha256 TEXT NOT NULL,
  method TEXT NOT NULL, ip TEXT NOT NULL, signed_at INTEGER NOT NULL, revoked_at INTEGER
);
CREATE INDEX IF NOT EXISTS consents_account ON consents(account_id, document);
-- Web Push (server/push.py): a browser's subscription and the pushes the
-- app planned for it. Not linked to accounts; no names of medicines (the
-- server sends general texts, see push.py).
CREATE TABLE IF NOT EXISTS push_devices (
  id TEXT PRIMARY KEY, secret_hash TEXT NOT NULL,
  endpoint TEXT NOT NULL UNIQUE, p256dh TEXT NOT NULL, auth TEXT NOT NULL,
  created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS push_items (
  device_id TEXT NOT NULL REFERENCES push_devices(id) ON DELETE CASCADE,
  id INTEGER NOT NULL, at INTEGER NOT NULL, kind TEXT NOT NULL, tag TEXT NOT NULL,
  time TEXT NOT NULL, count INTEGER NOT NULL, intakes TEXT NOT NULL,
  sent_at INTEGER, attempts INTEGER NOT NULL DEFAULT 0, status INTEGER,
  PRIMARY KEY(device_id, id, at)
);
CREATE INDEX IF NOT EXISTS push_items_due ON push_items(sent_at, at);
'''
SCHEMA_VERSION = 6
CONSENT_RETENTION = 3 * 365 * 86400


def migrate(db):
    """Brings a development database created by an earlier version up to date."""
    version = db.execute('PRAGMA user_version').fetchone()[0]
    tables = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    if version < 2 and 'sessions' in tables:
        columns = {row[1] for row in db.execute('PRAGMA table_info(sessions)')}
        if 'authenticated_at' not in columns:
            db.execute('ALTER TABLE sessions ADD COLUMN authenticated_at INTEGER NOT NULL DEFAULT 0')
            db.execute('UPDATE sessions SET authenticated_at=created_at')
    if version < 4:
        # One-time codes live ten minutes; the table is recreated with the
        # 'reauth' (2) and 'consent' (4) purposes.
        db.execute('DROP TABLE IF EXISTS email_challenges')
    db.executescript(SCHEMA)
    # Shared kits and photos (6): server/kits.py.
    from server import kits
    db.executescript(kits.SCHEMA)
    db.execute(f'PRAGMA user_version = {SCHEMA_VERSION}')


class YandexClient:
    def __init__(self, config: Config):
        self.config = config

    def exchange(self, code: str, verifier: str) -> str:
        payload = urlencode({
            'grant_type': 'authorization_code', 'code': code, 'code_verifier': verifier,
            'client_id': self.config.yandex_client_id,
            'client_secret': self.config.yandex_client_secret,
            'redirect_uri': self.config.yandex_redirect_uri,
        }).encode()
        # Endpoints are fixed. Secrets stay in a POST body/header, never in logs or URLs.
        with urlopen(Request('https://oauth.yandex.ru/token', data=payload,
                             headers={'Content-Type': 'application/x-www-form-urlencoded'}), timeout=10) as response:
            token = json.load(response)['access_token']
        with urlopen(Request('https://login.yandex.ru/info?format=json',
                             headers={'Authorization': f'OAuth {token}'}), timeout=10) as response:
            user = json.load(response)
        if user.get('client_id') != self.config.yandex_client_id or not isinstance(user.get('id'), str):
            raise ApiError(401, 'invalid_provider_response')
        # Do not use email, display name or a client-provided ID as identity proof.
        return user['id']


def console_delivery(email, code, purpose='signin'):
    """Admin sign-in without mail: the operator reads the code in the console."""
    print(f'Код администратора {email} ({purpose}): {code} (действует 10 минут)', flush=True)


class AuthService:
    def __init__(self, config: Config, delivery=None, yandex=None, now=None, admin_delivery=None):
        self.config = config
        self.admin_delivery = admin_delivery or console_delivery
        # One connection for all request threads: app.py serializes calls
        # into the service with a lock.
        self.db = sqlite3.connect(config.database, isolation_level=None, check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        migrate(self.db)
        self.delivery = delivery
        self.yandex = yandex or YandexClient(config)
        self.now = now or (lambda: int(time.time()))
        from server.kits import KitService
        self.kits = KitService(self)

    def close(self):
        self.db.close()

    def digest(self, kind: str, value: str) -> str:
        return hmac.new(self.config.pepper.encode(), f'{kind}:{value}'.encode(), hashlib.sha256).hexdigest()

    @contextmanager
    def transaction(self):
        self.db.execute('BEGIN IMMEDIATE')
        try:
            yield
            self.db.execute('COMMIT')
        except BaseException:
            self.db.execute('ROLLBACK')
            raise

    def _session(self, token: str, *, fresh=False):
        session = self.db.execute('SELECT * FROM sessions WHERE token_hash=?',
                                  (self.digest('session', token),)).fetchone()
        if not session or session['expires_at'] <= self.now() or session['last_seen_at'] < self.now() - 7 * 86400:
            raise ApiError(401, 'session_expired')
        if fresh and session['authenticated_at'] < self.now() - 600:
            raise ApiError(401, 'reauthentication_required')
        return session

    def _challenge_session(self, session_id):
        if session_id is None:
            return None
        session = self.db.execute('SELECT * FROM sessions WHERE id=?', (session_id,)).fetchone()
        if not session or session['expires_at'] <= self.now() or session['authenticated_at'] < self.now() - 600:
            raise ApiError(401, 'reauthentication_required')
        return session

    def require_csrf(self, token, csrf):
        session = self._session(token)
        if not hmac.compare_digest(session['csrf_hash'], self.digest('csrf', csrf)):
            raise ApiError(403, 'csrf_failed')

    def _rate_limit(self, email: str, ip: str, purpose: str = 'signin'):
        now = self.now()
        keys = [(self.digest('email_rate', email), 5), (self.digest('ip_rate', ip), 20)]
        # The 60-second pause is per kind of letter: signing the consent right
        # after signing in must not wait for the sign-in letter's pause.
        pause = self.digest('email_pause', f'{purpose}:{email}')
        with self.transaction():
            self.db.execute('DELETE FROM rate_events WHERE occurred_at < ?', (now - 900,))
            for key, limit in keys:
                count = self.db.execute('SELECT count(*) FROM rate_events WHERE key_hash=?', (key,)).fetchone()[0]
                if count >= limit:
                    raise ApiError(429, 'try_later')
            last = self.db.execute('SELECT max(occurred_at) FROM rate_events WHERE key_hash=?', (pause,)).fetchone()[0]
            if last is not None and last > now - 60:
                raise ApiError(429, 'try_later')
            for key in (keys[0][0], keys[1][0], pause):
                self.db.execute('INSERT INTO rate_events VALUES (?, ?)', (key, now))

    def email_start(self, email: str, ip: str, *, purpose='signin', token='', document=None):
        reauth_session = None
        consent = None
        if purpose == 'consent':
            # Signs the health-data consent with a simple electronic signature:
            # the code is bound to this edition of the document.
            consent = self._consent_document(document)
        if purpose in ('reauth', 'consent'):
            # Confirms the person at an open session again (before deletion,
            # linking or signing). The address is the account's own, never the client's.
            reauth_session = self._session(token)
            row = self.db.execute("SELECT subject FROM identities WHERE account_id=? AND provider='email'",
                                  (reauth_session['account_id'],)).fetchone()
            if not row:
                raise ApiError(409, 'email_identity_missing')
            email = row['subject']
        if not isinstance(email, str):
            raise ApiError(400, 'invalid_email')
        email = email.strip().lower()
        if len(email) > 254 or not re.fullmatch(r'[a-z0-9.!#$%&\'*+/=?^_`{|}~-]+@[a-z0-9.-]+\.[a-z]{2,}', email):
            raise ApiError(400, 'invalid_email')
        domain = email.rsplit('@', 1)[1]
        admin = email in self.config.admin_emails
        any_domain = '*' in self.config.allowed_email_domains and not self.config.dev_delivery
        if not admin and not any_domain and domain not in self.config.allowed_email_domains:
            raise ApiError(400, 'email_domain_not_enabled')
        # Demo transport can NEVER be used to bypass proof of a real mailbox:
        # an admin code goes to the operator's console, never to the client.
        if not admin and self.config.dev_delivery and domain != 'example.test':
            raise ApiError(400, 'development_requires_test_address')
        if purpose not in ('signin', 'link', 'reauth', 'consent'):
            raise ApiError(400, 'invalid_purpose')
        session = self._session(token, fresh=True) if purpose == 'link' else reauth_session
        if not admin and not self.config.dev_delivery and self.delivery is None:
            raise ApiError(503, 'mail_transport_not_configured')
        self._rate_limit(email, ip, purpose)
        challenge, binding = secrets.token_urlsafe(32), secrets.token_urlsafe(32)
        code = f'{secrets.randbelow(1000000):06d}'
        now = self.now()
        with self.transaction():
            self.db.execute('UPDATE email_challenges SET consumed=1 WHERE email=? AND consumed=0', (email,))
            self.db.execute('INSERT INTO email_challenges(id,email,code_hash,binding_hash,purpose,session_id,created_at,expires_at,document) VALUES (?,?,?,?,?,?,?,?,?)',
                            (challenge, email, self.digest('otp', f'{challenge}:{code}'), self.digest('binding', binding),
                             purpose, session['id'] if session else None, now, now + 600,
                             json.dumps(consent) if consent else None))
        if admin:
            deliver = self.delivery or self.admin_delivery
        else:
            deliver = None if self.config.dev_delivery else self.delivery
        if deliver is not None:
            try:
                deliver(email, code, purpose)
            except Exception:
                self.db.execute('UPDATE email_challenges SET consumed=1 WHERE id=?', (challenge,))
                raise ApiError(503, 'mail_delivery_failed') from None
        result = {'challengeId': challenge, 'binding': binding, 'expiresIn': 600, 'retryAfter': 60}
        if self.config.dev_delivery and not admin:
            result['devCode'] = code
        return result

    def _identity(self, provider: str, subject: str, session=None):
        existing = self.db.execute('SELECT account_id FROM identities WHERE provider=? AND subject=?',
                                   (provider, subject)).fetchone()
        if session:
            account_id = session['account_id']
            if existing and existing['account_id'] != account_id:
                raise ApiError(409, 'identity_linked_elsewhere')
            other = self.db.execute('SELECT subject FROM identities WHERE account_id=? AND provider=?', (account_id, provider)).fetchone()
            if other and other['subject'] != subject:
                raise ApiError(409, 'provider_already_linked')
        elif existing:
            account_id = existing['account_id']
        else:
            account_id = str(uuid.uuid4())
            self.db.execute('INSERT INTO accounts VALUES (?,?,?)', (account_id, 'Мой аккаунт', self.now()))
        if not existing:
            self.db.execute('INSERT INTO identities VALUES (?,?,?,?)', (provider, subject, account_id, self.now()))
        return account_id

    def _issue(self, account_id, device):
        token, csrf, session_id = secrets.token_urlsafe(32), secrets.token_urlsafe(32), str(uuid.uuid4())
        now = self.now()
        self.db.execute('INSERT INTO sessions(id,account_id,token_hash,csrf_hash,created_at,expires_at,last_seen_at,device,authenticated_at) VALUES (?,?,?,?,?,?,?,?,?)',
                        (session_id, account_id, self.digest('session', token), self.digest('csrf', csrf), now, now + 30 * 86400, now, str(device)[:80], now))
        return {'accountId': account_id, 'sessionId': session_id, 'sessionToken': token, 'csrfToken': csrf}

    def email_verify(self, challenge: str, binding: str, code: str, *, device='Development device', ip=''):
        error = None
        result = None
        with self.transaction():
            row = self.db.execute('SELECT * FROM email_challenges WHERE id=?', (challenge,)).fetchone()
            if not row or row['consumed'] or row['expires_at'] <= self.now() or row['attempts'] >= 5:
                raise ApiError(401, 'invalid_or_expired_code')
            if not hmac.compare_digest(row['binding_hash'], self.digest('binding', binding)):
                raise ApiError(401, 'invalid_or_expired_code')
            if not hmac.compare_digest(row['code_hash'], self.digest('otp', f'{challenge}:{code}')):
                self.db.execute('UPDATE email_challenges SET attempts=attempts+1 WHERE id=?', (challenge,))
                error = ApiError(401, 'invalid_or_expired_code')
            elif row['purpose'] in ('reauth', 'consent'):
                session = self.db.execute('SELECT * FROM sessions WHERE id=?', (row['session_id'],)).fetchone()
                owner = self.db.execute("SELECT account_id FROM identities WHERE provider='email' AND subject=?",
                                        (row['email'],)).fetchone()
                if not session or session['expires_at'] <= self.now() or not owner or owner['account_id'] != session['account_id']:
                    error = ApiError(401, 'session_expired')
                elif row['purpose'] == 'consent':
                    signed = json.loads(row['document'])
                    if signed != self._current_consent():
                        # The document changed while the letter was on its way.
                        error = ApiError(409, 'consent_document_changed')
                    else:
                        self._record_consent(session['account_id'], row['email'], signed, ip)
                        result = {'accountId': session['account_id'], 'consent': self._consent_state(session['account_id'])}
                    self.db.execute('UPDATE email_challenges SET consumed=1 WHERE id=?', (challenge,))
                else:
                    self.db.execute('UPDATE sessions SET authenticated_at=? WHERE id=?', (self.now(), session['id']))
                    self.db.execute('UPDATE email_challenges SET consumed=1 WHERE id=?', (challenge,))
                    result = {'accountId': session['account_id'], 'reauthenticated': True}
            else:
                session = self._challenge_session(row['session_id'])
                try:
                    account = self._identity('email', row['email'], session)
                    result = {'accountId': account, 'linked': True} if session else self._issue(account, device)
                except ApiError as identity_error:
                    error = identity_error
                self.db.execute('UPDATE email_challenges SET consumed=1 WHERE id=?', (challenge,))
        if error:
            raise error
        return result

    def oauth_start(self, *, token=''):
        if not self.config.yandex_client_id or not self.config.yandex_client_secret:
            raise ApiError(503, 'yandex_not_configured')
        session = self._session(token, fresh=True) if token else None
        state, binding, verifier = (secrets.token_urlsafe(32) for _ in range(3))
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip('=')
        now = self.now()
        self.db.execute('INSERT INTO oauth_challenges VALUES (?,?,?,?,?,?,0)',
                        (self.digest('oauth', state), self.digest('binding', binding), verifier, session['id'] if session else None, now, now + 600))
        return {'authorizationUrl': 'https://oauth.yandex.ru/authorize?' + urlencode({
            'response_type': 'code', 'client_id': self.config.yandex_client_id,
            'redirect_uri': self.config.yandex_redirect_uri, 'scope': 'login:info',
            'state': state, 'code_challenge': challenge, 'code_challenge_method': 'S256',
            'force_confirm': 'yes',
        }), 'binding': binding}

    def oauth_complete(self, state: str, binding: str, code: str):
        state_hash = self.digest('oauth', state)
        with self.transaction():
            row = self.db.execute('SELECT * FROM oauth_challenges WHERE state_hash=?', (state_hash,)).fetchone()
            if not row or row['consumed'] or row['expires_at'] <= self.now() or not hmac.compare_digest(row['binding_hash'], self.digest('binding', binding)):
                raise ApiError(401, 'invalid_oauth_state')
            self.db.execute('UPDATE oauth_challenges SET consumed=1, verifier="" WHERE state_hash=?', (state_hash,))
        try:
            subject = self.yandex.exchange(code, row['verifier'])
        except Exception:
            raise ApiError(401, 'provider_authentication_failed') from None
        if not isinstance(subject, str) or not subject.strip():
            raise ApiError(401, 'provider_authentication_failed')
        with self.transaction():
            session = self._challenge_session(row['session_id'])
            account = self._identity('yandex', subject, session)
            return {'accountId': account, 'linked': True} if session else self._issue(account, 'Yandex browser login')

    def leaflet_enabled(self, account_id):
        return bool(account_id and account_id == os.getenv('APP_LEAFLET_ACCOUNT_ID')
                    and os.getenv('GIGACHAT_AUTH_KEY'))

    def leaflet_account(self, token):
        account = self._session(token)['account_id']
        if not self.leaflet_enabled(account):
            raise ApiError(403, 'leaflet_disabled')
        return account

    def me(self, token):
        from server.leaflets import GTINS
        session = self._session(token)
        self.db.execute('UPDATE sessions SET last_seen_at=? WHERE id=?', (self.now(), session['id']))
        account = self.db.execute('SELECT * FROM accounts WHERE id=?', (session['account_id'],)).fetchone()
        identities = self.db.execute('SELECT provider,subject FROM identities WHERE account_id=?', (session['account_id'],)).fetchall()
        account_id = session['account_id']
        current = self._current_consent()
        return {'id': account['id'], 'name': account['name'], 'createdAt': account['created_at'],
                'identities': [dict(item) for item in identities],
                'cloudEnabled': self._cloud_allowed(account_id),
                'leafletSearch': self.leaflet_enabled(account_id),
                'leafletGtins': list(GTINS) if self.leaflet_enabled(account_id) else [],
                # The server offers the cloud: the client shows the consent
                # to sign (edition [healthConsentVersion]).
                'cloudOffered': self._is_admin(account_id) or (self.config.cloud_for_all and current is not None),
                'healthConsentVersion': current['version'] if current else None,
                'healthConsent': self._consent_state(account_id),
                'mode': self.config.mode}

    def _is_admin(self, account_id):
        rows = self.db.execute("SELECT subject FROM identities WHERE account_id=? AND provider='email'",
                               (account_id,)).fetchall()
        return any(row['subject'] in self.config.admin_emails for row in rows)

    # ---- Consent to process health data (152-FZ art. 9, 10) ----

    def _current_consent(self):
        if not self.config.health_consent:
            return None
        version, sha256 = self.config.health_consent
        return {'document': 'health', 'version': version, 'sha256': sha256}

    def _consent_document(self, document):
        """The edition the person is about to sign; it must be the current one."""
        current = self._current_consent()
        if not self.config.cloud_for_all or current is None:
            raise ApiError(423, 'health_data_processing_not_enabled')
        if not isinstance(document, dict) or document.get('document') != 'health' or document.get('version') != current['version']:
            raise ApiError(409, 'consent_document_changed')
        return current

    def _record_consent(self, account_id, email, signed, ip):
        now = self.now()
        self.db.execute('UPDATE consents SET revoked_at=? WHERE account_id=? AND document=? AND revoked_at IS NULL',
                        (now, account_id, signed['document']))
        self.db.execute('INSERT INTO consents VALUES (?,?,?,?,?,?,?,?,?,NULL)',
                        (str(uuid.uuid4()), account_id, email, signed['document'], signed['version'],
                         signed['sha256'], 'email_otp', str(ip)[:64], now))

    def _active_consent(self, account_id):
        return self.db.execute('SELECT * FROM consents WHERE account_id=? AND document=? AND revoked_at IS NULL '
                               'ORDER BY signed_at DESC LIMIT 1', (account_id, 'health')).fetchone()

    def _consent_state(self, account_id):
        """The signed edition (it may be older than the current one) or None."""
        row = self._active_consent(account_id)
        if not row:
            return None
        current = self._current_consent()
        return {'version': row['version'], 'signedAt': row['signed_at'],
                'current': current is not None and row['version'] == current['version']}

    def _cloud_allowed(self, account_id):
        if self._is_admin(account_id):
            return True
        state = self._consent_state(account_id)
        return self.config.cloud_for_all and state is not None and state['current']

    def revoke_consent(self, token):
        """Stops the processing: the consent is revoked and the account's
        copy of the kits is deleted at once (backups age out in 14 days)."""
        session = self._session(token)
        with self.transaction():
            self.db.execute("UPDATE consents SET revoked_at=? WHERE account_id=? AND document='health' AND revoked_at IS NULL",
                            (self.now(), session['account_id']))
            if not self._is_admin(session['account_id']):
                self.db.execute('DELETE FROM cloud_documents WHERE account_id=?', (session['account_id'],))
                self.kits.forget(session['account_id'])
        return self.me(token)

    def _cloud_account(self, token):
        session = self._session(token)
        # Medicines and intake history may reveal health: kept on the server
        # only with the signed consent, or for the operator's own account.
        if not self._cloud_allowed(session['account_id']):
            raise ApiError(423, 'health_data_processing_not_enabled')
        return session['account_id']

    def cloud_get(self, token):
        """The account's kits as last saved: one JSON document with a revision."""
        account_id = self._cloud_account(token)
        row = self.db.execute('SELECT * FROM cloud_documents WHERE account_id=?', (account_id,)).fetchone()
        if not row:
            return {'revision': 0, 'data': None, 'updatedAt': None}
        return {'revision': row['revision'], 'data': json.loads(row['data']), 'updatedAt': row['updated_at']}

    def cloud_save(self, token, base_revision, data):
        """Replaces the document if nobody saved since [base_revision]; otherwise
        409 and the client merges the newer version first."""
        account_id = self._cloud_account(token)
        if type(base_revision) is not int or base_revision < 0 or not isinstance(data, dict):
            raise ApiError(400, 'invalid_request')
        now = self.now()
        with self.transaction():
            row = self.db.execute('SELECT revision FROM cloud_documents WHERE account_id=?', (account_id,)).fetchone()
            current = row['revision'] if row else 0
            if base_revision != current:
                raise ApiError(409, 'revision_conflict')
            payload = json.dumps(data, ensure_ascii=False, separators=(',', ':'))
            self.db.execute('INSERT INTO cloud_documents VALUES (?,?,?,?) ON CONFLICT(account_id) DO UPDATE '
                            'SET revision=excluded.revision, data=excluded.data, updated_at=excluded.updated_at',
                            (account_id, current + 1, payload, now))
        return {'revision': current + 1, 'updatedAt': now}

    def rename(self, token, name):
        session = self._session(token)
        if not isinstance(name, str) or not 0 < len(name.strip()) <= 40:
            raise ApiError(400, 'invalid_name')
        self.db.execute('UPDATE accounts SET name=? WHERE id=?', (name.strip(), session['account_id']))
        return self.me(token)

    def csrf(self, token):
        session = self._session(token)
        csrf = secrets.token_urlsafe(32)
        self.db.execute('UPDATE sessions SET csrf_hash=? WHERE id=?', (self.digest('csrf', csrf), session['id']))
        return {'csrfToken': csrf}

    def sessions(self, token):
        session = self._session(token)
        rows = self.db.execute('SELECT id,device,created_at,expires_at,last_seen_at FROM sessions WHERE account_id=? AND expires_at>? AND last_seen_at>=?',
                               (session['account_id'], self.now(), self.now() - 7 * 86400)).fetchall()
        return [{'id': row['id'], 'device': row['device'], 'createdAt': row['created_at'], 'current': row['id'] == session['id']} for row in rows]

    def revoke(self, token, session_id):
        session = self._session(token)
        self.db.execute('DELETE FROM sessions WHERE id=? AND account_id=?', (session_id, session['account_id']))

    def unlink(self, token, provider):
        session = self._session(token, fresh=True)
        with self.transaction():
            count = self.db.execute('SELECT count(*) FROM identities WHERE account_id=?', (session['account_id'],)).fetchone()[0]
            if count <= 1:
                raise ApiError(409, 'last_identity_required')
            self.db.execute('DELETE FROM identities WHERE account_id=? AND provider=?', (session['account_id'], provider))
            self.db.execute('DELETE FROM sessions WHERE account_id=? AND id<>?', (session['account_id'], session['id']))

    def delete_account(self, token):
        session = self._session(token, fresh=True)
        with self.transaction():
            email_subjects = self.db.execute('SELECT subject FROM identities WHERE account_id=? AND provider="email"', (session['account_id'],)).fetchall()
            for row in email_subjects:
                self.db.execute('DELETE FROM email_challenges WHERE email=?', (row['subject'],))
                self.db.execute('DELETE FROM rate_events WHERE key_hash=?', (self.digest('email_rate', row['subject']),))
                for kind in ('signin', 'link', 'reauth', 'consent'):
                    self.db.execute('DELETE FROM rate_events WHERE key_hash=?', (self.digest('email_pause', f"{kind}:{row['subject']}"),))
            self.db.execute('DELETE FROM email_challenges WHERE session_id IN (SELECT id FROM sessions WHERE account_id=?)', (session['account_id'],))
            self.db.execute('DELETE FROM oauth_challenges WHERE session_id IN (SELECT id FROM sessions WHERE account_id=?)', (session['account_id'],))
            # The proof of consent stays (revoked) for 3 years; see cleanup().
            self.db.execute('UPDATE consents SET revoked_at=? WHERE account_id=? AND revoked_at IS NULL',
                            (self.now(), session['account_id']))
            self.db.execute('DELETE FROM accounts WHERE id=?', (session['account_id'],))

    def cleanup(self):
        now = self.now()
        self.db.execute('DELETE FROM email_challenges WHERE expires_at<=? OR consumed=1', (now,))
        self.db.execute('DELETE FROM oauth_challenges WHERE expires_at<=? OR consumed=1', (now,))
        self.db.execute('DELETE FROM sessions WHERE expires_at<=? OR last_seen_at<?', (now, now - 7 * 86400))
        self.db.execute('DELETE FROM rate_events WHERE occurred_at<?', (now - 900,))
        self.db.execute('DELETE FROM consents WHERE revoked_at IS NOT NULL AND revoked_at<?', (now - CONSENT_RETENTION,))
        self.kits.cleanup()
