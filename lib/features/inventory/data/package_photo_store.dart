import 'dart:typed_data';

import 'package:aptechka/features/inventory/data/package_photo_store_io.dart'
    if (dart.library.js_interop) 'package:aptechka/features/inventory/data/package_photo_store_web.dart'
    as platform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The packages' own photos on this device, by `Medicine.photoId`: files
/// in the app's folder on Android, IndexedDB in the browser (localStorage
/// holds only 5 MB). Where neither works (tests, a private window) photos
/// live in memory until the app closes.
abstract class PackagePhotoStore {
  Future<Uint8List?> read(String id);
  Future<void> write(String id, Uint8List bytes);
  Future<void> delete(String id);

  /// Every photo on the device.
  Future<Set<String>> ids();

  factory PackagePhotoStore.platform() =>
      _Fallback(platform.createPhotoStore());

  factory PackagePhotoStore.memory() = MemoryPhotoStore;
}

final packagePhotoStoreProvider = Provider<PackagePhotoStore>(
  (ref) => PackagePhotoStore.platform(),
);

class MemoryPhotoStore implements PackagePhotoStore {
  final _photos = <String, Uint8List>{};

  @override
  Future<Uint8List?> read(String id) async => _photos[id];

  @override
  Future<void> write(String id, Uint8List bytes) async => _photos[id] = bytes;

  @override
  Future<void> delete(String id) async => _photos.remove(id);

  @override
  Future<Set<String>> ids() async => {..._photos.keys};
}

/// The platform store; after its first failure — memory.
class _Fallback implements PackagePhotoStore {
  _Fallback(this._store);

  PackagePhotoStore? _store;
  final _memory = MemoryPhotoStore();

  Future<T> _try<T>(
    Future<T> Function(PackagePhotoStore store) action,
    Future<T> Function() fallback,
  ) async {
    final store = _store;
    if (store != null) {
      try {
        return await action(store);
      } catch (_) {
        _store = null;
      }
    }
    return fallback();
  }

  @override
  Future<Uint8List?> read(String id) async =>
      await _memory.read(id) ??
      await _try((store) => store.read(id), () async => null);

  @override
  Future<void> write(String id, Uint8List bytes) async {
    await _memory.write(id, bytes);
    await _try((store) => store.write(id, bytes), () async {});
  }

  @override
  Future<void> delete(String id) async {
    await _memory.delete(id);
    await _try((store) => store.delete(id), () async {});
  }

  @override
  Future<Set<String>> ids() async => {
    ...await _memory.ids(),
    ...await _try((store) => store.ids(), () async => const <String>{}),
  };
}
