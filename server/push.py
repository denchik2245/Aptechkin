"""Web Push reminders for the web version (an iPhone gets pushes only from
a server). The app plans the pushes itself (`planNotifications` in
lib/features/reminders/domain/notification_plan.dart) and uploads the plan
after every change; this service keeps the browser's subscription and the
plan and sends each push when its time comes.

A device is a browser subscription, not an account: pushes work without
signing in, and a device is never linked to an account or an address. The
server keeps no names of medicines or people: a push says only the general
text of «Без названий и доз» («Время приёма лекарства · 13:00 · …»). The
health-data consent covers the cloud copy only, and a push goes abroad
(Apple, Google), so names stay on the device (decision 2026-12-06,
web/legal/privacy.html).
"""
from __future__ import annotations

import hmac
import json
import re
import secrets
import uuid

from server import webpush
from server.auth import ApiError, AuthService

KINDS = ('intake', 'stock', 'digest')
# (TTL — how long the push service keeps an undelivered push, urgency,
# grace — how late the server still sends a push it missed, e.g. after
# a restart), seconds.
DELIVERY = {
    'intake': (3600, 'high', 1800),
    'stock': (6 * 3600, 'normal', 2 * 3600),
    'digest': (12 * 3600, 'normal', 6 * 3600),
}
MAX_ITEMS = 150
MAX_ATTEMPTS = 3
DEVICE_IDLE = 60 * 86400


def general_text(kind: str, time: str, count: int) -> tuple[str, str]:
    """The same texts as `planNotifications` with «Без названий и доз»."""
    if kind == 'intake':
        title = 'Время приёма лекарств' if count > 1 else 'Время приёма лекарства'
        return title, f'{time} · Откройте Аптечкин, чтобы отметить приём'
    if kind == 'stock':
        return 'Пора пополнить запас', 'Подробности — в Аптечкине'
    return 'Проверьте аптечки', 'Есть что проверить — подробности в Аптечкине'


def _int(value, low, high):
    if type(value) is not int or not low <= value <= high:
        raise ApiError(400, 'invalid_plan')
    return value


class PushService:
    def __init__(self, auth: AuthService, vapid: webpush.Vapid | None, sender=None, log=None):
        self.auth = auth
        self.db = auth.db
        self.vapid = vapid
        self.sender = sender or webpush.send
        self.log = log or (lambda text: print(text, flush=True))

    @property
    def enabled(self):
        return self.vapid is not None

    def _require(self):
        if self.vapid is None:
            raise ApiError(503, 'push_not_configured')

    def public_key(self):
        self._require()
        return {'publicKey': self.vapid.public_key}

    # ---- Devices ----

    def _device(self, device_id, secret):
        if not isinstance(device_id, str) or not isinstance(secret, str):
            raise ApiError(404, 'unknown_device')
        row = self.db.execute('SELECT * FROM push_devices WHERE id=?', (device_id,)).fetchone()
        if not row or not hmac.compare_digest(row['secret_hash'], self.auth.digest('push', secret)):
            raise ApiError(404, 'unknown_device')
        return row

    def _rate_limit(self, ip):
        key = self.auth.digest('push_ip', ip)
        now = self.auth.now()
        count = self.db.execute('SELECT count(*) FROM rate_events WHERE key_hash=? AND occurred_at>=?',
                                (key, now - 900)).fetchone()[0]
        if count >= 30:
            raise ApiError(429, 'try_later')
        self.db.execute('INSERT INTO rate_events VALUES (?, ?)', (key, now))

    def register(self, subscription, device_id=None, secret=None, ip=''):
        """Stores the browser's subscription (`PushSubscription.toJSON()`).
        A known device keeps its id; otherwise a new one is made, and an
        older record of the same subscription is dropped (the browser lost
        its storage)."""
        self._require()
        if not isinstance(subscription, dict) or not isinstance(subscription.get('keys'), dict):
            raise ApiError(400, 'invalid_subscription')
        endpoint = subscription.get('endpoint')
        p256dh, auth = subscription['keys'].get('p256dh'), subscription['keys'].get('auth')
        if not webpush.valid_endpoint(endpoint):
            raise ApiError(400, 'invalid_subscription')
        try:
            valid_keys = len(webpush.b64decode(p256dh)) == 65 and len(webpush.b64decode(auth)) == 16
        except (TypeError, ValueError):
            valid_keys = False
        if not valid_keys:
            raise ApiError(400, 'invalid_subscription')
        now = self.auth.now()
        known = None
        if device_id is not None:
            try:
                known = self._device(device_id, secret)
            except ApiError:
                known = None
        with self.auth.transaction():
            if known:
                self.db.execute('DELETE FROM push_devices WHERE endpoint=? AND id<>?', (endpoint, known['id']))
                self.db.execute('UPDATE push_devices SET endpoint=?, p256dh=?, auth=?, updated_at=? WHERE id=?',
                                (endpoint, p256dh, auth, now, known['id']))
                return {'deviceId': known['id'], 'secret': secret}
            self._rate_limit(ip)
            self.db.execute('DELETE FROM push_devices WHERE endpoint=?', (endpoint,))
            device_id, secret = str(uuid.uuid4()), secrets.token_urlsafe(32)
            self.db.execute('INSERT INTO push_devices VALUES (?,?,?,?,?,?,?)',
                            (device_id, self.auth.digest('push', secret), endpoint, p256dh, auth, now, now))
        return {'deviceId': device_id, 'secret': secret}

    def unregister(self, device_id, secret):
        row = self._device(device_id, secret)
        self.db.execute('DELETE FROM push_devices WHERE id=?', (row['id'],))
        return {'unregistered': True}

    # ---- Plan ----

    def plan(self, device_id, secret, items):
        """Replaces the pushes not sent yet with [items]. A push already sent
        (same id and time) is not sent again. Texts in the items, if any,
        are ignored: the server makes the general ones itself."""
        self._require()
        device = self._device(device_id, secret)
        if not isinstance(items, list) or len(items) > MAX_ITEMS:
            raise ApiError(400, 'invalid_plan')
        now = self.auth.now()
        rows = []
        for item in items:
            if not isinstance(item, dict) or item.get('kind') not in KINDS:
                raise ApiError(400, 'invalid_plan')
            tag, time = item.get('tag'), item.get('time')
            if not isinstance(tag, str) or not re.fullmatch(r'[A-Za-z0-9_-]{1,32}', tag):
                raise ApiError(400, 'invalid_plan')
            if not isinstance(time, str) or not re.fullmatch(r'\d\d:\d\d', time):
                raise ApiError(400, 'invalid_plan')
            intakes = item.get('intakes', [])
            if not isinstance(intakes, list) or len(intakes) > 20 or not all(
                    isinstance(ref, str) and len(ref) <= 120 for ref in intakes):
                raise ApiError(400, 'invalid_plan')
            rows.append((device['id'], _int(item.get('id'), 0, 2 ** 31 - 1),
                         _int(item.get('at'), now - 86400, now + 16 * 86400), item['kind'], tag, time,
                         _int(item.get('count', 1), 0, 20), json.dumps(intakes, separators=(',', ':'))))
        with self.auth.transaction():
            self.db.execute('DELETE FROM push_items WHERE device_id=? AND sent_at IS NULL', (device['id'],))
            self.db.executemany('INSERT OR IGNORE INTO push_items(device_id,id,at,kind,tag,time,count,intakes) '
                                'VALUES (?,?,?,?,?,?,?,?)', rows)
            self.db.execute('UPDATE push_devices SET updated_at=? WHERE id=?', (now, device['id']))
        return {'planned': len(rows)}

    # ---- Sending ----

    def claim_due(self, limit=200):
        """Pushes whose time has come, marked as sent; the ones missed for
        longer than their grace are dropped."""
        now = self.auth.now()
        jobs = []
        rows = self.db.execute(
            'SELECT i.*, d.endpoint, d.p256dh, d.auth FROM push_items i '
            'JOIN push_devices d ON d.id = i.device_id WHERE i.sent_at IS NULL AND i.at<=? '
            'ORDER BY i.at LIMIT ?', (now, limit)).fetchall()
        with self.auth.transaction():
            for row in rows:
                ttl, urgency, grace = DELIVERY[row['kind']]
                if row['at'] < now - grace:
                    self.db.execute('UPDATE push_items SET sent_at=?, status=-1 WHERE device_id=? AND id=? AND at=?',
                                    (now, row['device_id'], row['id'], row['at']))
                    continue
                self.db.execute('UPDATE push_items SET sent_at=? WHERE device_id=? AND id=? AND at=?',
                                (now, row['device_id'], row['id'], row['at']))
                title, body = general_text(row['kind'], row['time'], row['count'])
                jobs.append({
                    'device': row['device_id'], 'id': row['id'], 'at': row['at'], 'kind': row['kind'],
                    'endpoint': row['endpoint'], 'p256dh': row['p256dh'], 'auth': row['auth'],
                    'ttl': ttl, 'urgency': urgency, 'topic': row['tag'],
                    'message': {'title': title, 'body': body, 'tag': row['tag'], 'kind': row['kind'],
                                'intakes': json.loads(row['intakes'])},
                })
        return jobs

    def deliver(self, job):
        """Sends one claimed push; runs without the database lock."""
        try:
            return self.sender(self.vapid, job['endpoint'], job['p256dh'], job['auth'], job['message'],
                               ttl=job['ttl'], urgency=job['urgency'], topic=job['topic'])
        except Exception:
            return 0

    def record(self, job, status):
        """201 — delivered. 404/410 — the subscription is gone; 400/403 —
        the push service refuses it (e.g. a new VAPID key): the device is
        dropped, and the app registers again with its next plan. No answer,
        429 or 5xx — tried again, at most [MAX_ATTEMPTS] times."""
        host = job['endpoint'].split('/')[2]
        self.log(f'Push {job["kind"]} → {host}: {status or "no answer"}')
        key = (job['device'], job['id'], job['at'])
        if status in (400, 403, 404, 410):
            self.db.execute('DELETE FROM push_devices WHERE id=?', (job['device'],))
        elif status == 0 or status == 429 or status >= 500:
            self.db.execute('UPDATE push_items SET sent_at=CASE WHEN attempts+1<? THEN NULL ELSE sent_at END, '
                            'attempts=attempts+1, status=? WHERE device_id=? AND id=? AND at=?',
                            (MAX_ATTEMPTS, status, *key))
        else:
            self.db.execute('UPDATE push_items SET status=? WHERE device_id=? AND id=? AND at=?', (status, *key))

    def tick(self, lock):
        """One round of the sender thread: claims under [lock], posts
        without it (a push service may take seconds), records under it."""
        if self.vapid is None:
            return 0
        with lock:
            jobs = self.claim_due()
        for job in jobs:
            status = self.deliver(job)
            with lock:
                self.record(job, status)
        return len(jobs)

    def cleanup(self):
        now = self.auth.now()
        self.db.execute('DELETE FROM push_items WHERE sent_at IS NOT NULL AND sent_at<?', (now - 2 * 86400,))
        self.db.execute('DELETE FROM push_devices WHERE updated_at<?', (now - DEVICE_IDLE,))
