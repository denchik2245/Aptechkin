import 'package:aptechka/features/inventory/domain/app_state.dart';

import 'notification_plan.dart';
import 'treatment_course.dart';

/// The web version's pushes as the server keeps them (`server/push.py`):
/// [planNotifications] turned into plain items.
///
/// Safari has no buttons in web pushes, so an intake push only opens
/// «Сегодня». Its repeats share a tag: a repeat replaces the push on the
/// screen, as `timeoutAfter` does on Android. Texts are not sent: names of
/// medicines and people stay on the device, and the server makes the
/// general texts of «Без названий и доз» from the kind, time and count.
List<Map<String, Object?>> webPushItems(List<PlannedNotification> plan) {
  // The first push of a chain names the whole chain.
  final chain = <int, int>{};
  for (final item in plan) {
    final head = chain[item.id] ?? item.id;
    for (final id in item.followUpIds) {
      chain[id] = head;
    }
  }
  return [
    for (final item in plan)
      {
        'id': item.id,
        'at': item.at.millisecondsSinceEpoch ~/ 1000,
        'kind': item.kind.name,
        'tag': webPushTag(item, chain[item.id] ?? item.id),
        'time': webPushTime(item),
        'count': item.kind == NotificationKind.intake
            ? item.intakes.length.clamp(1, 20)
            : 1,
        'intakes': [for (final ref in item.intakes) webPushIntakeRef(ref)],
      },
  ];
}

/// «i123», «s456»; the digest always replaces the previous one.
String webPushTag(PlannedNotification item, int head) => switch (item.kind) {
  NotificationKind.intake => 'i$head',
  NotificationKind.stock => 's${item.id}',
  NotificationKind.digest => 'digest',
};

/// The time in the text: for an intake (and its repeats) the time of the
/// intake, otherwise the time of the push.
String webPushTime(PlannedNotification item) {
  final inBody = RegExp(r'^\d\d:\d\d').firstMatch(item.body)?.group(0);
  if (item.kind == NotificationKind.intake && inBody != null) return inBody;
  final at = item.at;
  return '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
}

/// «reminderId|2026-12-06».
String webPushIntakeRef(IntakeRef ref) {
  final day = treatmentDay(ref.day);
  return '${ref.reminderId}|${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

IntakeRef? parseWebPushIntakeRef(String text) {
  final split = text.lastIndexOf('|');
  if (split <= 0) return null;
  final day = DateTime.tryParse(text.substring(split + 1));
  return day == null ? null : IntakeRef(text.substring(0, split), day);
}

/// The tags of shown intake pushes whose intakes are all marked now: the
/// app takes them off the screen.
List<String> settledWebPushTags(
  AppState state,
  List<({String tag, List<String> intakes})> shown,
) => [
  for (final push in shown)
    if (push.intakes.isNotEmpty &&
        intakesSettled(state, [
          for (final text in push.intakes) ?parseWebPushIntakeRef(text),
        ]))
      push.tag,
];
