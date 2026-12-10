import 'dart:io';
import 'dart:typed_data';

import 'package:aptechka/features/inventory/data/package_photo_store.dart';
import 'package:path_provider/path_provider.dart';

/// Widget tests run on the developer's computer: nothing on its disk.
PackagePhotoStore createPhotoStore() =>
    Platform.environment.containsKey('FLUTTER_TEST')
    ? PackagePhotoStore.memory()
    : _FileStore();

/// `<app support folder>/photos/<id>.jpg`.
class _FileStore implements PackagePhotoStore {
  Directory? _folder;

  Future<Directory> _open() async {
    final folder = _folder ??= Directory(
      '${(await getApplicationSupportDirectory()).path}/photos',
    );
    return folder.create(recursive: true);
  }

  Future<File> _file(String id) async {
    if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(id)) {
      throw ArgumentError.value(id, 'id');
    }
    return File('${(await _open()).path}/$id.jpg');
  }

  @override
  Future<Set<String>> ids() async => {
    await for (final file in (await _open()).list())
      file.uri.pathSegments.last.replaceFirst('.jpg', ''),
  };

  @override
  Future<Uint8List?> read(String id) async {
    final file = await _file(id);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> write(String id, Uint8List bytes) async {
    await (await _file(id)).writeAsBytes(bytes, flush: true);
  }

  @override
  Future<void> delete(String id) async {
    final file = await _file(id);
    if (await file.exists()) await file.delete();
  }
}
