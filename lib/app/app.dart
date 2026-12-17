import 'dart:async';

import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/platform/push_bridge.dart';
import 'package:aptechka/core/theme/app_theme.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/widgets/frame_meter.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/application/cloud_sync_controller.dart';
import 'package:aptechka/features/accounts/application/shared_kits_controller.dart';
import 'package:aptechka/features/demo/demo_mode.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/application/package_photos.dart';
import 'package:aptechka/features/reminders/data/system_notifications.dart';
import 'package:aptechka/features/reminders/data/web_push.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AptechkaApp extends StatelessWidget {
  const AptechkaApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Light theme and the phone's own text size only, for now: «Оформление»
    // (theme and text size, 1159:24373) comes back in a later update
    // (decision of the user 2026-12-02). `AppSettings.appearance` and
    // `textScale` are kept, but not applied.
    return MaterialApp.router(
      title: 'Аптечкин',
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.light,
      builder: (context, child) => MediaQuery(
        data: _withTopGap(
          MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        ),
        child: DemoMode.current != null
            ? child!
            : _CloudSyncKeeper(
                child: _NotificationKeeper(
                  child: frameMeterRequested
                      ? FrameMeter(child: child!)
                      : child!,
                ),
              ),
      ),
      routerConfig: appRouter,
    );
  }
}

/// Keeps the account's kits, the shared ones and the photos in sync
/// whichever screen is open: the sync runs while someone listens to it.
/// Tells about what happened to the shared kits meanwhile.
class _CloudSyncKeeper extends ConsumerStatefulWidget {
  const _CloudSyncKeeper({required this.child});

  final Widget child;

  @override
  ConsumerState<_CloudSyncKeeper> createState() => _CloudSyncKeeperState();
}

class _CloudSyncKeeperState extends ConsumerState<_CloudSyncKeeper> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Other people may have changed a shared kit while the app was away.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (ref.read(sharedKitsProvider).accountId != null) {
          ref.read(sharedKitsProvider.notifier).sync();
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(cloudSyncProvider, (_, _) {});
    ref.listen(photoSyncProvider, (_, _) {});
    ref.listen(sharedKitsProvider, (before, now) {
      // «Доступ к аптечке закрыт» (837:9717).
      final closed = now.closed.firstOrNull;
      if (closed != null && before?.closed.firstOrNull?.id != closed.id) {
        appRouter.go(AppRoutes.kitClosed(closed.id));
      }
      // «Изменение без сети» (1696:25758). A toast with «Отменить» stays.
      if (now.waitsForNetwork && !(before?.waitsForNetwork ?? false)) {
        // The keeper is above the navigator: the toast needs its overlay.
        final overlay =
            appRouter.routerDelegate.navigatorKey.currentState?.overlay;
        if (overlay != null && !appToastShown) {
          showAppToast(
            overlay.context,
            'Сохранено. Отправим участникам, когда появится связь',
            actionLabel: 'ОК',
            onAction: () {},
          );
        }
      }
    });
    return widget.child;
  }
}

/// Fires when a push button was handled while the app runs, so the mark
/// is recorded at once.
final notificationMarks = StreamController<void>.broadcast(sync: true);

/// Keeps the phone's notifications in step with the data: plans them again
/// a moment after every change and when the app comes back, and first
/// records the buttons pressed in pushes meanwhile. On Android the phone
/// schedules them ([SystemNotifications]); in a browser with Web Push the
/// plan goes to the server ([WebPush]). Does nothing elsewhere (tests).
class _NotificationKeeper extends ConsumerStatefulWidget {
  const _NotificationKeeper({required this.child});

  final Widget child;

  @override
  ConsumerState<_NotificationKeeper> createState() =>
      _NotificationKeeperState();
}

class _NotificationKeeperState extends ConsumerState<_NotificationKeeper> {
  /// A burst of edits is planned once.
  static const _debounce = Duration(seconds: 1);

  AppLifecycleListener? _lifecycle;
  StreamSubscription<void>? _marks;
  StreamSubscription<void>? _permission;
  Timer? _timer;
  bool _started = false;

  static bool get _enabled => SystemNotifications.ready || WebPush.available;

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _marks = notificationMarks.stream.listen((_) => _refresh());
    // «Включить уведомления» in a browser: send the plan at once.
    _permission = pushPermissionChanges.stream.listen((_) => _refresh());
    if (ref.read(appControllerProvider).hasValue) _start();
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _marks?.cancel();
    _permission?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    if (_started) return;
    _started = true;
    _refresh();
  }

  /// Records the queued buttons, then plans.
  Future<void> _refresh() async {
    if (!_started) return;
    final actions = await SystemNotifications.takePendingActions();
    if (!mounted) return;
    if (actions.isNotEmpty) {
      try {
        await ref
            .read(appControllerProvider.notifier)
            .applyNotificationActions(actions);
      } catch (error) {
        debugPrint('Notification marks were not saved: $error');
      }
    }
    _sync();
  }

  void _sync() {
    _timer?.cancel();
    final state = ref.read(appControllerProvider).asData?.value;
    if (state == null) return;
    SystemNotifications.sync(state);
    final api = ref.read(accountApiProvider);
    if (WebPush.available && api != null) WebPush.sync(state, api: api);
  }

  @override
  Widget build(BuildContext context) {
    if (_enabled) {
      ref.listen(appControllerProvider, (_, next) {
        if (!next.hasValue) return;
        if (!_started) return _start();
        _timer?.cancel();
        _timer = Timer(_debounce, _sync);
      });
    }
    return widget.child;
  }
}

/// In Figma the nav bars sit under the iPhone status bar, and on a phone
/// `SafeArea` keeps that gap. In a browser tab the page starts right under
/// the address bar with no top inset, and the round buttons touched the top
/// edge. Not in Figma: there the web version gets a 12 pt gap instead.
const webTopGap = 12.0;

MediaQueryData _withTopGap(MediaQueryData data) {
  if (!kIsWeb || data.padding.top > 0) return data;
  return data.copyWith(
    padding: data.padding.copyWith(top: webTopGap),
    viewPadding: data.viewPadding.copyWith(top: webTopGap),
  );
}
