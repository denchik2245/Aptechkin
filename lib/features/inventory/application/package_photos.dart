import 'dart:async';
import 'dart:typed_data';

import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/data/package_photo_store.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The bytes of a package's own photo: from this device, otherwise from
/// the server (a photo taken on another phone or by another member of a
/// shared kit), kept on the device after the first download.
final packagePhotoProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>((ref, id) async {
      final store = ref.watch(packagePhotoStoreProvider);
      final cloud = ref.watch(
        accountProvider.select(
          (value) => value.asData?.value.account?.cloudEnabled == true,
        ),
      );
      final api = ref.read(accountApiProvider);
      final local = await store.read(id);
      if (local != null) {
        ref.keepAlive();
        return local;
      }
      if (!cloud || api == null) return null;
      Uint8List? data;
      try {
        final bytes = await api.downloadPhoto(id);
        if (bytes != null) data = Uint8List.fromList(bytes);
      } on AccountApiException {
        // No network: the placeholder for now.
      }
      if (!ref.mounted) return data;
      if (data == null) {
        // The other device may still be sending it.
        final retry = Timer(const Duration(minutes: 1), ref.invalidateSelf);
        ref.onDispose(retry.cancel);
        return null;
      }
      await store.write(id, data);
      if (ref.mounted) ref.keepAlive();
      return data;
    });

/// Photo ids of the packages that live in the cloud: the account's kits
/// and the shared ones. Only these go to the server.
Set<String> cloudPhotoIds(AppState state, String accountId) {
  final kits = {
    for (final kit in state.pharmacies)
      if (kit.ownerAccountId == accountId || kit.inSharedCloud) kit.id,
  };
  return {
    for (final item in state.medicines)
      if (kits.contains(item.pharmacyId)) ?item.photoId,
  };
}

final photoSyncProvider = NotifierProvider<PhotoSyncController, void>(
  PhotoSyncController.new,
);

/// Sends the own photos of cloud packages to the server, once each, and
/// deletes there the photos the person deleted. Photos of removed packages
/// the server deletes itself (`collect_photos` in `server/kits.py`).
class PhotoSyncController extends Notifier<void> {
  static const uploadedKey = 'aptechka_photo_uploaded_v1';
  static const deletedKey = 'aptechka_photo_deleted_v1';

  Timer? _timer;
  bool _running = false;
  bool _again = false;
  bool _cleaned = false;

  @override
  void build() {
    final known = ref.watch(accountProvider.select((value) => value.hasValue));
    final cloudId = ref.watch(
      accountProvider.select((value) {
        final account = value.asData?.value.account;
        return account?.cloudEnabled == true ? account!.id : null;
      }),
    );
    ref.onDispose(() => _timer?.cancel());
    if (!known) return;
    if (!_cleaned) {
      _cleaned = true;
      unawaited(cleanUp());
    }
    if (cloudId == null) {
      // Signed out or the consent is revoked: the server may have deleted
      // the photos, so the next account sends them again.
      unawaited(_forgetAll());
      return;
    }
    ref.listen(appControllerProvider, (_, next) {
      if (!next.hasValue) return;
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 2), run);
    });
    scheduleMicrotask(run);
  }

  /// Deletes from this device the photos no package shows: on start (until
  /// then «Отменить» may bring a removed package back) and when kits leave
  /// the phone — a closed access, signing out.
  Future<void> cleanUp() async {
    final app = await ref.read(appControllerProvider.future);
    final shown = {for (final item in app.medicines) ?item.photoId};
    final store = ref.read(packagePhotoStoreProvider);
    for (final id in (await store.ids()).difference(shown)) {
      await store.delete(id);
      if (ref.mounted) ref.invalidate(packagePhotoProvider(id));
    }
  }

  Future<void> _forgetAll() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(uploadedKey);
    await preferences.remove(deletedKey);
  }

  /// The photo was deleted or replaced: it goes from this device at once
  /// and from the server on the next run. A photo another package still
  /// shows stays.
  Future<void> forget(String id) async {
    final app = ref.read(appControllerProvider).asData?.value;
    if (app != null && app.medicines.any((item) => item.photoId == id)) return;
    await ref.read(packagePhotoStoreProvider).delete(id);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(deletedKey, [
      ...?preferences.getStringList(deletedKey),
      id,
    ]);
    if (!ref.mounted) return;
    ref.invalidate(packagePhotoProvider(id));
    unawaited(run());
  }

  Future<void> run() async {
    if (!ref.mounted) return;
    final account = ref.read(accountProvider).asData?.value.account;
    final api = ref.read(accountApiProvider);
    final app = ref.read(appControllerProvider).asData?.value;
    if (account == null || !account.cloudEnabled || api == null) return;
    if (app == null) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      final store = ref.read(packagePhotoStoreProvider);
      final preferences = await SharedPreferences.getInstance();
      for (final id in preferences.getStringList(deletedKey) ?? const []) {
        await api.deletePhoto(id);
        // Read again: another photo may have been deleted meanwhile.
        await preferences.setStringList(deletedKey, [
          for (final other in preferences.getStringList(deletedKey) ?? const [])
            if (other != id) other,
        ]);
      }
      final uploaded = {...?preferences.getStringList(uploadedKey)};
      for (final id in cloudPhotoIds(app, account.id).difference(uploaded)) {
        final bytes = await store.read(id);
        // Taken on another device: that device sends it.
        if (bytes == null) continue;
        try {
          await api.uploadPhoto(id, bytes);
        } on AccountApiException catch (error) {
          // Another member's photo, or one the server will never take.
          if (!const {400, 409, 413}.contains(error.status)) rethrow;
        }
        uploaded.add(id);
        await preferences.setStringList(uploadedKey, uploaded.toList());
      }
    } on AccountApiException {
      // No network or no session: the next change or start tries again.
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        unawaited(run());
      }
    }
  }
}
