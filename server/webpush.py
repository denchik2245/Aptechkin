"""Web Push to a browser's push service: payload encryption (RFC 8291,
`aes128gcm` of RFC 8188) and the VAPID signature (RFC 8292, ES256).

Needs the `cryptography` package (decision of the user 2026-12-06): on the
server `apt install python3-cryptography`, locally `pip install
cryptography`. Without it the rest of the API runs and push is off
(`available()` is False).
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import time
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlparse
from urllib.request import Request, urlopen

try:
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    from cryptography.hazmat.primitives import hashes
except ImportError:  # pragma: no cover - depends on the machine
    ec = None

# A record holds the whole message: payloads are a few hundred bytes, and
# Apple accepts at most 4 KB.
RECORD_SIZE = 4096
MAX_PAYLOAD = 3800


# Push services of the browsers: Safari (iPhone, Mac), Chrome and other
# Chromium browsers, Firefox, Edge. Other endpoints are refused, so the
# server never posts to an address a client made up.
PUSH_HOSTS = ('.push.apple.com', 'fcm.googleapis.com', '.push.services.mozilla.com', '.notify.windows.com')


def available() -> bool:
    return ec is not None


def valid_endpoint(endpoint) -> bool:
    if not isinstance(endpoint, str) or len(endpoint) > 1024:
        return False
    url = urlparse(endpoint)
    host = (url.hostname or '').lower()
    return url.scheme == 'https' and url.port in (None, 443) and not url.username and any(
        host == suffix.lstrip('.') or host.endswith(suffix) if suffix.startswith('.') else host == suffix
        for suffix in PUSH_HOSTS)


def b64encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode().rstrip('=')


def b64decode(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + '=' * (-len(text) % 4))


def _hmac(key: bytes, data: bytes) -> bytes:
    return hmac.new(key, data, hashlib.sha256).digest()


def _public_bytes(key) -> bytes:
    return key.public_key().public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)


def encrypt(plaintext: bytes, p256dh: str, auth: str, *, sender_key=None, salt: bytes | None = None) -> bytes:
    """The request body for one push: header (salt, record size, the
    sender's one-time public key) and one encrypted record. [sender_key]
    and [salt] are fixed only in tests (RFC 8291, appendix A)."""
    receiver = b64decode(p256dh)
    secret = b64decode(auth)
    if len(receiver) != 65 or receiver[0] != 4 or len(secret) != 16:
        raise ValueError('invalid subscription keys')
    if len(plaintext) > MAX_PAYLOAD:
        raise ValueError('payload too large')
    sender_key = sender_key or ec.generate_private_key(ec.SECP256R1())
    salt = salt or os.urandom(16)
    sender = _public_bytes(sender_key)
    shared = sender_key.exchange(ec.ECDH(), ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), receiver))
    # RFC 8291 §3.4: HKDF with the auth secret, then RFC 8188 §2.2.
    key_prk = _hmac(secret, shared)
    ikm = _hmac(key_prk, b'WebPush: info\x00' + receiver + sender + b'\x01')
    prk = _hmac(salt, ikm)
    cek = _hmac(prk, b'Content-Encoding: aes128gcm\x00\x01')[:16]
    nonce = _hmac(prk, b'Content-Encoding: nonce\x00\x01')[:12]
    record = AESGCM(cek).encrypt(nonce, plaintext + b'\x02', None)
    return salt + RECORD_SIZE.to_bytes(4, 'big') + bytes([len(sender)]) + sender + record


class Vapid:
    """The server's identity for push services: one P-256 key, kept in a
    PEM file next to the database. A new key breaks every subscription
    (the browser bound it to the old public key), so it is made once."""

    def __init__(self, key, subject: str, now=None):
        if not subject.startswith(('mailto:', 'https://')):
            raise ValueError('VAPID subject must be mailto: or https://')
        self.key = key
        self.subject = subject
        self.now = now or (lambda: int(time.time()))
        self.public_key = b64encode(_public_bytes(key))
        self._tokens: dict[str, tuple[str, int]] = {}

    @classmethod
    def from_file(cls, path, subject: str):
        path = Path(path)
        if path.is_file():
            key = serialization.load_pem_private_key(path.read_bytes(), password=None)
        else:
            key = ec.generate_private_key(ec.SECP256R1())
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                               serialization.NoEncryption()))
            path.chmod(0o600)
        return cls(key, subject)

    def token(self, audience: str) -> str:
        """ES256 JWT for one push service. Apple asks not to renew it more
        than once an hour; it lives 12 hours (at most 24 are allowed)."""
        now = self.now()
        cached = self._tokens.get(audience)
        if cached and cached[1] > now - 3600:
            return cached[0]
        header = b64encode(json.dumps({'typ': 'JWT', 'alg': 'ES256'}, separators=(',', ':')).encode())
        claims = b64encode(json.dumps({'aud': audience, 'exp': now + 12 * 3600, 'sub': self.subject},
                                      separators=(',', ':')).encode())
        signing_input = f'{header}.{claims}'.encode()
        r, s = decode_dss_signature(self.key.sign(signing_input, ec.ECDSA(hashes.SHA256())))
        token = f'{header}.{claims}.{b64encode(r.to_bytes(32, "big") + s.to_bytes(32, "big"))}'
        self._tokens[audience] = (token, now)
        return token

    def authorization(self, endpoint: str) -> str:
        url = urlparse(endpoint)
        return f'vapid t={self.token(f"{url.scheme}://{url.netloc}")}, k={self.public_key}'


def send(vapid: Vapid, endpoint: str, p256dh: str, auth: str, message: dict, *,
         ttl: int, urgency: str = 'normal', topic: str | None = None, timeout: int = 10) -> int:
    """Posts one push; returns the HTTP status, 0 — no answer."""
    if not valid_endpoint(endpoint):
        return 400
    body = encrypt(json.dumps(message, ensure_ascii=False, separators=(',', ':')).encode(), p256dh, auth)
    headers = {
        'Content-Type': 'application/octet-stream',
        'Content-Encoding': 'aes128gcm',
        'TTL': str(ttl),
        'Urgency': urgency,
        'Authorization': vapid.authorization(endpoint),
    }
    if topic:
        headers['Topic'] = topic
    try:
        with urlopen(Request(endpoint, data=body, headers=headers, method='POST'), timeout=timeout) as response:
            return response.status
    except HTTPError as error:
        return error.code
    except (URLError, OSError, TimeoutError):
        return 0
