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
