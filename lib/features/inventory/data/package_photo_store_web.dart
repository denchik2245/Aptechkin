import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:aptechka/features/inventory/data/package_photo_store.dart';
import 'package:web/web.dart' as web;

PackagePhotoStore createPhotoStore() => _IndexedDbStore();

/// IndexedDB `aptechkin-photos`, store `photos`: bytes by photo id.
class _IndexedDbStore implements PackagePhotoStore {
  static const _database = 'aptechkin-photos';
  static const _store = 'photos';

  Future<web.IDBDatabase>? _opening;

  Future<web.IDBDatabase> _open() => _opening ??= () {
    final completer = Completer<web.IDBDatabase>();
    final request = web.window.indexedDB.open(_database, 1);
    request.onupgradeneeded = ((web.Event _) {
      (request.result as web.IDBDatabase).createObjectStore(_store);
    }).toJS;
    request.onsuccess = ((web.Event _) {
      completer.complete(request.result as web.IDBDatabase);
    }).toJS;
    request.onerror = ((web.Event _) {
      _opening = null;
      completer.completeError(StateError('IndexedDB is unavailable'));
    }).toJS;
    return completer.future;
  }();

  Future<JSAny?> _run(
    web.IDBTransactionMode mode,
    web.IDBRequest Function(web.IDBObjectStore store) action,
  ) async {
    final database = await _open();
    final store = database.transaction(_store.toJS, mode).objectStore(_store);
    final request = action(store);
    final completer = Completer<JSAny?>();
    request.onsuccess = ((web.Event _) => completer.complete(
      request.result,
    )).toJS;
    request.onerror = ((web.Event _) => completer.completeError(
      StateError('IndexedDB request failed'),
    )).toJS;
    return completer.future;
  }

  @override
  Future<Uint8List?> read(String id) async {
    final result = await _run('readonly', (store) => store.get(id.toJS));
    if (result == null || result.isUndefinedOrNull) return null;
    return (result as JSUint8Array).toDart;
  }

  @override
  Future<void> write(String id, Uint8List bytes) async {
    await _run('readwrite', (store) => store.put(bytes.toJS, id.toJS));
  }

  @override
  Future<Set<String>> ids() async {
    final keys = await _run('readonly', (store) => store.getAllKeys());
    return {for (final key in (keys! as JSArray<JSString>).toDart) key.toDart};
  }

  @override
  Future<void> delete(String id) async {
    await _run('readwrite', (store) => store.delete(id.toJS));
  }
}
