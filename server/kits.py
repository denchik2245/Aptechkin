"""Shared kits («Общий доступ») and photos of packages.

A kit the owner shares leaves the owner's own document (`cloud_documents`)
and lives here as a document of its own: the kit and its packages
(`{"format":1, "pharmacy":{...}, "medicines":[...]}`). Courses, reminders
and intake history stay in each person's own document: members see only
the kit («Что видят участники»).

Roles: the owner (`shared_kits.owner_id`), `edit` — may change packages and
places, `view` — only reads. An invitation is a one-time link that lives
7 days; accepting it needs an account that may keep health data in the
cloud (the signed consent, see AuthService._cloud_allowed).

Every save is compared with the previous copy and the differences are kept
as «Недавние изменения» (`kit_changes`, kind + package, no free text from
the client).

Photos are the packages' own pictures, at most 1.5 MB each. A photo is
readable by its author and by the people of a shared kit whose package shows it.
"""
from __future__ import annotations

import base64
import json
import re
import secrets
import uuid

from server.auth import ApiError

SCHEMA = '''
CREATE TABLE IF NOT EXISTS shared_kits (
  id TEXT PRIMARY KEY, owner_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  revision INTEGER NOT NULL, data TEXT NOT NULL, created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL, updated_by TEXT
);
CREATE INDEX IF NOT EXISTS shared_kits_owner ON shared_kits(owner_id);
CREATE TABLE IF NOT EXISTS kit_members (
  kit_id TEXT NOT NULL REFERENCES shared_kits(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK(role IN ('edit','view')), joined_at INTEGER NOT NULL,
  PRIMARY KEY(kit_id, account_id)
);
CREATE INDEX IF NOT EXISTS kit_members_account ON kit_members(account_id);
CREATE TABLE IF NOT EXISTS kit_invites (
  id TEXT PRIMARY KEY, kit_id TEXT NOT NULL REFERENCES shared_kits(id) ON DELETE CASCADE,
  token_hash TEXT NOT NULL UNIQUE, role TEXT NOT NULL CHECK(role IN ('edit','view')),
  created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','accepted','declined','revoked')),
  answered_at INTEGER
);
-- «Недавние изменения». account_id has no foreign key: the line stays
-- after the person leaves (shown as «Бывший участник»).
CREATE TABLE IF NOT EXISTS kit_changes (
  kit_id TEXT NOT NULL REFERENCES shared_kits(id) ON DELETE CASCADE,
  at INTEGER NOT NULL, account_id TEXT NOT NULL, kind TEXT NOT NULL,
  medicine_id TEXT NOT NULL, medicine TEXT NOT NULL, detail TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS kit_changes_kit ON kit_changes(kit_id, at);
CREATE TABLE IF NOT EXISTS photos (
  id TEXT PRIMARY KEY, account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  content_type TEXT NOT NULL, data BLOB NOT NULL, created_at INTEGER NOT NULL
);
'''

INVITE_TTL = 7 * 86400
CHANGES_KEPT = 30 * 86400
CHANGES_SHOWN = 20
JOIN_WINDOW = 600
PHOTO_LIMIT = 1536 * 1024
PHOTO_GRACE = 86400
PHOTO_TYPES = ('image/jpeg', 'image/png', 'image/webp')
ROLES = ('edit', 'view')
# Ids are random UUIDs made by the app. The first kit of every phone is
# called `home` there: it gets a UUID before it is shared.
_UUID = re.compile(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$')


class KitService:
    def __init__(self, auth):
        self.auth = auth
        self.db = auth.db

    # ---- helpers ----

    def _account(self, token):
        """The caller's account; health data needs the signed consent."""
        return self.auth._cloud_account(token)

    def _kit(self, kit_id):
        if not isinstance(kit_id, str) or not _UUID.match(kit_id):
            raise ApiError(400, 'invalid_kit')
        row = self.db.execute('SELECT * FROM shared_kits WHERE id=?', (kit_id,)).fetchone()
        if not row:
            raise ApiError(404, 'kit_not_found')
        return row

    def _role(self, kit, account_id):
        if kit['owner_id'] == account_id:
            return 'owner'
        row = self.db.execute('SELECT role FROM kit_members WHERE kit_id=? AND account_id=?',
                              (kit['id'], account_id)).fetchone()
        return row['role'] if row else None

    def _member_kit(self, token, kit_id, *roles):
        account_id = self._account(token)
        kit = self._kit(kit_id)
        role = self._role(kit, account_id)
        if role is None:
            raise ApiError(404, 'kit_not_found')
        if roles and role not in roles:
            raise ApiError(403, 'not_allowed')
        return account_id, kit, role

    def _name(self, account_id):
        row = self.db.execute('SELECT name FROM accounts WHERE id=?', (account_id,)).fetchone()
        return row['name'] if row else None

    def _person(self, account_id):
        return {'id': account_id, 'name': self._name(account_id)} if account_id else None

    @staticmethod
    def _document(kit_id, data):
        """The kit's document as the client sent it, checked: its kit is
        [kit_id] and every package lies in it."""
        if not isinstance(data, dict):
            raise ApiError(400, 'invalid_kit')
        pharmacy = data.get('pharmacy')
        medicines = data.get('medicines')
        if not isinstance(pharmacy, dict) or pharmacy.get('id') != kit_id or not isinstance(medicines, list):
            raise ApiError(400, 'invalid_kit')
        if not isinstance(pharmacy.get('name'), str) or not pharmacy['name'].strip():
            raise ApiError(400, 'invalid_kit')
        ids = set()
        for item in medicines:
            if (not isinstance(item, dict) or item.get('pharmacyId') != kit_id
                    or not isinstance(item.get('id'), str) or item['id'] in ids):
                raise ApiError(400, 'invalid_kit')
            ids.add(item['id'])
        return data

    def _view(self, kit, account_id):
        """The kit as one person sees it."""
        role = self._role(kit, account_id)
        members = self.db.execute('SELECT account_id, role, joined_at FROM kit_members WHERE kit_id=? ORDER BY joined_at',
                                  (kit['id'],)).fetchall()
        changes = self.db.execute('SELECT * FROM kit_changes WHERE kit_id=? ORDER BY at DESC, rowid DESC LIMIT ?',
                                  (kit['id'], CHANGES_SHOWN)).fetchall()
        stats = {row['account_id']: (row['added'], row['last'])
                 for row in self.db.execute("SELECT account_id, sum(kind='added') AS added, max(at) AS last "
                                            'FROM kit_changes WHERE kit_id=? GROUP BY account_id', (kit['id'],))}
        names = {}

        def name(person):
            if person not in names:
                names[person] = self._name(person)
            return names[person]

        def person(person_id, role, joined):
            added, last = stats.get(person_id, (0, None))
            return {'id': person_id, 'name': name(person_id), 'role': role, 'joinedAt': joined,
                    'added': added or 0, 'lastChangeAt': last}

        result = {
            'id': kit['id'], 'role': role, 'revision': kit['revision'],
            'data': json.loads(kit['data']), 'updatedAt': kit['updated_at'],
            'updatedBy': {'id': kit['updated_by'], 'name': name(kit['updated_by'])} if kit['updated_by'] else None,
            'owner': person(kit['owner_id'], 'owner', kit['created_at']),
            'members': [person(row['account_id'], row['role'], row['joined_at']) for row in members],
            'changes': [{'at': row['at'], 'by': {'id': row['account_id'], 'name': name(row['account_id'])},
                         'kind': row['kind'], 'medicineId': row['medicine_id'], 'medicine': row['medicine'],
                         'detail': row['detail']} for row in changes],
        }
        if role == 'owner':
            now = self.auth.now()
            invites = self.db.execute("SELECT id, role, created_at, expires_at FROM kit_invites WHERE kit_id=? "
                                      "AND status='pending' AND expires_at>? ORDER BY created_at", (kit['id'], now)).fetchall()
            result['invites'] = [{'id': row['id'], 'role': row['role'], 'createdAt': row['created_at'],
                                  'expiresAt': row['expires_at']} for row in invites]
        return result

    def _record_changes(self, kit_id, account_id, old, new):
        now = self.auth.now()
        for kind, medicine_id, medicine, detail in changes_between(old, new)[:50]:
            if kind == 'stock' and self._joined(kit_id, account_id, medicine_id, detail, now):
                continue
            self.db.execute('INSERT INTO kit_changes VALUES (?,?,?,?,?,?,?)',
                            (kit_id, now, account_id, kind, medicine_id, medicine[:200], detail[:200]))
        self.db.execute('DELETE FROM kit_changes WHERE kit_id=? AND at<?', (kit_id, now - CHANGES_KEPT))

    def _joined(self, kit_id, account_id, medicine_id, detail, now):
        """Several taps on «−» are one line: the person's last change of the
        kit, if it was the same package's remainder a moment ago, grows."""
        last = self.db.execute('SELECT rowid, * FROM kit_changes WHERE kit_id=? ORDER BY at DESC, rowid DESC LIMIT 1',
                               (kit_id,)).fetchone()
        if (last is None or last['at'] < now - JOIN_WINDOW
                or (last['kind'], last['account_id'], last['medicine_id']) != ('stock', account_id, medicine_id)):
            return False
        before, after = json.loads(last['detail']), json.loads(detail)
        if 'from' in before and 'from' in after:
            after['from'] = before['from']
        self.db.execute('UPDATE kit_changes SET at=?, detail=? WHERE rowid=?', (now, _dump(after), last['rowid']))
        return True

    # ---- kits ----

    def list(self, token):
        account_id = self._account(token)
        rows = self.db.execute('SELECT * FROM shared_kits WHERE owner_id=? OR id IN '
                               '(SELECT kit_id FROM kit_members WHERE account_id=?) ORDER BY created_at',
                               (account_id, account_id)).fetchall()
        return {'accountId': account_id, 'kits': [self._view(row, account_id) for row in rows]}

    def share(self, token, kit_id, data):
        """Makes the caller's kit shared: from now on it is kept here. Repeated
        calls by the owner return the kit as it is."""
        account_id = self._account(token)
        if not isinstance(kit_id, str) or not _UUID.match(kit_id):
            raise ApiError(400, 'invalid_kit')
        with self.auth.transaction():
            row = self.db.execute('SELECT * FROM shared_kits WHERE id=?', (kit_id,)).fetchone()
            if row is not None:
                if row['owner_id'] != account_id:
                    raise ApiError(409, 'kit_exists')
            else:
                document = self._document(kit_id, data)
                now = self.auth.now()
                self.db.execute('INSERT INTO shared_kits VALUES (?,?,?,?,?,?,?)',
                                (kit_id, account_id, 1, _dump(document), now, now, account_id))
        return self._view(self._kit(kit_id), account_id)

    def save(self, token, kit_id, base_revision, data):
        if type(base_revision) is not int or base_revision < 0:
            raise ApiError(400, 'invalid_request')
        with self.auth.transaction():
            account_id, kit, _ = self._member_kit(token, kit_id, 'owner', 'edit')
            if base_revision != kit['revision']:
                raise ApiError(409, 'revision_conflict')
            document = self._document(kit_id, data)
            self._record_changes(kit_id, account_id, json.loads(kit['data']), document)
            self.db.execute('UPDATE shared_kits SET revision=?, data=?, updated_at=?, updated_by=? WHERE id=?',
                            (kit['revision'] + 1, _dump(document), self.auth.now(), account_id, kit_id))
        return {'revision': kit['revision'] + 1, 'updatedAt': self.auth.now()}

    def delete(self, token, kit_id):
        """The owner deletes the kit: it disappears for everyone."""
        _, kit, _ = self._member_kit(token, kit_id, 'owner')
        self.db.execute('DELETE FROM shared_kits WHERE id=?', (kit['id'],))
        return {'deleted': True}

    def leave(self, token, kit_id):
        account_id, kit, _ = self._member_kit(token, kit_id, 'edit', 'view')
        self.db.execute('DELETE FROM kit_members WHERE kit_id=? AND account_id=?', (kit['id'], account_id))
        return {'left': True}

    def set_role(self, token, kit_id, member_id, role):
        if role not in ROLES:
            raise ApiError(400, 'invalid_role')
        account_id, kit, _ = self._member_kit(token, kit_id, 'owner')
        updated = self.db.execute('UPDATE kit_members SET role=? WHERE kit_id=? AND account_id=?',
                                  (role, kit['id'], member_id)).rowcount
        if not updated:
            raise ApiError(404, 'member_not_found')
        return self._view(kit, account_id)

    def remove_member(self, token, kit_id, member_id):
        """«Закрыть доступ»: the member no longer sees the kit; what they added stays."""
        account_id, kit, _ = self._member_kit(token, kit_id, 'owner')
        self.db.execute('DELETE FROM kit_members WHERE kit_id=? AND account_id=?', (kit['id'], member_id))
        return self._view(kit, account_id)

    # ---- invitations ----

    def invite(self, token, kit_id, role):
        if role not in ROLES:
            raise ApiError(400, 'invalid_role')
        _, kit, _ = self._member_kit(token, kit_id, 'owner')
        now = self.auth.now()
        pending = self.db.execute("SELECT count(*) FROM kit_invites WHERE kit_id=? AND status='pending' AND expires_at>?",
                                  (kit['id'], now)).fetchone()[0]
        if pending >= 20:
            raise ApiError(429, 'too_many_invites')
        secret = secrets.token_urlsafe(24)
        invite_id = str(uuid.uuid4())
        self.db.execute('INSERT INTO kit_invites (id, kit_id, token_hash, role, created_at, expires_at) VALUES (?,?,?,?,?,?)',
                        (invite_id, kit['id'], self.auth.digest('invite', secret), role, now, now + INVITE_TTL))
        return {'id': invite_id, 'token': secret, 'role': role, 'expiresAt': now + INVITE_TTL}

    def revoke_invite(self, token, kit_id, invite_id):
        account_id, kit, _ = self._member_kit(token, kit_id, 'owner')
        self.db.execute("UPDATE kit_invites SET status='revoked', answered_at=? WHERE id=? AND kit_id=? AND status='pending'",
                        (self.auth.now(), invite_id, kit['id']))
        return self._view(kit, account_id)

    def _invite(self, secret):
        if not isinstance(secret, str) or not 16 <= len(secret) <= 64:
            raise ApiError(404, 'invite_not_found')
        row = self.db.execute('SELECT * FROM kit_invites WHERE token_hash=?',
                              (self.auth.digest('invite', secret),)).fetchone()
        if not row:
            raise ApiError(404, 'invite_not_found')
        return row

    def _invite_status(self, invite):
        if invite['status'] == 'pending' and invite['expires_at'] <= self.auth.now():
            return 'expired'
        return invite['status']

    def preview(self, secret, token=''):
        """What the link opens: who invites, where and with which rights. No
        session needed («Приглашение получено — без аккаунта»); nothing about
        the medicines is shown. An answered or old link names nobody."""
        invite = self._invite(secret)
        kit = self._kit(invite['kit_id'])
        status = self._invite_status(invite)
        result = {'kitId': kit['id'], 'role': invite['role'], 'status': status, 'expiresAt': invite['expires_at']}
        if status == 'pending':
            pharmacy = json.loads(kit['data'])['pharmacy']
            result |= {'kitName': pharmacy['name'], 'icon': pharmacy.get('icon'), 'ownerName': self._name(kit['owner_id'])}
        if token:
            try:
                session = self.auth._session(token)
            except ApiError:
                session = None
            if session is not None:
                result['yourRole'] = self._role(kit, session['account_id'])
        return result

    def accept(self, token, secret):
        account_id = self._account(token)
        with self.auth.transaction():
            invite = self._invite(secret)
            kit = self._kit(invite['kit_id'])
            role = self._role(kit, account_id)
            if role == 'owner':
                raise ApiError(409, 'own_kit')
            if role is None:
                status = self._invite_status(invite)
                if status != 'pending':
                    raise ApiError(410, f'invite_{status}')
                self.db.execute('INSERT INTO kit_members VALUES (?,?,?,?)',
                                (kit['id'], account_id, invite['role'], self.auth.now()))
                self.db.execute("UPDATE kit_invites SET status='accepted', answered_at=? WHERE id=?",
                                (self.auth.now(), invite['id']))
        return self._view(self._kit(kit['id']), account_id)

    def decline(self, secret):
        invite = self._invite(secret)
        if self._invite_status(invite) == 'pending':
            self.db.execute("UPDATE kit_invites SET status='declined', answered_at=? WHERE id=?",
                            (self.auth.now(), invite['id']))
        return {'declined': True}

    # ---- photos ----

    def upload_photo(self, token, photo_id, content_type, data):
        account_id = self._account(token)
        if not isinstance(photo_id, str) or not _UUID.match(photo_id) or content_type not in PHOTO_TYPES:
            raise ApiError(400, 'invalid_photo')
        try:
            content = base64.b64decode(data, validate=True)
        except (TypeError, ValueError):
            raise ApiError(400, 'invalid_photo')
        if not 0 < len(content) <= PHOTO_LIMIT:
            raise ApiError(413, 'photo_too_large')
        row = self.db.execute('SELECT account_id FROM photos WHERE id=?', (photo_id,)).fetchone()
        if row is not None:
            if row['account_id'] != account_id:
                raise ApiError(409, 'photo_exists')
            return {'id': photo_id}
        self.db.execute('INSERT INTO photos VALUES (?,?,?,?,?)',
                        (photo_id, account_id, content_type, content, self.auth.now()))
        return {'id': photo_id}

    def photo(self, token, photo_id):
        account_id = self._account(token)
        if not isinstance(photo_id, str) or not _UUID.match(photo_id):
            raise ApiError(400, 'invalid_photo')
        row = self.db.execute('SELECT * FROM photos WHERE id=?', (photo_id,)).fetchone()
        if row is None or (row['account_id'] != account_id and not self._sees(account_id, photo_id)):
            raise ApiError(404, 'photo_not_found')
        return {'id': photo_id, 'contentType': row['content_type'],
                'data': base64.b64encode(row['data']).decode()}

    def delete_photo(self, token, photo_id):
        account_id = self._account(token)
        self.db.execute('DELETE FROM photos WHERE id=? AND account_id=?', (photo_id, account_id))
        return {'deleted': True}

    def _sees(self, account_id, photo_id):
        """A package of a shared kit the person takes part in shows the photo.
        Its author may have left the kit: what they added stays."""
        query = ('SELECT 1 FROM shared_kits k WHERE instr(k.data, :photo) > 0 AND (k.owner_id=:me OR EXISTS '
                 '(SELECT 1 FROM kit_members m WHERE m.kit_id=k.id AND m.account_id=:me)) LIMIT 1')
        return self.db.execute(query, {'me': account_id, 'photo': photo_id}).fetchone() is not None

    def collect_photos(self):
        """Deletes the photos no kit shows any more (the package was removed).
        A day's grace: the photo may arrive before the kit that shows it."""
        self.db.execute('DELETE FROM photos WHERE created_at<? '
                        'AND NOT EXISTS (SELECT 1 FROM cloud_documents d WHERE d.account_id=photos.account_id AND instr(d.data, photos.id) > 0) '
                        'AND NOT EXISTS (SELECT 1 FROM shared_kits k WHERE instr(k.data, photos.id) > 0)',
                        (self.auth.now() - PHOTO_GRACE,))

    # ---- consent ----

    def forget(self, account_id):
        """The consent is revoked: the person's shared kits, memberships and
        photos go at once."""
        self.db.execute('DELETE FROM shared_kits WHERE owner_id=?', (account_id,))
        self.db.execute('DELETE FROM kit_members WHERE account_id=?', (account_id,))
        self.db.execute('DELETE FROM photos WHERE account_id=?', (account_id,))

    def cleanup(self):
        now = self.auth.now()
        self.db.execute("DELETE FROM kit_invites WHERE expires_at<? OR (status<>'pending' AND answered_at<?)",
                        (now - INVITE_TTL, now - INVITE_TTL))
        self.db.execute('DELETE FROM kit_changes WHERE at<?', (now - CHANGES_KEPT,))


def _dump(value):
    return json.dumps(value, ensure_ascii=False, separators=(',', ':'))


def changes_between(old, new):
    """(kind, medicine id, name, detail) for every package that differs.

    Kinds: `added`, `removed`, `moved` (detail — the new place), `stock`
    (detail — JSON `{"from":10,"to":8,"unit":"таблетки"}` or
    `{"level":"half"}`), `opened`, `edited`.
    """
    before = {item['id']: item for item in old.get('medicines', []) if isinstance(item, dict)}
    after = {item['id']: item for item in new.get('medicines', []) if isinstance(item, dict)}
    result = []
    for key, item in after.items():
        name = str(item.get('name', ''))
        previous = before.get(key)
        if previous is None:
            result.append(('added', key, name, ''))
            continue
        if _same(previous, item):
            continue
        if previous.get('location') != item.get('location'):
            result.append(('moved', key, name, str(item.get('location') or '')))
        elif previous.get('quantity') != item.get('quantity') or previous.get('stockLevel') != item.get('stockLevel'):
            if previous.get('stockLevel') != item.get('stockLevel') and item.get('stockLevel'):
                detail = {'level': item.get('stockLevel')}
            else:
                detail = {'from': previous.get('quantity'), 'to': item.get('quantity'), 'unit': item.get('unit')}
            result.append(('stock', key, name, _dump(detail)))
        elif not previous.get('openedAt') and item.get('openedAt'):
            result.append(('opened', key, name, ''))
        else:
            result.append(('edited', key, name, ''))
    for key, item in before.items():
        if key not in after:
            result.append(('removed', key, str(item.get('name', '')), ''))
    return result


def _same(first, second):
    # Bookkeeping dates change with every edit; they are not a change of their own.
    # A field missing in an older app's copy equals an empty one.
    ignored = ('updatedAt', 'stockUpdatedAt', 'photoAt')
    return ({k: v for k, v in first.items() if k not in ignored and v is not None}
            == {k: v for k, v in second.items() if k not in ignored and v is not None})
