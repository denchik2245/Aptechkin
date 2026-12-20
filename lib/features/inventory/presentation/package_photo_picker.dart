import 'package:aptechka/core/ui/action_group.dart';
import 'package:aptechka/core/ui/app_alert.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/application/package_photos.dart';
import 'package:aptechka/features/inventory/data/package_photo_store.dart';
import 'package:aptechka/features/inventory/domain/photo_metadata.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

/// Takes or chooses a picture. A provider, so tests answer without the
/// camera. At most 1600 px on the long side, JPEG 82 %: about 150–400 KB,
/// enough to read the box and under the server's limit of 1.5 MB.
final photoSourceProvider = Provider<Future<Uint8List?> Function(ImageSource)>(
  (ref) => (source) async {
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 82,
      requestFullMetadata: false,
    );
    return file?.readAsBytes();
  },
);

/// What the person chose in [pickPackagePhoto].
sealed class PhotoPick {
  const PhotoPick();
}

class PhotoTaken extends PhotoPick {
  const PhotoTaken(this.bytes);
  final Uint8List bytes;
}

class PhotoRemoved extends PhotoPick {
  const PhotoRemoved();
}

class PhotoSkipped extends PhotoPick {
  const PhotoSkipped();
}

enum _Choice { camera, gallery, remove, skip }

/// A dismissed sheet returns to the completed form. Only an explicit skip
/// commits without a picture.
Future<PhotoPick?> finalPackagePhoto(
  BuildContext context,
  WidgetRef ref,
  String name,
) => pickPackagePhoto(context, ref, finalStepName: name);

/// «Фото упаковки» (not drawn): «Сфотографировать», «Выбрать из галереи»
/// and, with [canRemove], «Удалить фото». `null` — nothing chosen or the
/// picture did not open (a toast says so).
Future<PhotoPick?> pickPackagePhoto(
  BuildContext context,
  WidgetRef ref, {
  bool canRemove = false,
  String? finalStepName,
}) async {
  final choice = await showAppSheet<_Choice>(
    context: context,
    title: 'Фото упаковки',
    subtitle: finalStepName,
    builder: (sheetContext) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ActionGroup(
          children: [
            ActionRow(
              title: 'Сфотографировать',
              onTap: () => Navigator.pop(sheetContext, _Choice.camera),
            ),
            ActionRow(
              title: 'Выбрать из галереи',
              onTap: () => Navigator.pop(sheetContext, _Choice.gallery),
            ),
          ],
        ),
        if (finalStepName != null) ...[
          const SizedBox(height: 12),
          AppButton.secondary(
            label: 'Пропустить',
            onPressed: () => Navigator.pop(sheetContext, _Choice.skip),
          ),
        ],
        if (canRemove) ...[
          const SizedBox(height: 12),
          ActionGroup(
            children: [
              ActionRow(
                title: 'Удалить фото',
                destructive: true,
                onTap: () => Navigator.pop(sheetContext, _Choice.remove),
              ),
            ],
          ),
        ],
      ],
    ),
  );
  if (choice == null || !context.mounted) return null;
  if (choice == _Choice.skip) return const PhotoSkipped();
  if (choice == _Choice.remove) return const PhotoRemoved();
  final camera = choice == _Choice.camera;
  try {
    final bytes = await ref.read(photoSourceProvider)(
      camera ? ImageSource.camera : ImageSource.gallery,
    );
    if (bytes == null || bytes.isEmpty) return null;
    return PhotoTaken(withoutPhotoMetadata(bytes));
  } on FormatException {
    if (context.mounted) {
      showAppToast(context, 'Это фото не подходит. Выберите другое');
    }
    return null;
  } catch (_) {
    if (context.mounted) {
      showAppToast(
        context,
        camera
            ? 'Не удалось открыть камеру. Проверьте доступ в настройках'
            : 'Не удалось открыть фото',
      );
    }
    return null;
  }
}

/// Keeps [bytes] on the device; returns the new photo id.
Future<String> storePackagePhoto(WidgetRef ref, Uint8List bytes) async {
  final id = const Uuid().v4();
  await ref.read(packagePhotoStoreProvider).write(id, bytes);
  return id;
}

/// «Добавить фото» / «Заменить» on a saved package; `true` when changed.
Future<bool> changePackagePhoto(
  BuildContext context,
  WidgetRef ref,
  Medicine package,
) async {
  // The card may be rebuilt while the camera is open: take them now.
  final controller = ref.read(appControllerProvider.notifier);
  final sync = ref.read(photoSyncProvider.notifier);
  final pick = await pickPackagePhoto(context, ref);
  if (pick is! PhotoTaken || !context.mounted) return false;
  final id = await storePackagePhoto(ref, pick.bytes);
  await controller.setPackagePhoto(package.id, id);
  final old = package.photoId;
  if (old != null) await sync.forget(old);
  return true;
}

/// «Удалить» in the photo viewer: «Удалить фото?» (not drawn), then back to
/// the catalog photo or the placeholder. `true` when deleted.
Future<bool> deletePackagePhoto(
  BuildContext context,
  WidgetRef ref,
  Medicine package, {
  bool shared = false,
}) async {
  final id = package.photoId;
  if (id == null) return false;
  final controller = ref.read(appControllerProvider.notifier);
  final sync = ref.read(photoSyncProvider.notifier);
  final confirmed = await showAppAlert(
    context: context,
    title: 'Удалить фото?',
    message: shared
        ? 'Оно пропадёт у всех участников аптечки. Вернуть его будет нельзя.'
        : 'Вернуть его будет нельзя.',
    confirmLabel: 'Удалить',
  );
  if (!confirmed) return false;
  await controller.setPackagePhoto(package.id, null);
  await sync.forget(id);
  return true;
}
