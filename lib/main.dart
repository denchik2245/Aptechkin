import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/core/platform/push_bridge.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:aptechka/core/widgets/illustration_preload.dart';
import 'package:aptechka/features/inventory/data/mdlp_drug_catalog_service.dart';
import 'package:aptechka/features/onboarding/data/onboarding_store.dart';
import 'package:aptechka/features/reminders/data/system_notifications.dart';
import 'package:aptechka/features/settings/data/backup_files.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([
    // The onboarding pictures only before onboarding is done.
    OnboardingStore.load().then((_) async {
      if (OnboardingStore.completed.value != true) await preloadIllustrations();
    }),
    BackupStore.load(),
    preloadDesignIcons(),
    SystemNotifications.init(
      onOpen: appRouter.go,
      onMarked: () => notificationMarks.add(null),
    ),
  ]);
  // A tap on a web push while the app is open (`web/push_sw.js`).
  listenPushOpens(appRouter.go);
  runApp(const ProviderScope(child: AptechkaApp()));
  warmUpDrugCatalog();
  final route = await SystemNotifications.launchRoute();
  if (route != null) appRouter.go(route);
}
