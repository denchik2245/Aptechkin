import 'package:aptechka/app/routes.dart';

/// Installed by the standalone web entry point before the router starts.
/// The normal application cannot switch to demo via a route or query string.
class DemoMode {
  const DemoMode({required this.restart, required this.openApp});

  static DemoMode? current;
  final void Function() restart;
  final void Function() openApp;

  bool allows(String path) =>
      ![
        AppRoutes.onboarding,
        AppRoutes.invitationRoot,
        AppRoutes.settingsSignIn,
        AppRoutes.settingsAccount,
        AppRoutes.settingsBackup,
        AppRoutes.settingsNotifications,
      ].any(path.startsWith) &&
      !path.endsWith('/access');
}
