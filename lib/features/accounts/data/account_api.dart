import 'dart:async';
import 'dart:convert';

import 'package:aptechka/features/accounts/data/session_store.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:aptechka/features/accounts/domain/shared_kit.dart';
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
        await _renewCsrf();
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

  // ---- «Общий доступ» (server/kits.py) ----

  /// The shared kits the account owns or takes part in.
  Future<List<SharedKitSnapshot>> loadSharedKits() async {
    final body = await _get('kits');
    return [
      for (final item in (body['kits'] as List? ?? const []))
        SharedKitSnapshot.fromServer(Map<String, Object?>.from(item as Map)),
    ];
  }

  /// Makes the account's kit shared ([data] — `{"pharmacy", "medicines"}`).
  Future<SharedKitSnapshot> shareKit(
    String kitId,
    Map<String, Object?> data,
  ) async => SharedKitSnapshot.fromServer(
    await _post('kits/share', {'kitId': kitId, 'data': data}),
  );

  /// Saves [data] over [baseRevision]; `revision_conflict` — merge first.
  Future<int> saveSharedKit(
    String kitId,
    int baseRevision,
    Map<String, Object?> data,
  ) async {
    final body = await _post('kits/save', {
      'kitId': kitId,
      'baseRevision': baseRevision,
      'data': data,
    });
    return body['revision']! as int;
  }

  Future<void> deleteSharedKit(String kitId) =>
      _post('kits/delete', {'kitId': kitId});

  Future<void> leaveSharedKit(String kitId) =>
      _post('kits/leave', {'kitId': kitId});

  Future<KitInvite> invite(String kitId, KitRole role) async =>
      KitInvite.fromServer(
        await _post('kits/invite', {'kitId': kitId, 'role': role.name}),
      );

  Future<SharedKitSnapshot> revokeInvite(String kitId, String inviteId) async =>
      SharedKitSnapshot.fromServer(
        await _post('kits/invite/revoke', {
          'kitId': kitId,
          'inviteId': inviteId,
        }),
      );

  Future<SharedKitSnapshot> setMemberRole(
    String kitId,
    String accountId,
    KitRole role,
  ) async => SharedKitSnapshot.fromServer(
    await _post('kits/member', {
      'kitId': kitId,
      'accountId': accountId,
      'role': role.name,
    }),
  );

  Future<SharedKitSnapshot> removeMember(
    String kitId,
    String accountId,
  ) async => SharedKitSnapshot.fromServer(
    await _post('kits/member/remove', {
      'kitId': kitId,
      'accountId': accountId,
    }),
  );

  /// Works without a session: the link alone tells who invites and where.
  Future<InvitePreview> previewInvite(String token) async =>
      InvitePreview.fromServer(
        await _post('invites/preview', {'token': token}, authorized: false),
      );

  Future<SharedKitSnapshot> acceptInvite(String token) async =>
      SharedKitSnapshot.fromServer(
        await _post('invites/accept', {'token': token}),
      );

  Future<void> declineInvite(String token) =>
      _post('invites/decline', {'token': token}, authorized: false);

  // ---- Photos of packages ----

  Future<void> uploadPhoto(String id, List<int> bytes) => _post(
    'photos/upload',
    {'id': id, 'contentType': photoType(bytes), 'data': base64Encode(bytes)},
  );

  /// PNG and WebP by their signatures; everything else is sent as JPEG.
  static String photoType(List<int> bytes) {
    if (bytes.length > 4 && bytes[0] == 0x89 && bytes[1] == 0x50) {
      return 'image/png';
    }
    if (bytes.length > 12 &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  /// `null` — the server has no such photo or it is not shared with us.
  Future<List<int>?> downloadPhoto(String id) async {
    try {
      final body = await _post('photos/get', {'id': id});
      return base64Decode(body['data']! as String);
    } on AccountApiException catch (error) {
      if (error.code == 'photo_not_found') return null;
      rethrow;
    }
  }

  Future<void> deletePhoto(String id) => _post('photos/delete', {'id': id});

  /// Forgets the session without asking the server (it is already gone).
  Future<void> forgetSession() => sessions.clear();

  Future<Map<String, Object?>> _get(String path) async {
    final stored = await sessions.read();
    return _send(
      () => client.get(baseUri.resolve(path), headers: _headers(stored)),
    );
  }

  Future<Map<String, Object?>> leaflet(Map<String, Object?> product) =>
      _post('account/leaflet', product);

  Future<Map<String, Object?>> _post(
    String path,
    Map<String, Object?> body, {
    bool authorized = true,
  }) async {
    if (!authorized) return _postOnce(path, body, null);
    var stored = await sessions.read();
    if (cookieSession && stored == null) {
      await _renewCsrf();
      stored = await sessions.read();
    }
    try {
      return await _postOnce(path, body, stored);
    } on AccountApiException catch (error) {
      if (!cookieSession || error.code != 'csrf_failed') rethrow;
      // Another tab of the app renewed the token.
      await _renewCsrf();
      return _postOnce(path, body, await sessions.read());
    }
  }

  Future<void>? _renewing;

  /// A browser page after a reload has the session cookie but no CSRF
  /// token. Every new token cancels the previous one, so one at a time.
  Future<void> _renewCsrf() => _renewing ??= () async {
    try {
      final body = await _get('account/csrf');
      await sessions.write(StoredSession(csrf: body['csrfToken'] as String));
    } finally {
      _renewing = null;
    }
  }();

  Future<Map<String, Object?>> _postOnce(
    String path,
    Map<String, Object?> body,
    StoredSession? stored,
  ) {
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
      requestTimeout: path == 'account/leaflet'
          ? const Duration(seconds: 55)
          : null,
    );
  }

  Map<String, String> _headers(StoredSession? stored) => {
    'Accept': 'application/json',
    if (stored?.token case final token?) 'Authorization': 'Bearer $token',
  };

  Future<Map<String, Object?>> _send(
    Future<http.Response> Function() request, {
    Duration? requestTimeout,
  }) async {
    final http.Response response;
    try {
      response = await request().timeout(requestTimeout ?? timeout);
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
