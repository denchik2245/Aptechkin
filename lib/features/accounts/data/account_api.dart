import 'dart:async';
import 'dart:convert';

import 'package:aptechka/features/accounts/data/session_store.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:http/http.dart' as http;

/// Client of the account server (`server/`, contract in `server/README.md`).
///
/// Every failure is an [AccountApiException]; no answer at all is
/// [AccountApiException.network].
class AccountApi {
  AccountApi({
    required this.client,
    required this.baseUri,
    required this.sessions,
    required this.cookieSession,
    this.device = 'Аптечкин',
    this.timeout = const Duration(seconds: 15),
  });

  final http.Client client;
  final Uri baseUri;
  final SessionStore sessions;

  /// The browser: the session is an HttpOnly cookie, not a bearer token.
  final bool cookieSession;

  /// Shown in the server's list of sessions («Android», «Браузер»).
  final String device;
  final Duration timeout;

  /// Sends a one-time code. For [EmailPurpose.reauth] the server picks the
  /// account's own address and [email] is ignored.
  ///
  /// For [EmailPurpose.consent] pass the [consentVersion] the person read:
  /// the code signs that edition only.
  Future<EmailChallenge> startEmail(
    String email, {
    EmailPurpose purpose = EmailPurpose.signin,
    String? consentVersion,
  }) async {
    final ownAddress = purpose != EmailPurpose.signin;
    final body = await _post('auth/email/start', {
      'email': email.trim(),
      'purpose': purpose.name,
      if (purpose == EmailPurpose.consent)
        'document': {'document': 'health', 'version': consentVersion},
    }, authorized: ownAddress);
    return EmailChallenge(
      id: body['challengeId'] as String,
      binding: body['binding'] as String,
      email: ownAddress ? '' : email.trim().toLowerCase(),
      purpose: purpose,
      retryAfter: Duration(seconds: body['retryAfter'] as int? ?? 60),
      devCode: body['devCode'] as String?,
    );
  }

  /// Checks the code. Signing in stores the new session; re-authentication
  /// refreshes the current one.
  Future<void> verifyEmail(EmailChallenge challenge, String code) async {
    final body = await _post('auth/email/verify', {
      'challengeId': challenge.id,
      'binding': challenge.binding,
      'code': code,
      'device': device,
    }, authorized: challenge.purpose != EmailPurpose.signin);
    if (challenge.purpose == EmailPurpose.signin) {
      await sessions.write(
        StoredSession(
          token: cookieSession ? null : body['sessionToken'] as String,
          csrf: body['csrfToken'] as String,
        ),
      );
    }
  }

  /// The signed-in account; `null` when there is no session or it expired.
  Future<CloudAccount?> me() async {
    final stored = await sessions.read();
    if (!cookieSession && stored == null) return null;
    try {
      final account = CloudAccount.fromServer(await _get('account'));
      if (cookieSession && stored == null) {
        // After a page reload: the cookie is there, the CSRF token is not.
        final csrf = await _get('account/csrf');
        await sessions.write(StoredSession(csrf: csrf['csrfToken'] as String));
      }
      return account;
    } on AccountApiException catch (error) {
      if (!error.sessionLost) rethrow;
      await sessions.clear();
      return null;
    }
  }

  Future<CloudAccount> rename(String name) async =>
      CloudAccount.fromServer(await _post('account/name', {'name': name}));

  /// Revokes the health-data consent: the server deletes the account's
  /// copy of the kits at once and answers with the account.
  Future<CloudAccount> revokeConsent() async =>
      CloudAccount.fromServer(await _post('account/consent/revoke', const {}));

  /// Ends the session on the server, then forgets it here.
  Future<void> signOut() async {
    try {
      await _post('auth/logout', const {});
    } finally {
      await sessions.clear();
    }
  }

  /// Throws `reauthentication_required` when the sign-in is older than ten
  /// minutes: confirm with [startEmail] (`reauth`) and [verifyEmail] first.
  Future<void> deleteAccount() async {
    await _post('account/delete', const {'confirmation': 'DELETE'});
    await sessions.clear();
  }

  /// The account's kits as last saved (`GET /api/cloud`). Only accounts
  /// with `cloudEnabled` may call it; others get `423`.
  Future<CloudSnapshot> loadCloud() async {
    final body = await _get('cloud');
    return CloudSnapshot.fromServer(body);
  }

  /// Saves [data] if the account's copy is still [baseRevision]; otherwise
  /// throws `revision_conflict` and the caller merges the newer copy.
  Future<CloudSnapshot> saveCloud(
    int baseRevision,
    Map<String, Object?> data,
  ) async {
    final body = await _post('cloud/save', {
      'baseRevision': baseRevision,
      'data': data,
    });
    return CloudSnapshot.fromServer({...body, 'data': data});
  }

  /// Forgets the session without asking the server (it is already gone).
  Future<void> forgetSession() => sessions.clear();

  Future<Map<String, Object?>> _get(String path) async {
    final stored = await sessions.read();
    return _send(
      () => client.get(baseUri.resolve(path), headers: _headers(stored)),
    );
  }

  Future<Map<String, Object?>> _post(
    String path,
    Map<String, Object?> body, {
    bool authorized = true,
  }) async {
    final stored = authorized ? await sessions.read() : null;
    return _send(
      () => client.post(
        baseUri.resolve(path),
        headers: {
          ..._headers(stored),
          'Content-Type': 'application/json',
          if (stored != null) 'X-CSRF-Token': stored.csrf,
        },
        body: jsonEncode(body),
      ),
    );
  }

  Map<String, String> _headers(StoredSession? stored) => {
    'Accept': 'application/json',
    if (stored?.token case final token?) 'Authorization': 'Bearer $token',
  };

  Future<Map<String, Object?>> _send(
    Future<http.Response> Function() request,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on AccountApiException {
      rethrow;
    } catch (_) {
      // Socket, TLS, timeout, browser fetch failure: all mean «no answer».
      throw const AccountApiException.network();
    }
    Map<String, Object?> body;
    try {
      body = Map<String, Object?>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
    } catch (_) {
      // Not our server (for example, the static server answered index.html).
      throw AccountApiException('bad_response', status: response.statusCode);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    throw AccountApiException(
      body['error'] as String? ?? 'http_${response.statusCode}',
      status: response.statusCode,
    );
  }
}
