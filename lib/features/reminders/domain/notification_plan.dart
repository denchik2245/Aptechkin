import 'dart:convert';

import 'package:aptechka/core/utils/date_labels.dart';
import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/settings/domain/settings_summary.dart';

import 'course_list.dart';
import 'medication_reminder.dart';
import 'treatment_course.dart';
import 'treatment_schedule.dart';
import 'treatment_today.dart';

/// The system notifications of the phone, worked out from [AppState]:
/// intake reminders with their repeats, stock warnings and the kit digest
/// («Лечение · 8», 1186:21997; «Настройки · 2», 1194:16668). The phone
/// keeps them scheduled; the app plans them again after every change, so
/// a planned text is what the state says at the moment it comes.

enum NotificationKind { intake, stock, digest }

/// The phone's notification channels: the user can mute each one.
enum NotificationChannel {
  intake('intake', 'Приём лекарств', 'Напоминания о приёме по курсам'),
  stock('stock', 'Запас лекарств', 'Когда лекарства не хватит до конца курса'),
  digest(
    'digest',
    'Сводка по аптечкам',
    'Что истекло, скоро истечёт или заканчивается',
  );

  const NotificationChannel(this.id, this.title, this.description);
  final String id;
  final String title;
  final String description;
}

/// The buttons of an intake push (1038:20366, 1891:30083).
enum IntakeAction {
  taken('taken'),
  defer('defer'),
  skip('skip'),

  /// «Отметить по отдельности»: opens «Сегодня».
  separately('separately');

  const IntakeAction(this.id);
  final String id;

  static IntakeAction? byId(String? id) =>
      values.where((value) => value.id == id).firstOrNull;
}

/// «Отложить на 15 минут».
const deferMinutes = 15;

/// «Не больше 2 раз» of «Повторить напоминание».
const maxRepeats = 2;

/// Intakes are planned this many days ahead; the app plans again whenever
/// it opens, so a week is plenty.
const intakeHorizonDays = 7;

/// Android keeps at most 500 alarms per app; stay far below.
const maxPlanned = 100;

/// One intake of a push: which reminder, on which day.
class IntakeRef {
  const IntakeRef(this.reminderId, this.day);
  final String reminderId;
  final DateTime day;

  Map<String, Object?> toJson() => {
    'r': reminderId,
    'd': treatmentDay(day).toIso8601String(),
  };

  factory IntakeRef.fromJson(Map<String, Object?> json) => IntakeRef(
    json['r']! as String,
    treatmentDay(DateTime.parse(json['d']! as String)),
  );

  @override
  bool operator ==(Object other) =>
      other is IntakeRef &&
      other.reminderId == reminderId &&
      other.day == treatmentDay(day);

  @override
  int get hashCode => Object.hash(reminderId, treatmentDay(day));
}

/// A notification to schedule. [payload] carries everything the button
/// handler needs, even when the app is not running.
class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.kind,
    required this.at,
    required this.title,
    required this.body,
    this.intakes = const [],
    this.actions = const [],
    this.followUpIds = const [],
    this.timeoutMinutes,
  });

  final int id;
  final NotificationKind kind;
  final DateTime at;
  final String title;
  final String body;

  /// The intakes an intake push is about.
  final List<IntakeRef> intakes;

  /// The buttons; none without names on the lock screen.
  final List<IntakeAction> actions;

  /// The repeats still to come: a button cancels them.
  final List<int> followUpIds;

  /// A push that is followed by a repeat leaves when the repeat comes.
  final int? timeoutMinutes;

  NotificationChannel get channel => switch (kind) {
    NotificationKind.intake => NotificationChannel.intake,
    NotificationKind.stock => NotificationChannel.stock,
    NotificationKind.digest => NotificationChannel.digest,
  };

  String get payload => NotificationPayload(
    kind: kind,
    id: id,
    at: at,
    title: title,
    body: body,
    intakes: intakes,
    actions: actions,
    followUpIds: followUpIds,
  ).encode();

  @override
  String toString() => '$id ${kind.name} $at «$title · $body»';
}

/// What a notification tells the button handler (as its payload).
class NotificationPayload {
  const NotificationPayload({
    required this.kind,
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    this.intakes = const [],
    this.actions = const [],
    this.followUpIds = const [],
  });

  final NotificationKind kind;
  final int id;

  /// When it was planned to come: the same payload means the same push,
  /// so the app does not schedule it again.
  final DateTime at;
  final String title;
  final String body;
  final List<IntakeRef> intakes;
  final List<IntakeAction> actions;
  final List<int> followUpIds;

  Map<String, Object?> toJson() => {
    'k': kind.name,
    'id': id,
    'at': at.toIso8601String(),
    't': title,
    'b': body,
    if (intakes.isNotEmpty) 'i': [for (final ref in intakes) ref.toJson()],
    if (actions.isNotEmpty) 'a': [for (final action in actions) action.id],
    if (followUpIds.isNotEmpty) 'f': followUpIds,
  };

  String encode() => jsonEncode(toJson());

  /// `null` for a payload this version does not understand.
  static NotificationPayload? tryParse(String? source) {
    if (source == null || source.isEmpty) return null;
    try {
      final json = jsonDecode(source) as Map<String, Object?>;
      return NotificationPayload(
        kind: NotificationKind.values.byName(json['k']! as String),
        id: json['id']! as int,
        at: DateTime.parse(json['at']! as String),
        title: json['t'] as String? ?? '',
        body: json['b'] as String? ?? '',
        intakes: [
          for (final item in (json['i'] as List?) ?? const [])
            IntakeRef.fromJson((item as Map).cast<String, Object?>()),
        ],
        actions: [
          for (final item in (json['a'] as List?) ?? const [])
            ?IntakeAction.byId(item as String),
        ],
        followUpIds: [
          for (final item in (json['f'] as List?) ?? const []) item as int,
        ],
      );
    } catch (_) {
      return null;
    }
  }
}

/// A notification id that stays the same for the same [key] in every
/// isolate and every run: FNV-1a, 31 bits. Id 0 is left for the test push.
int notificationId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in utf8.encode(key)) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  final id = hash & 0x7fffffff;
  return id == 0 ? 1 : id;
}

String _time(DateTime at) =>
    '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';

/// «Ибупрофен и Витамин D3», «А, Б и В».
String _joinNames(List<String> names) => names.length == 1
    ? names.single
    : '${names.take(names.length - 1).join(', ')} и ${names.last}';

/// Everything to schedule after [now], earliest first, at most
/// [maxPlanned].
List<PlannedNotification> planNotifications(AppState state, DateTime now) {
  final planned = [
    ...planIntakeNotifications(state, now),
    ...planStockNotifications(state, now),
    ...planDigestNotifications(state, now),
  ]..sort((a, b) => a.at.compareTo(b.at));
  return planned.take(maxPlanned).toList();
}

/// Intake reminders of the next [intakeHorizonDays] days. Intakes of one
/// person due at the same minute make one push (1891:30083). A push is
/// repeated [maxRepeats] times every «Повторить через» minutes until the
/// intake is marked; deferred intakes are not repeated («Перестанем после
/// «Принял», «Пропустил» или «Отложить»»).
List<PlannedNotification> planIntakeNotifications(
  AppState state,
  DateTime now,
) {
  final details = state.settings.lockScreenDetails;
  final today = treatmentDay(now);
  final result = <PlannedNotification>[];
  for (var offset = 0; offset < intakeHorizonDays; offset++) {
    final day = DateTime(today.year, today.month, today.day + offset);
    final groups = <String, List<TreatmentIntake>>{};
    for (final intake in TreatmentSchedule.forDay(state, day)) {
      if (intake.marked || intake.course?.notifications == false) continue;
      final key = '${_time(intake.dueAt)}|${intakePerson(intake)}';
      groups.putIfAbsent(key, () => []).add(intake);
    }
    for (final MapEntry(:key, value: intakes) in groups.entries) {
      final dueAt = intakes.first.dueAt;
      final deferred = intakes.any((i) => i.record != null);
      final repeat = deferred ? 0 : _repeatMinutes(intakes);
      final times = [
        dueAt,
        if (repeat > 0)
          for (var n = 1; n <= maxRepeats; n++)
            dueAt.add(Duration(minutes: repeat * n)),
      ];
      final ids = [
        for (var n = 0; n < times.length; n++)
          notificationId('intake|${day.toIso8601String()}|$key|$n'),
      ];
      final text = _intakeText(intakes, details);
      final several = intakes.length > 1;
      for (var n = 0; n < times.length; n++) {
        if (!times[n].isAfter(now)) continue;
        result.add(
          PlannedNotification(
            id: ids[n],
            kind: NotificationKind.intake,
            at: times[n],
            title: text.title,
            body: text.body,
            intakes: [
              for (final intake in intakes)
                IntakeRef(intake.reminder.id, intake.date),
            ],
            actions: !details
                ? const []
                : several
                ? const [
                    IntakeAction.taken,
                    IntakeAction.defer,
                    IntakeAction.separately,
                  ]
                : const [
                    IntakeAction.taken,
                    IntakeAction.defer,
                    IntakeAction.skip,
                  ],
            followUpIds: ids.sublist(n + 1),
            timeoutMinutes: n + 1 < times.length ? repeat : null,
          ),
        );
      }
    }
  }
  return result;
}

/// The shortest «Повторить через» of the courses in a push; 0 — no repeat.
int _repeatMinutes(List<TreatmentIntake> intakes) {
  final minutes = [
    for (final intake in intakes)
      if ((intake.course?.repeatMinutes ?? 0) > 0) intake.course!.repeatMinutes,
  ];
  return minutes.isEmpty ? 0 : minutes.reduce((a, b) => a < b ? a : b);
}

({String title, String body}) _intakeText(
  List<TreatmentIntake> intakes,
  bool details,
) {
  final time = _time(intakes.first.dueAt);
  if (!details) {
    return (
      title: intakes.length > 1
          ? 'Время приёма лекарств'
          : 'Время приёма лекарства',
      body: '$time · Откройте Аптечкин, чтобы отметить приём',
    );
  }
  final person = intakePerson(intakes.first);
  if (intakes.length == 1) {
    final intake = intakes.single;
    final rest = intakeDetails(intake);
    return (
      title: '$person · ${medicineTitle(intake.medicine)}',
      body: rest.isEmpty ? time : '$time · $rest',
    );
  }
  final names = <String>[];
  for (final intake in intakes) {
    final name = readableDrugName(intake.medicine.name);
    if (!names.contains(name)) names.add(name);
  }
  final items = [
    for (final intake in intakes)
      [
        medicineTitle(intake.medicine),
        [
          intake.reminder.dose,
          intake.reminder.condition,
        ].where((part) => part.isNotEmpty).join(' '),
      ].where((part) => part.isNotEmpty).join(' — '),
  ];
  return (
    title: '$person · ${_joinNames(names)}',
    body: '$time · ${items.join(', ')}',
  );
}

/// «Мама · Лозартана хватит на 5 дней · Купите до 15 сентября, чтобы не
/// прервать приём» (1038:20366): at most one a day per course, with the
/// first intake of the day, while the stock does not last till the end of
/// the course («Предупредить о запасе»).
List<PlannedNotification> planStockNotifications(AppState state, DateTime now) {
  final details = state.settings.lockScreenDetails;
  final today = treatmentDay(now);
  final result = <PlannedNotification>[];
  for (final course in state.courses) {
    if (!course.notifications || course.status != CourseStatus.active) {
      continue;
    }
    final shortage = courseShortage(state, course, now).shortage;
    if (shortage == null) continue;
    DateTime? at;
    for (var offset = 0; offset < intakeHorizonDays && at == null; offset++) {
      final day = DateTime(today.year, today.month, today.day + offset);
      final first = TreatmentSchedule.forDay(
        state,
        day,
        courseId: course.id,
      ).firstOrNull;
      if (first != null && first.plannedAt.isAfter(now)) at = first.plannedAt;
    }
    if (at == null) continue;
    final passed = treatmentDaysBetween(today, at);
    final days = shortage.days;
    final String title;
    final String body;
    if (!details) {
      title = 'Пора пополнить запас';
      body = 'Подробности — в Аптечкине';
    } else if (days == null) {
      title = '${course.person} · ${drugGenitive(shortage.name)} нет в аптечке';
      body = 'Купите, чтобы не прервать приём';
    } else {
      final left = days - passed;
      final until = DateTime(today.year, today.month, today.day + days);
      title = left > 0
          ? '${course.person} · ${drugGenitive(shortage.name)} хватит на '
                '${russianCount(left, 'день', 'дня', 'дней')}'
          : '${course.person} · ${drugGenitive(shortage.name)} хватит только '
                'на сегодня';
      body = 'Купите до ${shortDate(until)}, чтобы не прервать приём';
    }
    result.add(
      PlannedNotification(
        id: notificationId(
          'stock|${course.id}|${treatmentDay(at).toIso8601String()}',
        ),
        kind: NotificationKind.stock,
        at: at,
        title: title,
        body: body,
      ),
    );
  }
  return result;
}

/// «Проверьте аптечки» (1157:24152): the next three digests that have
/// something to say, each counted for its own moment.
List<PlannedNotification> planDigestNotifications(
  AppState state,
  DateTime now,
) {
  if (!state.settings.digestEnabled) return const [];
  final result = <PlannedNotification>[];
  var at = now;
  for (var n = 0; n < 3; n++) {
    at = nextDigest(state.settings, at);
    final text = kitDigestText(state, at);
    if (text == null) continue;
    result.add(
      PlannedNotification(
        id: notificationId('digest|${at.toIso8601String()}'),
        kind: NotificationKind.digest,
        at: at,
        title: 'Проверьте аптечки',
        body: text,
      ),
    );
  }
  return result;
}

/// Whether every intake of a shown push is marked now — then the push is
/// taken off the screen.
bool intakesSettled(AppState state, List<IntakeRef> intakes) =>
    intakes.isNotEmpty &&
    intakes.every(
      (ref) => state.intakeRecords.any(
        (record) =>
            record.reminderId == ref.reminderId &&
            record.day == treatmentDay(ref.day) &&
            record.status != IntakeStatus.deferred,
      ),
    );

/// A button pressed in a push while the app was not on screen; the app
/// applies it the next time it runs ([pendingIntakeMarks]).
class NotificationActionRecord {
  const NotificationActionRecord(this.action, this.at, this.intakes);
  final IntakeAction action;
  final DateTime at;
  final List<IntakeRef> intakes;

  Map<String, Object?> toJson() => {
    'a': action.id,
    'at': at.toIso8601String(),
    'i': [for (final ref in intakes) ref.toJson()],
  };

  String encode() => jsonEncode(toJson());

  static NotificationActionRecord? tryParse(String source) {
    try {
      final json = jsonDecode(source) as Map<String, Object?>;
      final action = IntakeAction.byId(json['a'] as String?);
      if (action == null) return null;
      return NotificationActionRecord(
        action,
        DateTime.parse(json['at']! as String),
        [
          for (final item in json['i']! as List)
            IntakeRef.fromJson((item as Map).cast<String, Object?>()),
        ],
      );
    } catch (_) {
      return null;
    }
  }
}

/// One mark to record for a pressed button.
class PendingIntakeMark {
  const PendingIntakeMark({
    required this.reminderId,
    required this.day,
    required this.status,
    required this.at,
    this.deferredUntil,
  });
  final String reminderId;
  final DateTime day;
  final IntakeStatus status;
  final DateTime at;
  final DateTime? deferredUntil;
}

/// The marks [actions] make in [state], in order: «Принял» → taken at the
/// time of the press, «Пропустить» → skipped without a reason, «Отложить»
/// → deferred for [deferMinutes]. An intake already taken or skipped in the
/// app stays as it is; a reminder that is gone, or a day still ahead, is
/// left out.
List<PendingIntakeMark> pendingIntakeMarks(
  AppState state,
  List<NotificationActionRecord> actions,
  DateTime now,
) {
  final result = <PendingIntakeMark>[];
  final settled = <IntakeRef>{};
  for (final action in actions) {
    final status = switch (action.action) {
      IntakeAction.taken => IntakeStatus.taken,
      IntakeAction.skip => IntakeStatus.skipped,
      IntakeAction.defer => IntakeStatus.deferred,
      IntakeAction.separately => null,
    };
    if (status == null) continue;
    for (final ref in action.intakes) {
      if (treatmentDay(ref.day).isAfter(treatmentDay(now))) continue;
      if (!state.reminders.any((r) => r.id == ref.reminderId)) continue;
      if (settled.contains(ref) || intakesSettled(state, [ref])) continue;
      if (status != IntakeStatus.deferred) settled.add(ref);
      result.add(
        PendingIntakeMark(
          reminderId: ref.reminderId,
          day: treatmentDay(ref.day),
          status: status,
          at: action.at,
          deferredUntil: status == IntakeStatus.deferred
              ? action.at.add(const Duration(minutes: deferMinutes))
              : null,
        ),
      );
    }
  }
  return result;
}
