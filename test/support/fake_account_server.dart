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
        if (!cloudEnabled) return error('health_data_processing_not_enabled', 423);
        return json({'revision': revision, 'data': data, 'updatedAt': null});
      case 'cloud/save':
        if (!sessionValid) return error('session_expired', 401);
        if (!cloudEnabled) return error('health_data_processing_not_enabled', 423);
        if (body['baseRevision'] != revision) {
          return error('revision_conflict', 409);
        }
        revision++;
        saves++;
        data = Map<String, Object?>.from(body['data']! as Map);
        return json({'revision': revision, 'updatedAt': 1764930000});
      case 'account/delete':
        if (!sessionValid) return error('session_expired', 401);
        if (!fresh) return error('reauthentication_required', 401);
        sessionValid = false;
        return json({'deleted': true});
    }
    return error('not_found', 404);
  });
}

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
