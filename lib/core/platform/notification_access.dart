import 'package:aptechka/core/platform/push_bridge.dart';
import 'package:aptechka/core/platform/web_launch.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// Whether the phone lets the app's notifications through — the banners of
/// «Настройки / Уведомления» (1157:24166, 1900:29995).
enum NotificationAccess {
  allowed,

  /// Android: turned off for the app in the phone settings.
  blockedOnPhone,

  /// iPhone, web version in a Safari tab: web pushes come only to the app
  /// opened from the home screen.
  iphoneNotOnHomeScreen,

  /// Web version: the browser has not been asked yet («Включить
  /// уведомления» asks; an iPhone asks only after a tap).
  webNotAsked,

  /// Web version: the person refused; only the browser or iPhone settings
  /// can turn them on again.
  webDenied,

  /// Web version in a browser without Web Push.
  webUnsupported,
}

/// Read again on every watch after [ref.invalidate] — the settings screens
/// do it when the app comes back from the phone settings.
final notificationAccessProvider = FutureProvider<NotificationAccess>((
  ref,
) async {
  if (isIphoneSafariTab) return NotificationAccess.iphoneNotOnHomeScreen;
  if (kIsWeb) {
    return switch (pushPermission) {
      PushPermission.granted => NotificationAccess.allowed,
      PushPermission.notAsked => NotificationAccess.webNotAsked,
      PushPermission.denied => NotificationAccess.webDenied,
      PushPermission.unsupported => NotificationAccess.webUnsupported,
    };
  }
  try {
    final status = await Permission.notification.status;
    return status.isDenied || status.isPermanentlyDenied || status.isRestricted
        ? NotificationAccess.blockedOnPhone
        : NotificationAccess.allowed;
  } catch (_) {
    // No plugin (tests, desktop): nothing to warn about.
    return NotificationAccess.allowed;
  }
});
