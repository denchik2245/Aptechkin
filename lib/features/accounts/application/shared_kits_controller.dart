import 'dart:async';
import 'dart:convert';

import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/data/account_api.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:aptechka/features/accounts/domain/shared_kit.dart';
import 'package:aptechka/features/accounts/domain/shared_kit_sync.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/application/package_photos.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

final sharedKitsProvider =
    NotifierProvider<SharedKitsController, SharedKitsState>(
      SharedKitsController.new,
    );

/// A kit its owner no longer shares («Доступ к аптечке закрыт», 837:9717).
class ClosedKit {
  const ClosedKit({
    required this.id,
    required this.name,
    required this.ownerName,
  });

  final String id;
  final String name;
  final String ownerName;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'ownerName': ownerName,
  };

  factory ClosedKit.fromJson(Map<String, Object?> json) => ClosedKit(
    id: json['id']! as String,
    name: json['name']! as String,
    ownerName: json['ownerName']! as String,
  );
}

class SharedKitsState {
  const SharedKitsState({
    this.accountId,
    this.kits = const {},
    this.closed = const [],
    this.pending = const {},
    this.leaving = const {},
    this.syncedAt,
    this.offline = false,
  });

  /// Whose kits these are; `null` — nobody has signed in.
  final String? accountId;

  /// By kit id. `data` is the copy this phone and the server had in common
  /// last: what [mergeSharedKit] compares both sides against.
  final Map<String, SharedKitSnapshot> kits;

  /// Not yet shown to the person.
  final List<ClosedKit> closed;

  /// Kits with changes the server does not have yet.
  final Set<String> pending;

  /// Kits deleted or left here, with the moment: the server hears about it
  /// once «Отменить» is gone.
  final Map<String, DateTime> leaving;

  /// When the server last answered («показываем данные на 14:20»).
  final DateTime? syncedAt;

  /// The last attempt found no connection.
  final bool offline;

  /// The offline change waits: «Отправим участникам, когда появится связь».
  bool get waitsForNetwork => offline && pending.isNotEmpty;

  SharedKitsState copyWith({
    Map<String, SharedKitSnapshot>? kits,
    List<ClosedKit>? closed,
    Set<String>? pending,
    Map<String, DateTime>? leaving,
    DateTime? syncedAt,
    bool? offline,
  }) => SharedKitsState(
    accountId: accountId,
    kits: kits ?? this.kits,
    closed: closed ?? this.closed,
    pending: pending ?? this.pending,
    leaving: leaving ?? this.leaving,
    syncedAt: syncedAt ?? this.syncedAt,
    offline: offline ?? this.offline,
  );

  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'kits': [for (final kit in kits.values) kit.toJson()],
    'closed': [for (final kit in closed) kit.toJson()],
    'leaving': {
      for (final MapEntry(:key, :value) in leaving.entries)
        key: value.toIso8601String(),
    },
    'syncedAt': syncedAt?.toIso8601String(),
  };

  factory SharedKitsState.fromJson(Map<String, Object?> json) {
    Iterable<Map<String, Object?>> list(String key) => [
      for (final item in (json[key] as List? ?? const []))
        Map<String, Object?>.from(item as Map),
    ];
    return SharedKitsState(
      accountId: json['accountId'] as String?,
      kits: {
        for (final item in list('kits').map(SharedKitSnapshot.fromServer))
          item.id: item,
      },
      closed: list('closed').map(ClosedKit.fromJson).toList(),
      leaving: {
        for (final MapEntry(:key, :value)
            in (json['leaving'] as Map? ?? const {}).entries)
          key as String: DateTime.parse(value as String),
      },
      syncedAt: DateTime.tryParse(json['syncedAt'] as String? ?? ''),
    );
  }
}

/// Keeps the shared kits the same for everyone («Общий доступ», 825:4882):
/// asks the server on start, when the app comes back, every [pollEvery]
/// while it is open, and a moment after a change here.
class SharedKitsController extends Notifier<SharedKitsState> {
  static const storageKey = 'aptechka_shared_kits_v1';
  static const debounce = Duration(seconds: 2);
  static const pollEvery = Duration(seconds: 30);

  /// Longer than the toast with «Отменить» (8 s).
  static const undoWindow = Duration(seconds: 10);

  Timer? _timer;
  Timer? _poll;
  Timer? _leaveTimer;

  /// One operation at a time: an answer asked before an invitation was
  /// accepted must not be applied after it.
  Future<void> _queue = Future.value();
  bool _syncQueued = false;

  @override
  SharedKitsState build() {
    final cloudId = ref.watch(
      accountProvider.select((value) {
        final account = value.asData?.value.account;
        return account?.cloudEnabled == true ? account!.id : null;
      }),
    );
    ref.onDispose(() {
      _timer?.cancel();
      _poll?.cancel();
      _leaveTimer?.cancel();
    });
    if (cloudId == null) return const SharedKitsState();
    ref.listen(appControllerProvider, (_, next) {
      if (next.hasValue) _changed(next.requireValue);
    });
    unawaited(_serial(() => _open(cloudId)));
    unawaited(sync());
    return SharedKitsState(accountId: cloudId);
  }

  AccountApi get _api =>
      ref.read(accountApiProvider) ??
      (throw const AccountApiException.network());

  AppController get _app => ref.read(appControllerProvider.notifier);

  CloudAccount? get _account {
    final account = ref.read(accountProvider).asData?.value.account;
    return account?.cloudEnabled == true ? account : null;
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// What this phone knew before it was closed.
  Future<void> _open(String accountId) async {
    final stored = await _read();
    await ref.read(appControllerProvider.future);
    if (!ref.mounted || state.accountId != accountId || stored == null) return;
    if (stored.accountId != accountId) {
      // Another person signed in: the previous one's kits are on the server.
      await _removeFromPhone(stored.kits.values, keepOwn: false);
      return;
    }
    state = stored;
    _changed(ref.read(appControllerProvider).requireValue);
  }

  static Future<SharedKitsState?> _read() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(storageKey);
    if (raw == null) return null;
    try {
      return SharedKitsState.fromJson(
        Map<String, Object?>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _set(SharedKitsState next) async {
    state = next;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(storageKey, jsonEncode(next.toJson()));
  }

  Set<String> _pendingIn(AppState app, Map<String, SharedKitSnapshot> kits) => {
    for (final kit in kits.values)
      if (kit.role.canEdit)
        if (sharedKitPart(app, kit.id) case final local?)
          if (!sameSharedKit(local, normalSharedKit(kit.data))) kit.id,
  };

  void _changed(AppState app) {
    if (state.kits.isEmpty) return;
    final pending = _pendingIn(app, state.kits);
    // «Отменить» brought the kit back.
    final leaving = {
      for (final MapEntry(:key, :value) in state.leaving.entries)
        if (app.kitById(key) == null) key: value,
    };
    if (leaving.length != state.leaving.length) {
      unawaited(_set(state.copyWith(leaving: leaving, pending: pending)));
    } else if (pending.length != state.pending.length ||
        !pending.containsAll(state.pending)) {
      state = state.copyWith(pending: pending);
    }
    if (pending.isEmpty) return;
    _timer?.cancel();
    _timer = Timer(debounce, sync);
  }

  void _schedulePoll() {
    _poll?.cancel();
    _poll = null;
    if (state.kits.isEmpty) return;
    _poll = Timer.periodic(pollEvery, (_) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle == null || lifecycle == AppLifecycleState.resumed) sync();
    });
  }

  /// Brings the phone and the server to the same shared kits. Safe to call
  /// any time; never throws.
  Future<void> sync() {
    if (_syncQueued) return Future.value();
    _syncQueued = true;
    return _serial(() async {
      _syncQueued = false;
      if (!ref.mounted || _account == null) return;
      try {
        await _syncNow();
      } on AccountApiException catch (error) {
        if (!ref.mounted) return;
        if (error.sessionLost) {
          await ref.read(accountProvider.notifier).refresh();
        } else {
          state = state.copyWith(offline: error.isNetwork);
        }
      }
      if (ref.mounted) _schedulePoll();
    });
  }

  Future<void> _syncNow() async {
    final api = _api;
    final accountId = state.accountId;
    await ref.read(appControllerProvider.future);
    await _leaveDue(api);
    for (var attempt = 0; attempt < 4; attempt++) {
      final remote = await api.loadSharedKits();
      if (!ref.mounted || state.accountId != accountId) return;
      final toSave = await _apply(remote);
      if (toSave.isEmpty) return;
      for (final MapEntry(key: kit, value: document) in toSave.entries) {
        try {
          final revision = await api.saveSharedKit(
            kit.id,
            kit.revision,
            document,
          );
          if (!ref.mounted || state.accountId != accountId) return;
          await _set(
            state.copyWith(
              kits: {
                ...state.kits,
                kit.id: kit.copyWith(revision: revision, data: document),
              },
            ),
          );
        } on AccountApiException catch (error) {
          // Someone saved in between, took the right to edit or closed the
          // access: the next round sees it.
          if (error.code != 'not_allowed' &&
              error.status != 404 &&
              error.status != 409) {
            rethrow;
          }
        }
      }
    }
  }

  /// Puts the server's kits on the phone, merged with what changed here.
  /// Returns the documents the server has to get. No waiting between
  /// reading the app's state and replacing it.
  Future<Map<SharedKitSnapshot, SharedKitDocument>> _apply(
    List<SharedKitSnapshot> remote,
  ) async {
    final before = ref.read(appControllerProvider).requireValue;
    var app = before;
    final kits = <String, SharedKitSnapshot>{};
    final toSave = <SharedKitSnapshot, SharedKitDocument>{};
    for (final kit in remote) {
      final theirs = normalSharedKit(kit.data);
      final base = state.kits[kit.id];
      if (state.leaving.containsKey(kit.id)) {
        kits[kit.id] = kit;
        continue;
      }
      final mine = sharedKitPart(app, kit.id);
      final target = base == null || mine == null || !kit.role.canEdit
          ? theirs
          : mergeSharedKit(normalSharedKit(base.data), mine, theirs);
      app = withSharedKit(app, kit, target);
      if (!sameSharedKit(target, theirs)) {
        toSave[kit] = target;
        // Until it is saved, the common copy is the one just received.
      }
      kits[kit.id] = kit;
    }
    final closed = [...state.closed];
    var gone = false;
    for (final kit in state.kits.values) {
      if (kits.containsKey(kit.id)) continue;
      final local = app.kitById(kit.id);
      if (local == null) continue;
      if (kit.role != KitRole.owner) {
        closed.add(
          ClosedKit(
            id: kit.id,
            name: local.name,
            ownerName: personName(kit.owner),
          ),
        );
      }
      app = app.deleteKit(kit.id);
      gone = true;
    }
    final next = state.copyWith(
      kits: kits,
      closed: closed,
      pending: {for (final kit in toSave.keys) kit.id},
      syncedAt: DateTime.now(),
      offline: false,
    );
    // The common copies first: the change below is compared with them.
    state = next;
    if (jsonEncode(app.toJson()) != jsonEncode(before.toJson())) {
      await _app.restoreSnapshot(app);
    }
    await _set(state);
    // The photos of a closed kit leave the phone with it.
    if (gone) unawaited(ref.read(photoSyncProvider.notifier).cleanUp());
    return toSave;
  }

  /// Tells the server about the kits deleted or left here, once «Отменить»
  /// is gone.
  Future<void> _leaveDue(AccountApi api) async {
    final now = DateTime.now();
    for (final MapEntry(key: id, value: at) in state.leaving.entries.toList()) {
      if (now.difference(at) < undoWindow) continue;
      final kit = state.kits[id];
      if (kit != null) {
        try {
          await (kit.role == KitRole.owner
              ? api.deleteSharedKit(id)
              : api.leaveSharedKit(id));
        } on AccountApiException catch (error) {
          if (error.status != 404) rethrow;
        }
      }
      if (!ref.mounted) return;
      await _set(
        state.copyWith(
          kits: {...state.kits}..remove(id),
          leaving: {...state.leaving}..remove(id),
        ),
      );
    }
  }

  /// The kit was deleted («Удалить аптечку») or left («Выйти из аптечки»)
  /// on this phone. Call before the change itself.
  Future<void> markLeaving(String kitId) async {
    if (!state.kits.containsKey(kitId)) return;
    await _set(
      state.copyWith(leaving: {...state.leaving, kitId: DateTime.now()}),
    );
    _leaveTimer?.cancel();
    _leaveTimer = Timer(undoWindow + const Duration(seconds: 1), sync);
  }

  /// «Понятно» on «Доступ к аптечке закрыт».
  Future<void> dismissClosed(String kitId) => _set(
    state.copyWith(
      closed: [
        for (final kit in state.closed)
          if (kit.id != kitId) kit,
      ],
    ),
  );

  /// «Отправить приглашение»: the kit becomes a shared one (the first time)
  /// and the server makes a link. The kit may get a new id — see
  /// [rekeyKit]. Throws [AccountApiException].
  Future<({String kitId, KitInvite invite})> invite(
    String kitId,
    KitRole role,
  ) => _serial(() async {
    final account = _account;
    if (account == null) {
      throw const AccountApiException('health_data_processing_not_enabled');
    }
    final app = await ref.read(appControllerProvider.future);
    var id = kitId;
    if (!state.kits.containsKey(id)) {
      if (!canShareId(id)) {
        id = const Uuid().v4();
        await _app.restoreSnapshot(rekeyKit(app, kitId, id));
      }
      final document = sharedKitPart(
        ref.read(appControllerProvider).requireValue,
        id,
      );
      if (document == null) throw const AccountApiException('kit_not_found');
      final shared = await _api.shareKit(id, document);
      _store(shared);
      // Changes made meanwhile stay: only the kit becomes shared.
      final latest = ref.read(appControllerProvider).requireValue;
      await _app.restoreSnapshot(
        withSharedKit(latest, shared, sharedKitPart(latest, id) ?? document),
      );
      await _set(state);
    }
    final invite = await _api.invite(id, role);
    await _refresh();
    return (kitId: id, invite: invite);
  });

  void _store(SharedKitSnapshot kit) =>
      state = state.copyWith(kits: {...state.kits, kit.id: kit});

  /// People and invitations after a change the server already made.
  Future<void> _refresh() async {
    try {
      await _apply(await _api.loadSharedKits());
      _changed(ref.read(appControllerProvider).requireValue);
    } on AccountApiException {
      // The change is made; the next sync shows it.
    }
    _schedulePoll();
  }

  Future<void> _manage(Future<void> Function() action) => _serial(() async {
    await action();
    await _refresh();
  });

  Future<void> revokeInvite(String kitId, String inviteId) =>
      _manage(() => _api.revokeInvite(kitId, inviteId));

  Future<void> setRole(String kitId, String personId, KitRole role) =>
      _manage(() => _api.setMemberRole(kitId, personId, role));

  /// «Закрыть доступ».
  Future<void> removeMember(String kitId, String personId) =>
      _manage(() => _api.removeMember(kitId, personId));

  /// «Принять»: the kit appears on the phone and opens. Returns its id.
  Future<String> accept(String token) => _serial(() async {
    final kit = await _api.acceptInvite(token);
    final app = await ref.read(appControllerProvider.future);
    _store(kit);
    final joined = withSharedKit(app, kit, normalSharedKit(kit.data));
    await _app.restoreSnapshot(joined.copyWith(selectedPharmacyId: kit.id));
    await _set(state.copyWith(syncedAt: DateTime.now(), offline: false));
    _schedulePoll();
    return kit.id;
  });

  /// After signing out the shared kits leave the phone. After deleting the
  /// account or revoking the consent the person's own ones stay as private
  /// ([keepOwn]), other people's leave.
  Future<void> leavePhone({required bool keepOwn}) => _serial(() async {
    final stored = await _read();
    if (stored != null) {
      await _removeFromPhone(stored.kits.values, keepOwn: keepOwn);
    }
  });

  Future<void> _removeFromPhone(
    Iterable<SharedKitSnapshot> kits, {
    required bool keepOwn,
  }) async {
    var app = await ref.read(appControllerProvider.future);
    for (final kit in kits) {
      if (app.kitById(kit.id) == null) continue;
      app = keepOwn && kit.role == KitRole.owner
          ? releaseSharedKit(app, kit.id)
          : app.deleteKit(kit.id);
    }
    await _app.restoreSnapshot(app);
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(storageKey);
  }
}
