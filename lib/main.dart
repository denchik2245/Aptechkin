import 'package:aptechka/app/app.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:aptechka/core/widgets/illustration_preload.dart';
import 'package:aptechka/features/inventory/data/mdlp_drug_catalog_service.dart';
import 'package:aptechka/features/onboarding/data/onboarding_store.dart';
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
  ]);
  runApp(const ProviderScope(child: AptechkaApp()));
  warmUpDrugCatalog();
}
