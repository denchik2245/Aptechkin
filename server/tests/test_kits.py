import base64
import io
import json
import unittest

from server.app import handler_for
from server.auth import ApiError, AuthService, Config
from server.kits import changes_between

KIT = 'aaaaaaaa-0000-4000-8000-000000000001'
KIT2 = 'aaaaaaaa-0000-4000-8000-000000000002'
PHOTO_ID = '0f8fad5b-d9cb-469f-a165-70867728950e'


def kit(kit_id=KIT, name='Дом', medicines=()):
    return {'format': 1, 'pharmacy': {'id': kit_id, 'name': name, 'icon': 'home'},
            'medicines': [dict(item, pharmacyId=kit_id) for item in medicines]}


IBU = {'id': 'm1', 'name': 'Ибупрофен', 'quantity': 20, 'unit': 'таблетки', 'location': 'Полка'}


class KitTests(unittest.TestCase):
    def setUp(self):
        self.time = 2000000
        self.service = AuthService(Config(pepper='test-only-pepper-' * 3, dev_delivery=True, cloud_for_all=True,
                                          health_consent=('2026-12-06', 'a' * 64)), now=lambda: self.time)
        self.addCleanup(self.service.close)
        self.kits = self.service.kits

    def person(self, email, name, consent=True):
        self.time += 61
        challenge = self.service.email_start(email, 'ip')
        token = self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode'])['sessionToken']
        self.service.rename(token, name)
        if consent:
            self.time += 61
            challenge = self.service.email_start('', 'ip', purpose='consent', token=token,
                                                 document={'document': 'health', 'version': '2026-12-06'})
            self.service.email_verify(challenge['challengeId'], challenge['binding'], challenge['devCode'])
        return token

    def error(self, code, action):
        with self.assertRaises(ApiError) as caught:
            action()
        self.assertEqual(caught.exception.code, code)

    def shared(self):
        olga = self.person('olga@example.test', 'Ольга')
        sergey = self.person('sergey@example.test', 'Сергей')
        self.kits.share(olga, KIT, kit(medicines=[IBU]))
        invite = self.kits.invite(olga, KIT, 'edit')
        self.kits.accept(sergey, invite['token'])
        return olga, sergey

    def test_invite_link_lets_a_member_in_once(self):
        olga = self.person('olga@example.test', 'Ольга')
        sergey = self.person('sergey@example.test', 'Сергей')
        anna = self.person('anna@example.test', 'Анна')
        shared = self.kits.share(olga, KIT, kit(medicines=[IBU]))
        self.assertEqual((shared['role'], shared['revision'], shared['members']), ('owner', 1, []))
        invite = self.kits.invite(olga, KIT, 'view')
        self.assertEqual(len(self.kits.list(olga)['kits'][0]['invites']), 1)
        preview = self.kits.preview(invite['token'])
        self.assertEqual((preview['kitName'], preview['ownerName'], preview['role'], preview['status']),
                         ('Дом', 'Ольга', 'view', 'pending'))
        self.assertNotIn('data', preview)
        self.error('own_kit', lambda: self.kits.accept(olga, invite['token']))
        joined = self.kits.accept(sergey, invite['token'])
        self.assertEqual(joined['role'], 'view')
        self.assertEqual(joined['data']['medicines'][0]['name'], 'Ибупрофен')
        self.assertNotIn('invites', joined)
        self.assertEqual(self.kits.preview(invite['token'], sergey)['yourRole'], 'view')
        self.error('invite_accepted', lambda: self.kits.accept(anna, invite['token']))
        # A used link no longer tells whose kit it was.
        used = self.kits.preview(invite['token'])
        self.assertEqual((used['status'], 'kitName' in used, 'ownerName' in used), ('accepted', False, False))
        self.assertEqual(self.kits.list(anna)['kits'], [])
        owner_view = self.kits.list(olga)['kits'][0]
        self.assertEqual([(m['name'], m['role']) for m in owner_view['members']], [('Сергей', 'view')])
        self.assertEqual(owner_view['invites'], [])

    def test_invite_expires_after_seven_days_and_can_be_declined_or_revoked(self):
        olga = self.person('olga@example.test', 'Ольга')
        sergey = self.person('sergey@example.test', 'Сергей')
        self.kits.share(olga, KIT, kit())
        late = self.kits.invite(olga, KIT, 'edit')
        declined = self.kits.invite(olga, KIT, 'edit')
        revoked = self.kits.invite(olga, KIT, 'edit')
        self.kits.decline(declined['token'])
        self.kits.revoke_invite(olga, KIT, revoked['id'])
        self.error('invite_declined', lambda: self.kits.accept(sergey, declined['token']))
        self.error('invite_revoked', lambda: self.kits.accept(sergey, revoked['token']))
        self.time += 4 * 86400
        self.service.me(sergey)  # the session stays alive (7 days idle)
        self.time += 3 * 86400
        self.assertEqual(self.kits.preview(late['token'])['status'], 'expired')
        self.error('invite_expired', lambda: self.kits.accept(sergey, late['token']))
        self.error('invite_not_found', lambda: self.kits.preview('x' * 32))

    def test_accepting_needs_the_signed_consent(self):
        olga = self.person('olga@example.test', 'Ольга')
        sergey = self.person('sergey@example.test', 'Сергей', consent=False)
        self.kits.share(olga, KIT, kit())
        invite = self.kits.invite(olga, KIT, 'edit')
        self.assertEqual(self.kits.preview(invite['token'])['status'], 'pending')
        self.error('health_data_processing_not_enabled', lambda: self.kits.accept(sergey, invite['token']))

    def test_roles_guard_saving_inviting_and_members(self):
        olga, sergey = self.shared()
        anna = self.person('anna@example.test', 'Анна')
        self.error('kit_not_found', lambda: self.kits.save(anna, KIT, 1, kit()))
        self.error('not_allowed', lambda: self.kits.invite(sergey, KIT, 'edit'))
        self.error('kit_exists', lambda: self.kits.share(sergey, KIT, kit()))
        self.assertEqual(self.kits.save(sergey, KIT, 1, kit(medicines=[IBU, {'id': 'm2', 'name': 'Смекта'}]))['revision'], 2)
        self.error('revision_conflict', lambda: self.kits.save(olga, KIT, 1, kit()))
        sergey_id = self.kits.list(sergey)['accountId']
        self.kits.set_role(olga, KIT, sergey_id, 'view')
        self.error('not_allowed', lambda: self.kits.save(sergey, KIT, 2, kit()))
        self.error('invalid_kit', lambda: self.kits.save(olga, KIT, 2, kit(KIT2)))
        self.error('invalid_kit', lambda: self.kits.save(olga, KIT, 2, {
            'pharmacy': {'id': KIT, 'name': 'Дом'}, 'medicines': [{'id': 'm1', 'pharmacyId': 'other'}]}))
        self.kits.remove_member(olga, KIT, sergey_id)
        self.assertEqual(self.kits.list(sergey)['kits'], [])
        self.error('kit_not_found', lambda: self.kits.leave(sergey, KIT))

    def test_member_leaves_and_owner_deletes_for_everyone(self):
        olga, sergey = self.shared()
        self.kits.leave(sergey, KIT)
        self.assertEqual(self.kits.list(olga)['kits'][0]['members'], [])
        self.error('not_allowed', lambda: self.kits.leave(olga, KIT))
        invite = self.kits.invite(olga, KIT, 'edit')
        self.kits.accept(sergey, invite['token'])
        self.error('not_allowed', lambda: self.kits.delete(sergey, KIT))
        self.kits.delete(olga, KIT)
        self.assertEqual(self.kits.list(sergey)['kits'], [])
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM kit_invites').fetchone()[0], 0)

    def test_saves_become_recent_changes_with_their_author(self):
        olga, sergey = self.shared()
        moved = dict(IBU, location='Холодильник')
        self.time += 10
        self.kits.save(sergey, KIT, 1, kit(medicines=[moved, {'id': 'm2', 'name': 'Смекта'}]))
        self.time += 10
        self.kits.save(olga, KIT, 2, kit(medicines=[dict(moved, quantity=18)]))
        view = self.kits.list(olga)['kits'][0]
        self.assertEqual(view['updatedBy']['name'], 'Ольга')
        self.assertEqual([(c['by']['name'], c['kind'], c['medicine']) for c in view['changes']], [
            ('Ольга', 'removed', 'Смекта'), ('Ольга', 'stock', 'Ибупрофен'),
            ('Сергей', 'added', 'Смекта'), ('Сергей', 'moved', 'Ибупрофен')])
        self.assertEqual(json.loads(view['changes'][1]['detail']), {'from': 20, 'to': 18, 'unit': 'таблетки'})
        self.assertEqual(view['members'][0]['added'], 1)
        self.assertEqual(view['members'][0]['lastChangeAt'], self.time - 10)

    def test_several_write_offs_in_a_row_are_one_line(self):
        olga, sergey = self.shared()
        for revision, left in enumerate((19, 18, 17), start=1):
            self.kits.save(sergey, KIT, revision, kit(medicines=[dict(IBU, quantity=left)]))
            self.time += 5
        self.kits.save(olga, KIT, 4, kit(medicines=[dict(IBU, quantity=16)]))
        changes = self.kits.list(olga)['kits'][0]['changes']
        self.assertEqual([(c['by']['name'], json.loads(c['detail'])['from'], json.loads(c['detail'])['to']) for c in changes],
                         [('Ольга', 17, 16), ('Сергей', 20, 17)])

    def test_changes_between_ignores_bookkeeping_dates(self):
        before = kit(medicines=[dict(IBU, updatedAt='2026-09-01')])['medicines']
        after = kit(medicines=[dict(IBU, updatedAt='2026-09-05', openedAt='2026-09-05')])['medicines']
        self.assertEqual(changes_between({'medicines': before}, {'medicines': before}), [])
        self.assertEqual(changes_between({'medicines': before}, {'medicines': after}), [('opened', 'm1', 'Ибупрофен', '')])

    def test_the_first_kit_of_every_phone_must_get_its_own_id(self):
        olga = self.person('olga@example.test', 'Ольга')
        self.error('invalid_kit', lambda: self.kits.share(olga, 'home', kit('home')))

    def test_photos_are_seen_by_the_people_of_a_kit_that_shows_them(self):
        olga, sergey = self.shared()
        anna = self.person('anna@example.test', 'Анна')
        data = base64.b64encode(b'\xff\xd8 jpeg').decode()
        self.kits.upload_photo(olga, PHOTO_ID, 'image/jpeg', data)
        # A photo of the owner's own kit is not the members' business.
        self.error('photo_not_found', lambda: self.kits.photo(sergey, PHOTO_ID))
        self.kits.save(olga, KIT, 1, kit(medicines=[dict(IBU, photoId=PHOTO_ID)]))
        self.assertEqual(self.kits.photo(sergey, PHOTO_ID)['data'], data)
        self.error('photo_not_found', lambda: self.kits.photo(anna, PHOTO_ID))
        self.error('photo_exists', lambda: self.kits.upload_photo(anna, PHOTO_ID, 'image/jpeg', data))
        self.error('invalid_photo', lambda: self.kits.upload_photo(olga, 'not-a-uuid', 'image/jpeg', data))
        self.error('invalid_photo', lambda: self.kits.upload_photo(olga, PHOTO_ID, 'text/html', data))
        self.error('photo_too_large', lambda: self.kits.upload_photo(
            olga, '1f8fad5b-d9cb-469f-a165-70867728950e', 'image/jpeg', base64.b64encode(b'x' * (1536 * 1024 + 1)).decode()))
        self.kits.delete_photo(sergey, PHOTO_ID)
        self.assertEqual(self.kits.photo(olga, PHOTO_ID)['id'], PHOTO_ID)
        self.kits.delete_photo(olga, PHOTO_ID)
        self.error('photo_not_found', lambda: self.kits.photo(olga, PHOTO_ID))

    def test_a_members_photo_stays_after_they_leave_and_goes_with_the_package(self):
        olga, sergey = self.shared()
        self.kits.upload_photo(sergey, PHOTO_ID, 'image/jpeg', base64.b64encode(b'jpeg').decode())
        self.kits.save(sergey, KIT, 1, kit(medicines=[dict(IBU, photoId=PHOTO_ID)]))
        self.kits.leave(sergey, KIT)
        self.time += 2 * 86400
        self.kits.collect_photos()
        self.assertEqual(self.kits.photo(olga, PHOTO_ID)['id'], PHOTO_ID)
        self.kits.save(olga, KIT, 2, kit())
        self.kits.collect_photos()
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM photos').fetchone()[0], 0)

    def test_revoking_the_consent_and_deleting_the_account_remove_kits_and_photos(self):
        olga, sergey = self.shared()
        self.kits.upload_photo(sergey, PHOTO_ID, 'image/png', base64.b64encode(b'png').decode())
        self.service.revoke_consent(sergey)
        self.assertEqual(self.kits.list(olga)['kits'][0]['members'], [])
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM photos').fetchone()[0], 0)
        self.service.revoke_consent(olga)
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM shared_kits').fetchone()[0], 0)
        anna = self.person('anna@example.test', 'Анна')
        self.kits.share(anna, KIT2, kit(KIT2))
        self.time += 1
        self.service.delete_account(anna)
        self.assertEqual(self.service.db.execute('SELECT count(*) FROM shared_kits').fetchone()[0], 0)

    def test_http_routes_need_csrf_and_open_the_invite_without_a_session(self):
        olga = self.person('olga@example.test', 'Ольга')
        csrf = self.service.csrf(olga)['csrfToken']
        Handler = handler_for(self.service, 8030)

        def request(method, path, body=None, headers=None):
            handler = Handler.__new__(Handler)
            payload = json.dumps(body or {}).encode()
            handler.path = path
            handler.headers = {'Content-Type': 'application/json', 'Content-Length': str(len(payload)),
                               'Authorization': f'Bearer {olga}', **(headers or {})}
            handler.rfile = io.BytesIO(payload)
            handler.wfile = io.BytesIO()
            handler.client_address = ('127.0.0.1', 1)
            sent = {}
            handler.send_response = lambda code: sent.setdefault('status', code)
            handler.send_header = lambda *_: None
            handler.end_headers = lambda: None
            getattr(handler, f'do_{method}')()
            return sent['status'], json.loads(handler.wfile.getvalue())

        status, body = request('POST', '/api/kits/share', {'kitId': KIT, 'data': kit()})
        self.assertEqual((status, body['error']), (403, 'csrf_failed'))
        status, body = request('POST', '/api/kits/share', {'kitId': KIT, 'data': kit()}, {'X-CSRF-Token': csrf})
        self.assertEqual((status, body['role']), (200, 'owner'))
        status, body = request('POST', '/api/kits/invite', {'kitId': KIT, 'role': 'edit'}, {'X-CSRF-Token': csrf})
        token = body['token']
        status, body = request('POST', '/api/invites/preview', {'token': token}, {'Authorization': ''})
        self.assertEqual((status, body['kitName']), (200, 'Дом'))
        status, body = request('GET', '/api/kits')
        self.assertEqual((status, len(body['kits'])), (200, 1))


if __name__ == '__main__':
    unittest.main()
