import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// «Открыть настройки» of «Нет доступа к камере · Android» (713:2225) and
/// of the notifications banner: the system settings of the app. The web
/// version has none — the browser keeps site permissions.
Future<void> openCameraSettings() async {
  if (kIsWeb) return;
  await openAppSettings();
}

/// Same screen for notifications.
Future<void> openNotificationSettings() => openCameraSettings();

/// The system request after «Включить уведомления» (685:1080). Without it
/// Android 13+ keeps notifications off, and «Настройки / Уведомления» shows
/// «Уведомления выключены на телефоне».
Future<void> requestNotificationPermission() async {
  if (kIsWeb) return;
  try {
    await Permission.notification.request();
  } catch (_) {
    // No plugin (tests, desktop).
  }
}
