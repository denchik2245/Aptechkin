import 'dart:convert';

import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/data/account_api.dart';
import 'package:aptechka/features/accounts/data/session_store.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The contract of `server/` in miniature: one account, codes `123456`.
class FakeAccountServer {
  bool online = true;
  bool sessionValid = false;
  bool fresh = true;
  String name = 'Мой аккаунт';
  final calls = <String>[];
  final headers = <String, Map<String, String>>{};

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
        return json({
          'id': 'a1',
          'name': name,
          'createdAt': 1764930000,
          'identities': [
            {'provider': 'email', 'subject': 'anna@example.test'},
          ],
        });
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
      case 'auth/logout':
        sessionValid = false;
        return json({'signedOut': true});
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

Future<ProviderContainer> containerFor(AccountApi? api) async {
  final container = ProviderContainer(
    overrides: [accountApiProvider.overrideWithValue(api)],
  );
  addTearDown(container.dispose);
  await container.read(accountProvider.future);
  // Let the background refresh finish.
  await Future<void>.delayed(Duration.zero);
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('account texts', () {
    test('server codes have Russian texts, unknown ones a general one', () {
      expect(
        accountErrorText('invalid_or_expired_code'),
        'Код не подошёл или устарел. Запросите новый',
      );
      expect(
        const AccountApiException.network().message,
        'Нет связи с сервером. Проверьте интернет',
      );
      expect(
        accountErrorText('something_new'),
        'Что-то пошло не так. Попробуйте ещё раз',
      );
    });

    test('email and code checks', () {
      expect(looksLikeEmail(' anna@example.test '), isTrue);
      expect(looksLikeEmail('anna@'), isFalse);
      expect(normalizeOneTimeCode('123 456'), '123456');
      expect(normalizeOneTimeCode('12345'), isNull);
    });

    test('avatar letter: name, or the address for the default name', () {
      const named = CloudAccount(id: 'a', name: 'анна');
      const unnamed = CloudAccount(
        id: 'a',
        name: CloudAccount.defaultName,
        email: 'olga@example.test',
      );
      expect(named.initial, 'А');
      expect(unnamed.initial, 'O');
    });
  });

  group('AccountApi', () {
    test('native: bearer token and CSRF go with protected requests', () async {
      final server = FakeAccountServer();
      final sessions = MemorySessionStore();
      final api = apiFor(server, sessions: sessions);
      final challenge = await api.startEmail('Anna@Example.test ');
      expect(challenge.email, 'anna@example.test');
      expect(challenge.devCode, '123456');
      expect(server.headers['auth/email/start']!['X-CSRF-Token'], isNull);
      await api.verifyEmail(challenge, '123456');
      expect((await sessions.read())!.token, 'token-1');
      await api.rename('Анна');
      final sent = server.headers['account/name']!;
      expect(sent['Authorization'], 'Bearer token-1');
      expect(sent['X-CSRF-Token'], 'csrf-1');
    });

    test('browser: no token kept; CSRF fetched again after reload', () async {
      final server = FakeAccountServer()..sessionValid = true;
      final sessions = MemorySessionStore();
      final api = apiFor(server, sessions: sessions, cookie: true);
      final account = await api.me();
      expect(account!.email, 'anna@example.test');
      final stored = await sessions.read();
      expect(stored!.token, isNull);
      expect(stored.csrf, 'csrf-2');
      expect(server.headers['account']!['Authorization'], isNull);
    });

    test(
      'expired session: me() is null and the session is forgotten',
      () async {
        final server = FakeAccountServer();
        final sessions = MemorySessionStore()
          ..write(const StoredSession(token: 'token-1', csrf: 'csrf-1'));
        expect(await apiFor(server, sessions: sessions).me(), isNull);
        expect(await sessions.read(), isNull);
      },
    );

    test(
      'no answer is a network error, a non-JSON page is bad_response',
      () async {
        final offline = FakeAccountServer()..online = false;
        await expectLater(
          apiFor(offline).startEmail('anna@example.test'),
          throwsA(
            isA<AccountApiException>().having((e) => e.isNetwork, 'net', true),
          ),
        );
        final html = AccountApi(
          client: MockClient((_) async => http.Response('<html>', 200)),
          baseUri: Uri.parse('http://127.0.0.1:5180/api/'),
          sessions: MemorySessionStore(),
          cookieSession: true,
        );
        await expectLater(
          html.startEmail('anna@example.test'),
          throwsA(
            isA<AccountApiException>().having(
              (e) => e.code,
              'code',
              'bad_response',
            ),
          ),
        );
      },
    );
  });

  group('AccountController', () {
    test('without a server sign-in is unavailable', () async {
      final container = await containerFor(null);
      final state = container.read(accountProvider).requireValue;
      expect(state.available, isFalse);
      expect(state.signedIn, isFalse);
    });

    test('sign in by code, rename, sign out', () async {
      final server = FakeAccountServer();
      final container = await containerFor(apiFor(server));
      final controller = container.read(accountProvider.notifier);
      final challenge = await controller.startEmail('anna@example.test');
      await expectLater(
        controller.verify(challenge, '000000'),
        throwsA(isA<AccountApiException>()),
      );
      await controller.verify(challenge, '123 456');
      var state = container.read(accountProvider).requireValue;
      expect(state.account!.email, 'anna@example.test');
      expect(state.account!.name, CloudAccount.defaultName);

      await controller.rename('  Анна ');
      state = container.read(accountProvider).requireValue;
      expect(state.account!.name, 'Анна');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AccountController.cacheKey), contains('Анна'));

      await controller.signOut();
      expect(container.read(accountProvider).requireValue.signedIn, isFalse);
      expect(prefs.getString(AccountController.cacheKey), isNull);
      expect(server.sessionValid, isFalse);
    });

    test('offline: the cached account stays, marked offline', () async {
      SharedPreferences.setMockInitialValues({
        AccountController.cacheKey: jsonEncode(
          const CloudAccount(id: 'a1', name: 'Анна').toJson(),
        ),
      });
      final server = FakeAccountServer()..online = false;
      final container = await containerFor(apiFor(server, cookie: true));
      final state = container.read(accountProvider).requireValue;
      expect(state.account!.name, 'Анна');
      expect(state.offline, isTrue);
    });

    test('session ended elsewhere: the app shows signed out', () async {
      SharedPreferences.setMockInitialValues({
        AccountController.cacheKey: jsonEncode(
          const CloudAccount(id: 'a1', name: 'Анна').toJson(),
        ),
      });
      final container = await containerFor(
        apiFor(FakeAccountServer(), cookie: true),
      );
      expect(container.read(accountProvider).requireValue.signedIn, isFalse);
    });

    test('deletion asks to confirm an old sign-in by code', () async {
      final server = FakeAccountServer();
      final container = await containerFor(apiFor(server));
      final controller = container.read(accountProvider.notifier);
      await controller.verify(
        await controller.startEmail('anna@example.test'),
        '123456',
      );
      server.fresh = false;
      await expectLater(
        controller.deleteAccount(),
        throwsA(
          isA<AccountApiException>().having(
            (e) => e.needsReauth,
            'reauth',
            true,
          ),
        ),
      );
      expect(container.read(accountProvider).requireValue.signedIn, isTrue);
      final reauth = await controller.startReauth();
      expect(reauth.purpose, EmailPurpose.reauth);
      await controller.verify(reauth, '123456');
      await controller.deleteAccount();
      expect(container.read(accountProvider).requireValue.signedIn, isFalse);
    });
  });
}
