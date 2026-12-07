import 'dart:async';
import 'dart:ui';

import 'package:aptechka/app/routes.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/reminders/domain/notification_plan.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

/// The phone's notifications through `flutter_local_notifications`, on
/// Android only: the web version has no scheduled pushes yet (an iPhone
/// gets them only from a server, see `docs/progress/code.md`).
///
/// What to show comes from [planNotifications]; [sync] makes the phone's
/// schedule match it. A button pressed while the app is not on screen runs
/// [notificationActionInBackground] in a separate isolate: it takes the
/// push off, cancels its repeats and leaves the mark in a queue, which the
/// app records the next time it runs ([takePendingActions]).
abstract final class SystemNotifications {
  static final _plugin = FlutterLocalNotificationsPlugin();

  /// `res/drawable/ic_stat_aptechkin.xml`, kept in release by
  /// `res/raw/keep.xml`.
  static const _icon = 'ic_stat_aptechkin';

  /// `brand/primary`: the colour of the small icon and the app name.
  static const _brand = Color(0xFF0075FF);

  /// Buttons pressed while the app was not running (JSON strings).
  static const actionsKey = 'aptechka_notification_actions_v1';

  static bool _ready = false;

  /// `false` on the web, in tests and when the plugin failed to start:
  /// then nothing is scheduled.
  static bool get ready => _ready;

  static Future<void> _queue = Future.value();

  /// Called by `main` before `runApp`. [onOpen] gets the screen to show
  /// after a tap on a push or on «Отметить по отдельности»; [onMarked] —
  /// after a button was handled while the app runs.
  static Future<void> init({
    required void Function(String route) onOpen,
    required void Function() onMarked,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(_icon),
        ),
        onDidReceiveNotificationResponse: (response) async {
          final payload = NotificationPayload.tryParse(response.payload);
          final action = IntakeAction.byId(response.actionId);
          if (payload != null &&
              action != null &&
              action != IntakeAction.separately) {
            await handleAction(payload, action, DateTime.now());
            onMarked();
            return;
          }
          onOpen(routeFor(payload));
        },
        onDidReceiveBackgroundNotificationResponse:
            notificationActionInBackground,
      );
      _ready = true;
    } catch (error) {
      debugPrint('Notifications are off: $error');
    }
  }

  /// The screen of a push: «Лечение / Сегодня» for intakes and stock, the
  /// kit for the digest.
  static String routeFor(NotificationPayload? payload) =>
      payload?.kind == NotificationKind.digest
      ? AppRoutes.inventory
      : AppRoutes.reminders;

  /// The screen to open when a push started the app, otherwise `null`.
  static Future<String?> launchRoute() async {
    if (!_ready) return null;
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      final response = details?.notificationResponse;
      if (details?.didNotificationLaunchApp != true || response == null) {
        return null;
      }
      return routeFor(NotificationPayload.tryParse(response.payload));
    } catch (_) {
      return null;
    }
  }

  /// Makes the phone's schedule match [state]: removes pushes no longer
  /// planned and shown pushes whose intakes are marked, schedules the new
  /// and changed ones. Calls run one after another.
  static Future<void> sync(AppState state) {
    if (!_ready) return Future.value();
    return _queue = _queue.then((_) async {
      try {
        await _sync(state);
      } catch (error) {
        debugPrint('Notifications were not scheduled: $error');
      }
    });
  }

  static AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  static Future<void> _sync(AppState state) async {
    final plan = planNotifications(state, DateTime.now());
    final wanted = {for (final item in plan) item.id: item.payload};
    final scheduled = <int, String?>{};
    for (final pending in await _plugin.pendingNotificationRequests()) {
      if (wanted.containsKey(pending.id)) {
        scheduled[pending.id] = pending.payload;
      } else {
        await _plugin.cancel(id: pending.id);
      }
    }
    final android = _android;
    for (final shown in await android?.getActiveNotifications() ?? const []) {
      final payload = NotificationPayload.tryParse(shown.payload);
      if (shown.id != null &&
          payload?.kind == NotificationKind.intake &&
          intakesSettled(state, payload!.intakes)) {
        await _plugin.cancel(id: shown.id!);
      }
    }
    final mode = await _scheduleMode();
    for (final item in plan) {
      if (scheduled[item.id] == item.payload) continue;
      await _schedule(
        item.id,
        item.at,
        item.title,
        item.body,
        item.payload,
        _details(
          item.channel,
          item.body,
          item.actions,
          item.intakes.length,
          item.timeoutMinutes,
        ),
        mode,
      );
    }
  }

  /// Exact alarms (`USE_EXACT_ALARM` on Android 13+, `SCHEDULE_EXACT_ALARM`
  /// before), or inexact ones if the phone refuses them.
  static Future<AndroidScheduleMode> _scheduleMode() async {
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    return exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
  }

  static Future<void> _schedule(
    int id,
    DateTime at,
    String title,
    String body,
    String payload,
    NotificationDetails details,
    AndroidScheduleMode mode,
  ) => _plugin.zonedSchedule(
    id: id,
    // Local time turned into an instant here: the app plans again when it
    // opens, so a changed time zone is picked up then.
    scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
    notificationDetails: details,
    androidScheduleMode: mode,
    title: title,
    body: body,
    payload: payload,
  );

  static NotificationDetails _details(
    NotificationChannel channel,
    String body,
    List<IntakeAction> actions,
    int intakes,
    int? timeoutMinutes,
  ) {
    final intake = channel == NotificationChannel.intake;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.title,
        channelDescription: channel.description,
        icon: _icon,
        color: _brand,
        importance: intake ? Importance.high : Importance.defaultImportance,
        priority: intake ? Priority.high : Priority.defaultPriority,
        category: intake ? AndroidNotificationCategory.reminder : null,
        // Names on the lock screen follow «На экране блокировки»: without
        // them the text itself is general (1038:20414).
        visibility: NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(body),
        timeoutAfter: timeoutMinutes == null
            ? null
            : timeoutMinutes * Duration.millisecondsPerMinute,
        actions: [
          for (final action in actions)
            AndroidNotificationAction(
              action.id,
              actionLabel(action, intakes),
              showsUserInterface: action == IntakeAction.separately,
            ),
        ],
      ),
    );
  }

  /// «Принял», «Принял оба», «Принял все», «Отложить на 15 минут»,
  /// «Пропустить», «Отметить по отдельности».
  static String actionLabel(IntakeAction action, int intakes) =>
      switch (action) {
        IntakeAction.taken =>
          intakes <= 1
              ? 'Принял'
              : intakes == 2
              ? 'Принял оба'
              : 'Принял все',
        IntakeAction.defer => 'Отложить на $deferMinutes минут',
        IntakeAction.skip => 'Пропустить',
        IntakeAction.separately => 'Отметить по отдельности',
      };

  /// A button of an intake push: takes the push and its repeats off, puts
  /// it back in [deferMinutes] for «Отложить» and queues the mark.
  static Future<void> handleAction(
    NotificationPayload payload,
    IntakeAction action,
    DateTime now,
  ) async {
    for (final id in payload.followUpIds) {
      await _plugin.cancel(id: id);
    }
    await _plugin.cancel(id: payload.id);
    if (action == IntakeAction.defer) {
      final at = now.add(const Duration(minutes: deferMinutes));
      final time =
          '${at.hour.toString().padLeft(2, '0')}:'
          '${at.minute.toString().padLeft(2, '0')}';
      final body = payload.body.replaceFirst(RegExp(r'^\d\d:\d\d'), time);
      final deferred = NotificationPayload(
        kind: payload.kind,
        id: payload.id,
        at: at,
        title: payload.title,
        body: body,
        intakes: payload.intakes,
        actions: payload.actions,
      );
      await _schedule(
        payload.id,
        at,
        payload.title,
        body,
        deferred.encode(),
        _details(
          NotificationChannel.intake,
          body,
          payload.actions,
          payload.intakes.length,
          null,
        ),
        await _scheduleMode(),
      );
    }
    final record = NotificationActionRecord(action, now, payload.intakes);
    final preferences = SharedPreferencesAsync();
    final queued = await preferences.getStringList(actionsKey) ?? const [];
    await preferences.setStringList(actionsKey, [...queued, record.encode()]);
  }

  /// The buttons pressed since the last call, oldest first; clears them.
  static Future<List<NotificationActionRecord>> takePendingActions() async {
    if (!_ready) return const [];
    try {
      final preferences = SharedPreferencesAsync();
      final queued = await preferences.getStringList(actionsKey);
      if (queued == null || queued.isEmpty) return const [];
      await preferences.remove(actionsKey);
      return [
        for (final item in queued) ?NotificationActionRecord.tryParse(item),
      ];
    } catch (_) {
      return const [];
    }
  }
}

/// Runs in a separate isolate when a button of a push is pressed while the
/// app is not on screen (`showsUserInterface: false`).
@pragma('vm:entry-point')
Future<void> notificationActionInBackground(
  NotificationResponse response,
) async {
  DartPluginRegistrant.ensureInitialized();
  final payload = NotificationPayload.tryParse(response.payload);
  final action = IntakeAction.byId(response.actionId);
  if (payload == null || action == null) return;
  await SystemNotifications.handleAction(payload, action, DateTime.now());
}
