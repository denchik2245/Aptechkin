import 'dart:convert';

import 'package:aptechka/features/accounts/data/account_api.dart';
import 'package:aptechka/features/accounts/data/session_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The contract of `server/` in miniature: one account, codes `123456`.
class FakeAccountServer {
  bool online = true;
  bool sessionValid = false;
  bool fresh = true;
  String name = 'Мой аккаунт';

  /// The operator's account: the server keeps its kits.
  bool cloudEnabled = false;

  /// Cloud for everyone with the signed health-data consent.
  bool cloudOffered = false;
  bool consentSigned = false;
  String? _startedPurpose;
  int revision = 0;
  Map<String, Object?>? data;
  int saves = 0;

  /// Shared kits as `GET /api/kits` returns them to the account `a1`.
  final kits = <String, Map<String, Object?>>{};

  /// The invitation `token-invite` (`POST /api/invites/preview`).
  Map<String, Object?>? invitation;

  /// What accepting it adds to [kits].
  Map<String, Object?>? invitedKit;
  final photos = <String, String>{};
  int kitSaves = 0;
  final calls = <String>[];
  final headers = <String, Map<String, String>>{};

  static const consentVersion = '2026-12-06';

  /// `GET /api/account`.
  Map<String, Object?> account() => {
    'id': 'a1',
    'name': name,
    'createdAt': 1764930000,
    'cloudEnabled': cloudEnabled,
    'cloudOffered': cloudOffered,
    'healthConsentVersion': cloudOffered ? consentVersion : null,
    'healthConsent': consentSigned
        ? {'version': consentVersion, 'signedAt': 1764930000, 'current': true}
        : null,
    'identities': [
      {'provider': 'email', 'subject': 'anna@example.test'},
    ],
  };

  late final client = MockClient((request) async {
    if (!online) throw http.ClientException('offline');
    final path = request.url.path.replaceFirst('/api/', '');
    calls.add(path);
    headers[path] = request.headers;
    final body = request.body.isEmpty
        ? const <String, Object?>{}
        : Map<String, Object?>.from(jsonDecode(request.body) as Map);
    http.Response json(Object value, [int status = 200]) => http.Response(
      jsonEncode(value),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    http.Response error(String code, int status) =>
        json({'error': code}, status);
    final authorized =
        request.headers['Authorization'] == 'Bearer token-1' ||
        request.headers['Authorization'] == null;
    switch (path) {
      case 'auth/email/start':
        if (body['purpose'] == 'reauth' && !sessionValid) {
          return error('session_expired', 401);
        }
        if (body['purpose'] == 'consent') {
          if (!cloudOffered) {
            return error('health_data_processing_not_enabled', 423);
          }
          final document = body['document'] as Map?;
          if (document?['version'] != consentVersion) {
            return error('consent_document_changed', 409);
          }
        }
        _startedPurpose = body['purpose'] as String?;
        return json({
          'challengeId': 'c1',
          'binding': 'b1',
          'retryAfter': 60,
          'devCode': '123456',
        });
      case 'auth/email/verify':
        if (body['code'] != '123456') {
          return error('invalid_or_expired_code', 401);
        }
        if (body['challengeId'] != 'c1' || body['binding'] != 'b1') {
          return error('invalid_or_expired_code', 401);
        }
        if (request.headers['X-CSRF-Token'] != null) {
          if (_startedPurpose == 'consent') {
            consentSigned = true;
            cloudEnabled = true;
            return json({
              'accountId': 'a1',
              'consent': {
                'version': consentVersion,
                'signedAt': 1764930000,
                'current': true,
              },
            });
          }
          fresh = true;
          return json({'accountId': 'a1', 'reauthenticated': true});
        }
        sessionValid = true;
        fresh = true;
        return json({
          'accountId': 'a1',
          'sessionId': 's1',
          'sessionToken': 'token-1',
          'csrfToken': 'csrf-1',
        });
      case 'account':
        if (!sessionValid || !authorized) return error('session_expired', 401);
        return json(account());
      case 'account/csrf':
        if (!sessionValid) return error('session_expired', 401);
        return json({'csrfToken': 'csrf-2'});
      case 'account/name':
        if (!sessionValid) return error('session_expired', 401);
        name = (body['name'] as String).trim();
        return json({
          'id': 'a1',
          'name': name,
          'identities': [
            {'provider': 'email', 'subject': 'anna@example.test'},
          ],
        });
      case 'account/consent/revoke':
        if (!sessionValid) return error('session_expired', 401);
        consentSigned = false;
        cloudEnabled = false;
        revision = 0;
        data = null;
        return json(account());
      case 'auth/logout':
        sessionValid = false;
        return json({'signedOut': true});
      case 'cloud':
        if (!sessionValid) return error('session_expired', 401);
        if (!cloudEnabled) {
          return error('health_data_processing_not_enabled', 423);
        }
        return json({'revision': revision, 'data': data, 'updatedAt': null});
      case 'cloud/save':
        if (!sessionValid) return error('session_expired', 401);
        if (!cloudEnabled) {
          return error('health_data_processing_not_enabled', 423);
        }
        if (body['baseRevision'] != revision) {
          return error('revision_conflict', 409);
        }
        revision++;
        saves++;
        data = Map<String, Object?>.from(body['data']! as Map);
        return json({'revision': revision, 'updatedAt': 1764930000});
      case 'kits':
        if (!cloudEnabled) {
          return error('health_data_processing_not_enabled', 423);
        }
        return json({'accountId': 'a1', 'kits': kits.values.toList()});
      case 'kits/share':
        final id = body['kitId']! as String;
        kits[id] ??= sharedKit(
          id: id,
          role: 'owner',
          owner: 'a1',
          ownerName: name,
          data: Map<String, Object?>.from(body['data']! as Map),
        )..['invites'] = <Object?>[];
        return json(kits[id]!);
      case 'kits/save':
        final kit = kits[body['kitId']];
        if (kit == null) return error('kit_not_found', 404);
        if (kit['role'] == 'view') return error('not_allowed', 403);
        if (body['baseRevision'] != kit['revision']) {
          return error('revision_conflict', 409);
        }
        kitSaves++;
        kit['revision'] = (kit['revision']! as int) + 1;
        kit['data'] = body['data'];
        return json({'revision': kit['revision']});
      case 'kits/invite':
        final invite = {
          'id': 'i1',
          'role': body['role'],
          'expiresAt':
              DateTime.now()
                  .add(const Duration(days: 7))
                  .millisecondsSinceEpoch ~/
              1000,
        };
        (kits[body['kitId']]!['invites']! as List).add(invite);
        return json({...invite, 'token': 'token-invite'});
      case 'kits/invite/revoke':
        (kits[body['kitId']]!['invites']! as List).clear();
        return json(kits[body['kitId']]!);
      case 'kits/member':
        for (final person in kits[body['kitId']]!['members']! as List) {
          if ((person as Map)['id'] == body['accountId']) {
            person['role'] = body['role'];
          }
        }
        return json(kits[body['kitId']]!);
      case 'kits/member/remove':
        (kits[body['kitId']]!['members']! as List).removeWhere(
          (person) => (person as Map)['id'] == body['accountId'],
        );
        return json(kits[body['kitId']]!);
      case 'kits/delete' || 'kits/leave':
        if (kits.remove(body['kitId']) == null) {
          return error('kit_not_found', 404);
        }
        return json({'ok': true});
      case 'invites/preview':
        return invitation == null
            ? error('invite_not_found', 404)
            : json(invitation!);
      case 'invites/accept':
        if (!cloudEnabled) {
          return error('health_data_processing_not_enabled', 423);
        }
        final kit = invitedKit!;
        kits[kit['id']! as String] = kit;
        return json(kit);
      case 'invites/decline':
        invitation!['status'] = 'declined';
        return json({'declined': true});
      case 'photos/upload':
        photos[body['id']! as String] = body['data']! as String;
        return json({'id': body['id']});
      case 'photos/get':
        final photo = photos[body['id']];
        return photo == null
            ? error('photo_not_found', 404)
            : json({'id': body['id'], 'data': photo});
      case 'photos/delete':
        photos.remove(body['id']);
        return json({'deleted': true});
      case 'account/delete':
        if (!sessionValid) return error('session_expired', 401);
        if (!fresh) return error('reauthentication_required', 401);
        sessionValid = false;
        return json({'deleted': true});
    }
    return error('not_found', 404);
  });
}

/// One shared kit in the form of `server/kits.py`.
Map<String, Object?> sharedKit({
  required String id,
  required String role,
  required String owner,
  required String ownerName,
  required Map<String, Object?> data,
  List<Map<String, Object?>> members = const [],
  List<Map<String, Object?>> changes = const [],
}) => {
  'id': id,
  'role': role,
  'revision': 1,
  'data': data,
  'updatedAt': 1764930000,
  'updatedBy': null,
  'owner': {'id': owner, 'name': ownerName, 'role': 'owner'},
  'members': [...members],
  'changes': [...changes],
};

AccountApi apiFor(
  FakeAccountServer server, {
  SessionStore? sessions,
  bool cookie = false,
}) => AccountApi(
  client: server.client,
  baseUri: Uri.parse('http://127.0.0.1:5180/api/'),
  sessions: sessions ?? MemorySessionStore(),
  cookieSession: cookie,
  device: 'Тест',
);
