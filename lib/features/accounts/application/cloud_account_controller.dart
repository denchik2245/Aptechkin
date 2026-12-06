import 'dart:async';
import 'dart:convert';

import 'package:aptechka/features/accounts/data/account_api.dart';
import 'package:aptechka/features/accounts/data/session_store.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Where the account server is. The web build asks its own origin
/// (`tools/serve_web.js` passes `/api` on); Android needs
/// `--dart-define=APTECHKIN_API=http://…:5180/api/`. `null` — this build
/// has no server, sign-in is unavailable.
final accountApiProvider = Provider<AccountApi?>((ref) {
  if (kIsWeb) {
    return AccountApi(
      client: http.Client(),
      baseUri: Uri.base.resolve('/api/'),
      sessions: MemorySessionStore(),
      cookieSession: true,
      device: 'Браузер',
    );
  }
  const configured = String.fromEnvironment('APTECHKIN_API');
  if (configured.isEmpty) return null;
  return AccountApi(
    client: http.Client(),
    baseUri: Uri.parse(configured.endsWith('/') ? configured : '$configured/'),
    sessions: SecureSessionStore(),
    cookieSession: false,
    device: switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iPhone',
      _ => 'Приложение',
    },
  );
});

final accountProvider = AsyncNotifierProvider<AccountController, AccountState>(
  AccountController.new,
);

/// The signed-in account. Kits stay on the device whatever happens here:
/// saving them to the account is a separate, explicit step.
class AccountController extends AsyncNotifier<AccountState> {
  static const cacheKey = 'aptechka_account_v1';

  late SharedPreferences _preferences;
  AccountApi? _api;

  @override
  Future<AccountState> build() async {
    _preferences = await SharedPreferences.getInstance();
    _api = ref.watch(accountApiProvider);
    final cached = _readCache();
    if (_api == null) return AccountState(account: cached, available: false);
    // Show the cached account at once; the server confirms it in background.
    unawaited(refresh());
    return AccountState(account: cached);
  }

  /// Asks the server who is signed in. Keeps the cached account when there
  /// is no answer.
  Future<void> refresh() async {
    final api = _api;
    if (api == null) return;
    try {
      final account = await api.me();
      await _store(account);
    } on AccountApiException {
      final cached = _readCache();
      state = AsyncData(AccountState(account: cached, offline: cached != null));
    }
  }

  Future<EmailChallenge> startEmail(String email) =>
      _requireApi().startEmail(email);

  /// Sends a code to the account's own address before a sensitive action.
  Future<EmailChallenge> startReauth() =>
      _requireApi().startEmail('', purpose: EmailPurpose.reauth);

  /// Sends a code that signs the current edition of the health-data
  /// consent (`web/legal/health-consent.html`).
  Future<EmailChallenge> startConsent() {
    final version = state.asData?.value.account?.consentVersion;
    if (version == null) {
      throw const AccountApiException('health_data_processing_not_enabled');
    }
    return _guardSession(
      () => _requireApi().startEmail(
        '',
        purpose: EmailPurpose.consent,
        consentVersion: version,
      ),
    );
  }

  /// Checks the code; after sign-in or signing the consent loads and caches
  /// the account (signing opens the cloud).
  Future<void> verify(EmailChallenge challenge, String code) async {
    final normalized = normalizeOneTimeCode(code);
    if (normalized == null) {
      throw const AccountApiException('invalid_or_expired_code');
    }
    final api = _requireApi();
    await api.verifyEmail(challenge, normalized);
    if (challenge.purpose != EmailPurpose.reauth) await _store(await api.me());
  }

  /// Revokes the health-data consent; the server deletes the account's
  /// copy of the kits. The kits stay on the phone — the caller releases
  /// them (`CloudSyncController.leave(keepKits: true)`).
  Future<void> revokeConsent() =>
      _guardSession(() async => _store(await _requireApi().revokeConsent()));

  Future<void> rename(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 40) {
      throw const AccountApiException('invalid_name');
    }
    await _guardSession(
      () async => _store(await _requireApi().rename(trimmed)),
    );
  }

  /// Signs out here even if the server cannot be reached (the session then
  /// expires on its own after 7 days without use).
  Future<void> signOut() async {
    try {
      await _requireApi().signOut();
    } on AccountApiException {
      // Already forgotten on the device by AccountApi.signOut.
    }
    await _store(null);
  }

  /// Throws `reauthentication_required` if the sign-in is older than ten
  /// minutes: [startReauth], [verify], then call again.
  Future<void> deleteAccount() => _guardSession(() async {
    await _requireApi().deleteAccount();
    await _store(null);
  });

  AccountApi _requireApi() =>
      _api ?? (throw const AccountApiException('network'));

  /// A lost session means the person is signed out: show that at once.
  Future<T> _guardSession<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AccountApiException catch (error) {
      if (error.sessionLost) {
        await _api?.forgetSession();
        await _store(null);
      }
      rethrow;
    }
  }

  CloudAccount? _readCache() {
    final raw = _preferences.getString(cacheKey);
    if (raw == null) return null;
    try {
      return CloudAccount.fromJson(
        Map<String, Object?>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _store(CloudAccount? account) async {
    if (account == null) {
      await _preferences.remove(cacheKey);
    } else {
      await _preferences.setString(cacheKey, jsonEncode(account.toJson()));
    }
    state = AsyncData(AccountState(account: account));
  }
}
