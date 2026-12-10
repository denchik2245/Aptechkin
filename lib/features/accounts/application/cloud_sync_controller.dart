import 'dart:async';
import 'dart:convert';

import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/application/shared_kits_controller.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:aptechka/features/accounts/domain/cloud_sync.dart';
import 'package:aptechka/features/accounts/domain/cloud_sync_status.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/application/package_photos.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final cloudSyncProvider = NotifierProvider<CloudSyncController, CloudSyncState>(
  CloudSyncController.new,
);

/// Keeps the account's kits (`Pharmacy.ownerAccountId`) the same on the
/// phone and on the server: after sign-in, on start and a moment after
/// every change. Both sides changed — [mergeCloud] against the last copy
/// this phone saw ([_Base]); the server refuses a save over a newer copy,
/// so nothing is overwritten unseen.
class CloudSyncController extends Notifier<CloudSyncState> {
  static const storageKey = 'aptechka_cloud_sync_v1';

  /// A change waits this long, so a burst of edits goes out once.
  static const debounce = Duration(seconds: 2);

  Timer? _timer;
  bool _running = false;
  bool _again = false;

  @override
  CloudSyncState build() {
    final account = ref.watch(
      accountProvider.select((value) => value.asData?.value.account),
    );
    ref.onDispose(() => _timer?.cancel());
    if (account == null || !account.cloudEnabled) return const CloudSyncState();
    ref.listen(appControllerProvider, (_, next) {
      if (next.hasValue) _changed(account.id, next.requireValue);
    });
    scheduleMicrotask(sync);
    return const CloudSyncState(phase: CloudSyncPhase.syncing);
  }

  CloudAccount? get _account {
    final account = ref.read(accountProvider).asData?.value.account;
    return account != null && account.cloudEnabled ? account : null;
  }

  /// Kits of the account, the shared ones included.
  static bool _hasKits(AppState app, String accountId) => app.pharmacies.any(
    (kit) => kit.ownerAccountId == accountId || kit.inSharedCloud,
  );

  void _changed(String accountId, AppState app) {
    final base = _readBase(accountId);
    final local = cloudPart(app, accountId);
    final pending = !sameCloud(local, base?.data);
    final hasKits = _hasKits(app, accountId);
    if (pending != state.pending || hasKits != state.hasKits) {
      state = state.copyWith(pending: pending, hasKits: hasKits);
    }
    // Edits made during a sync are picked up when it ends.
    if (!pending || _running) return;
    _timer?.cancel();
    _timer = Timer(debounce, sync);
  }

  /// Brings the phone and the account to the same kits. Safe to call any
  /// time; a call during a running one runs once more after it.
  Future<void> sync() async {
    final account = _account;
    final api = ref.read(accountApiProvider);
    if (account == null || api == null) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _timer?.cancel();
    _preferences ??= await SharedPreferences.getInstance();
    state = state.copyWith(phase: CloudSyncPhase.syncing);
    try {
      for (var attempt = 0; ; attempt++) {
        final remote = await api.loadCloud();
        final controller = ref.read(appControllerProvider.notifier);
        final app = await ref.read(appControllerProvider.future);
        final base = _readBase(account.id);
        final local = cloudPart(app, account.id);
        final target = remote.revision == (base?.revision ?? 0)
            ? local
            : mergeCloud(base?.data, local, remote.data ?? emptyCloudDocument());
        if (!sameCloud(target, local)) {
          final latest = ref.read(appControllerProvider).requireValue;
          await controller.restoreSnapshot(
            withCloudPart(latest, target, account.id),
          );
        }
        var revision = remote.revision;
        if (!sameCloud(target, remote.data)) {
          try {
            revision = (await api.saveCloud(remote.revision, target)).revision;
          } on AccountApiException catch (error) {
            // Another device saved in between: merge its copy and retry.
            if (error.code == 'revision_conflict' && attempt < 3) continue;
            rethrow;
          }
        }
        final now = DateTime.now();
        await _writeBase(_Base(account.id, revision, target, now));
        state = CloudSyncState(
          phase: CloudSyncPhase.saved,
          savedAt: now,
          hasKits: _hasKits(
            ref.read(appControllerProvider).requireValue,
            account.id,
          ),
        );
        break;
      }
    } on AccountApiException catch (error) {
      if (error.sessionLost) {
        await ref.read(accountProvider.notifier).refresh();
      }
      state = state.copyWith(
        phase: CloudSyncPhase.failed,
        offline: error.isNetwork,
      );
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        unawaited(sync());
      } else if (state.phase == CloudSyncPhase.saved) {
        // Edits made while saving.
        final app = ref.read(appControllerProvider).asData?.value;
        if (app != null) _changed(account.id, app);
      }
    }
  }

  /// «Сохранить N аптечки» (1160:24930): the kits become the account's and
  /// go to the server.
  Future<void> saveKits(Set<String> kitIds) async {
    final account = _account;
    if (account == null) return;
    final controller = ref.read(appControllerProvider.notifier);
    final app = await ref.read(appControllerProvider.future);
    await controller.restoreSnapshot(adoptKits(app, kitIds, account.id));
    await sync();
  }

  /// Before signing out: the account's kits leave the phone (they come
  /// back after signing in). After deleting the account they stay as the
  /// phone's own ([keepKits]).
  Future<void> leave(String accountId, {required bool keepKits}) async {
    _timer?.cancel();
    await ref
        .read(sharedKitsProvider.notifier)
        .leavePhone(keepOwn: keepKits);
    final controller = ref.read(appControllerProvider.notifier);
    final app = await ref.read(appControllerProvider.future);
    await controller.restoreSnapshot(
      keepKits
          ? releaseKits(app, accountId)
          : withoutCloudPart(app, accountId),
    );
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(storageKey);
    _cache = null;
    unawaited(ref.read(photoSyncProvider.notifier).cleanUp());
  }

  _Base? _cache;

  _Base? _readBase(String accountId) {
    final cached = _cache;
    if (cached != null && cached.accountId == accountId) return cached;
    final raw = _preferences?.getString(storageKey);
    if (raw == null) return null;
    try {
      final base = _Base.fromJson(
        Map<String, Object?>.from(jsonDecode(raw) as Map),
      );
      if (base.accountId != accountId) return null;
      return _cache = base;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeBase(_Base base) async {
    _cache = base;
    final preferences = _preferences ??= await SharedPreferences.getInstance();
    await preferences.setString(storageKey, jsonEncode(base.toJson()));
  }

  /// Loaded by [sync] before the first read, so [_readBase] is synchronous.
  SharedPreferences? _preferences;
}

/// The last copy of the account's kits this phone saw: what [mergeCloud]
/// compares both sides against.
class _Base {
  const _Base(this.accountId, this.revision, this.data, this.savedAt);

  final String accountId;
  final int revision;
  final CloudDocument data;
  final DateTime savedAt;

  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'revision': revision,
    'data': data,
    'savedAt': savedAt.toIso8601String(),
  };

  factory _Base.fromJson(Map<String, Object?> json) => _Base(
    json['accountId']! as String,
    json['revision']! as int,
    Map<String, Object?>.from(json['data']! as Map),
    DateTime.parse(json['savedAt']! as String),
  );
}
