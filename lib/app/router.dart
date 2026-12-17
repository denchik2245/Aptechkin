import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/platform/web_launch.dart';
import 'package:aptechka/features/accounts/presentation/account_screen.dart';
import 'package:aptechka/features/accounts/presentation/consent_screen.dart';
import 'package:aptechka/features/accounts/presentation/invitation_screens.dart';
import 'package:aptechka/features/accounts/presentation/save_kits_screen.dart';
import 'package:aptechka/features/accounts/presentation/shared_access_screen.dart';
import 'package:aptechka/features/accounts/presentation/sign_in_screen.dart';
import 'package:aptechka/features/demo/demo_mode.dart';
import 'package:aptechka/features/onboarding/data/onboarding_store.dart';
import 'package:aptechka/features/onboarding/presentation/home_screen_tip_screen.dart';
import 'package:aptechka/features/onboarding/presentation/notifications_prompt_screen.dart';
import 'package:aptechka/features/onboarding/presentation/onboarding_screen.dart';
import 'package:aptechka/features/home/presentation/pharmacies_screen.dart';
import 'package:aptechka/features/inventory/presentation/kit_search_screen.dart';
import 'package:aptechka/features/inventory/presentation/kit_state_screen.dart';
import 'package:aptechka/features/inventory/presentation/add_medicine_screen.dart';
import 'package:aptechka/features/inventory/presentation/drug_catalog_screen.dart';
import 'package:aptechka/features/inventory/presentation/drug_catalog_variants_screen.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_group.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_entry.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_variant.dart';
import 'package:aptechka/features/inventory/presentation/pharmacy_inventory_screen.dart';
import 'package:aptechka/features/inventory/presentation/places_screen.dart';
import 'package:aptechka/features/inventory/presentation/package_detail_screen.dart';
import 'package:aptechka/features/reminders/presentation/reminders_screen.dart';
import 'package:aptechka/features/reminders/presentation/course_detail_screen.dart';
import 'package:aptechka/features/reminders/presentation/course_editor_screen.dart';
import 'package:aptechka/features/reminders/presentation/notification_preview_screen.dart';
import 'package:aptechka/features/scanner/presentation/add_summary_screen.dart';
import 'package:aptechka/features/scanner/presentation/barcode_scanner_screen.dart';
import 'package:aptechka/features/settings/presentation/about_screen.dart';
import 'package:aptechka/features/settings/presentation/backup_screens.dart';
import 'package:aptechka/features/settings/presentation/help_screen.dart';
import 'package:aptechka/features/settings/presentation/notification_settings_screen.dart';
import 'package:aptechka/features/settings/presentation/settings_screen.dart';
import 'package:aptechka/features/settings/presentation/thresholds_screen.dart';
import 'package:aptechka/features/shell/presentation/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();

final appRouter = GoRouter(
  navigatorKey: _rootNavigatorKey,
  refreshListenable: OnboardingStore.completed,
  redirect: (context, state) {
    final demo = DemoMode.current;
    if (demo != null) {
      return demo.allows(state.matchedLocation) ? null : AppRoutes.kits;
    }
    final completed = OnboardingStore.completed.value;
    final inOnboarding = state.matchedLocation.startsWith(AppRoutes.onboarding);
    // A person who came by an invitation sees it before the onboarding.
    final invited = state.matchedLocation.startsWith(AppRoutes.invitationRoot);
    // In a Safari tab on an iPhone the first open explains the home screen:
    // a home-screen app has its own storage, so better before any data.
    if (OnboardingStore.shouldShowHomeScreenTip &&
        isIphoneSafariTab &&
        !invited &&
        state.matchedLocation != AppRoutes.homeScreenTip) {
      return AppRoutes.homeScreenTip;
    }
    if (completed == false && !inOnboarding && !invited) {
      return AppRoutes.onboarding;
    }
    if (completed == true && state.matchedLocation == AppRoutes.onboarding) {
      return AppRoutes.kits;
    }
    return null;
  },
  routes: [
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.onboarding,
      builder: (context, state) => const OnboardingScreen(),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.homeScreenTip,
      builder: (context, state) => const HomeScreenTipScreen(),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.notificationsPrompt,
      builder: (context, state) => const NotificationsPromptScreen(),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          AppShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.kits,
              builder: (context, state) => const PharmaciesScreen(),
            ),
            GoRoute(
              path: '/kits/:kit/closed',
              builder: (context, state) =>
                  AccessClosedScreen(kitId: state.pathParameters['kit']!),
            ),
            // The Android app gets the whole link: `/invite/#/invite/<token>`.
            GoRoute(
              path: AppRoutes.invitationRoot,
              redirect: (context, state) {
                if (state.uri.pathSegments.length > 1) return null;
                final target = state.uri.fragment;
                return target.startsWith('${AppRoutes.invitationRoot}/')
                    ? target
                    : AppRoutes.kits;
              },
              routes: [
                GoRoute(
                  path: ':token',
                  builder: (context, state) => InvitationScreen(
                    key: ValueKey(state.pathParameters['token']),
                    token: state.pathParameters['token']!,
                  ),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.inventory,
              builder: (context, state) => const PharmacyInventoryScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.reminders,
              builder: (context, state) => const RemindersScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.settings,
              builder: (context, state) => const SettingsScreen(),
              routes: [
                GoRoute(
                  path: 'notifications',
                  builder: (context, state) =>
                      const NotificationSettingsScreen(),
                  routes: [
                    GoRoute(
                      path: 'digest',
                      builder: (context, state) => const DigestScheduleScreen(),
                    ),
                    GoRoute(
                      path: 'lock-screen',
                      builder: (context, state) => const LockScreenScreen(),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'thresholds',
                  builder: (context, state) => const ThresholdsScreen(),
                ),
                GoRoute(
                  path: 'backup',
                  builder: (context, state) => const BackupScreen(),
                  routes: [
                    // Both need the saved copy or the picked file; after a
                    // page reload there is none, so they fall back.
                    GoRoute(
                      path: 'saved',
                      redirect: (context, state) => state.extra is BackupSaved
                          ? null
                          : AppRoutes.settingsBackup,
                      builder: (context, state) =>
                          BackupSavedScreen(saved: state.extra! as BackupSaved),
                    ),
                    GoRoute(
                      path: 'restore',
                      redirect: (context, state) => state.extra is RestorePick
                          ? null
                          : AppRoutes.settingsBackup,
                      builder: (context, state) =>
                          RestoreScreen(pick: state.extra! as RestorePick),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'help',
                  builder: (context, state) => const HelpScreen(),
                ),
                GoRoute(
                  path: 'about',
                  builder: (context, state) => const AboutScreen(),
                ),
                GoRoute(
                  path: 'sign-in',
                  builder: (context, state) => const SignInScreen(),
                  routes: [
                    GoRoute(
                      path: 'email',
                      builder: (context, state) => const EmailSignInScreen(),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'account',
                  builder: (context, state) => const AccountScreen(),
                  routes: [
                    GoRoute(
                      path: 'delete',
                      builder: (context, state) => const DeleteAccountScreen(),
                    ),
                    GoRoute(
                      path: 'save',
                      builder: (context, state) => const SaveKitsScreen(),
                    ),
                    GoRoute(
                      path: 'consent',
                      builder: (context, state) => const ConsentScreen(),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/treatment/notification/:id',
      builder: (context, state) =>
          NotificationPreviewScreen(id: state.pathParameters['id']!),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.treatmentNew,
      builder: (context, state) => CourseEditorScreen(
        editId: state.uri.queryParameters['edit'],
        repeatId: state.uri.queryParameters['repeat'],
      ),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/treatment/course/:id',
      builder: (context, state) =>
          CourseDetailScreen(id: state.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'history',
          builder: (context, state) =>
              CourseHistoryScreen(id: state.pathParameters['id']!),
        ),
      ],
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.search,
      builder: (context, state) => const KitSearchScreen(),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.medicineSelect,
      builder: (context, state) => DrugCatalogScreen(
        initialQuery: state.uri.queryParameters['q'] ?? '',
        boundCode: state.uri.queryParameters['code'],
      ),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.medicineVariants,
      builder: (context, state) => DrugCatalogVariantsScreen(
        groupKey: state.uri.queryParameters['name'] ?? '',
        initialGroup: state.extra is DrugCatalogGroup
            ? state.extra as DrugCatalogGroup
            : null,
        initialForm: state.uri.queryParameters['form'],
        initialDose: state.uri.queryParameters['dose'],
        fromKit: state.uri.queryParameters['kit'],
        boundCode: state.uri.queryParameters['code'],
      ),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.medicineNew,
      builder: (context, state) => AddMedicineScreen(
        initialEntry: state.extra is DrugCatalogEntry
            ? state.extra as DrugCatalogEntry
            : null,
        catalogGtin: state.uri.queryParameters['catalog'],
        initialVariant: state.extra is DrugCatalogVariant
            ? state.extra as DrugCatalogVariant
            : null,
        catalogGtins: state.uri.queryParameters['candidates']
            ?.split(',')
            .where((value) => value.isNotEmpty)
            .toList(),
        scannedGtin: state.uri.queryParameters['scanned'],
        boundCode: state.uri.queryParameters['code'],
        initialKitId: state.uri.queryParameters['kit'],
        scannedExpiry: DateTime.tryParse(
          state.uri.queryParameters['expiry'] ?? '',
        ),
        scanSource: state.uri.queryParameters['source'],
        initialName: state.uri.queryParameters['name'],
        batch: state.uri.queryParameters['batch'] == '1',
      ),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/medicine/:id/edit',
      builder: (context, state) =>
          AddMedicineScreen(editId: state.pathParameters['id']),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/medicine/:id',
      builder: (context, state) =>
          PackageDetailScreen(packageId: state.pathParameters['id']!),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.places,
      builder: (context, state) => const PlacesScreen(),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/kits/:kit/access',
      builder: (context, state) => SharedAccessScreen(
        key: ValueKey(state.pathParameters['kit']),
        kitId: state.pathParameters['kit']!,
      ),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/kits/:kit/state',
      builder: (context, state) =>
          KitStateScreen(kitId: state.pathParameters['kit']!),
      routes: [
        GoRoute(
          parentNavigatorKey: _rootNavigatorKey,
          path: ':category',
          builder: (context, state) => KitCategoryScreen(
            kitId: state.pathParameters['kit']!,
            category: state.pathParameters['category']!,
          ),
        ),
      ],
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.scanner,
      builder: (context, state) => BarcodeScannerScreen(
        pickOnly:
            state.uri.queryParameters['pick'] == '1' ||
            state.uri.queryParameters['find'] == '1',
        find: state.uri.queryParameters['find'] == '1',
        keepBatch: state.uri.queryParameters['more'] == '1',
      ),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: AppRoutes.addSummary,
      builder: (context, state) => const AddSummaryScreen(),
    ),
  ],
);
