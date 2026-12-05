import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Session credentials of the account server.
///
/// On Android the session token lives in the Keystore-backed secure storage
/// and goes as `Authorization: Bearer`. In the browser the token is an
/// HttpOnly cookie the page cannot read: only the CSRF token is kept, in
/// memory, and fetched again after a reload (`GET /api/account/csrf`).
class StoredSession {
  const StoredSession({this.token, required this.csrf});

  /// `null` in the browser (the cookie carries the session).
  final String? token;
  final String csrf;
}

abstract interface class SessionStore {
  Future<StoredSession?> read();
  Future<void> write(StoredSession session);
  Future<void> clear();
}

/// Android and other native builds.
class SecureSessionStore implements SessionStore {
  SecureSessionStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _tokenKey = 'aptechkin_session_token';
  static const _csrfKey = 'aptechkin_session_csrf';

  @override
  Future<StoredSession?> read() async {
    final token = await _storage.read(key: _tokenKey);
    final csrf = await _storage.read(key: _csrfKey);
    return token == null || csrf == null
        ? null
        : StoredSession(token: token, csrf: csrf);
  }

  @override
  Future<void> write(StoredSession session) async {
    await _storage.write(key: _tokenKey, value: session.token);
    await _storage.write(key: _csrfKey, value: session.csrf);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _csrfKey);
  }
}

/// The browser, and tests.
class MemorySessionStore implements SessionStore {
  StoredSession? _session;

  @override
  Future<StoredSession?> read() async => _session;

  @override
  Future<void> write(StoredSession session) async => _session = session;

  @override
  Future<void> clear() async => _session = null;
}
