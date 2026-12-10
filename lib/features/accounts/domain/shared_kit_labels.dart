import 'dart:convert';

import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/accounts/domain/cloud_sync_status.dart';
import 'package:aptechka/features/accounts/domain/shared_kit.dart';
import 'package:aptechka/features/accounts/domain/shared_kit_sync.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';

// The mockups say «Ольга добавила», «Изменила Ольга». The app does not know
// a person's gender and does not guess it by the name, so the texts here
// are impersonal: «Добавлено: Амброксол», «Ольга · вчера в 18:40».

/// «Что видят участники» and the rights in the invitation sheets.
String roleHint(KitRole role) => role == KitRole.view
    ? 'Сможет смотреть лекарства, места и сроки. Изменять ничего не сможет.'
    : 'Сможет добавлять и списывать лекарства, менять места и сроки. Удалить '
          'аптечку может только владелец.';

/// «сегодня в 14:20», «вчера в 18:40», «3 дня назад», «неделю назад».
String changeTime(DateTime at, DateTime now) {
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(at.year, at.month, at.day)).inDays;
  return days <= 1
      ? cloudSavedLabel(at, now)
      : agoLabel(at, now).replaceFirst(RegExp('^1 '), '');
}

/// Title of a row in «Недавние изменения».
String changeTitle(KitChange change) {
  final name = readableDrugName(change.medicine);
  return switch (change.kind) {
    KitChangeKind.added => 'Добавлено: $name',
    KitChangeKind.removed => 'Убрано: $name',
    KitChangeKind.moved =>
      change.detail.isEmpty
          ? 'Место не указано: $name'
          : 'Перенесено в «${change.detail}»: $name',
    KitChangeKind.stock => switch (writtenOff(change)) {
      final amount? => '$name: −$amount',
      null => 'Обновлён остаток: $name',
    },
    KitChangeKind.opened => 'Отмечено вскрытие: $name',
    KitChangeKind.edited => 'Изменено: $name',
  };
}

/// «2 таблетки» when the change took some away.
String? writtenOff(KitChange change) {
  if (change.kind != KitChangeKind.stock) return null;
  try {
    final detail = jsonDecode(change.detail) as Map;
    final (from, to) = (detail['from'], detail['to']);
    if (from is! int || to is! int || to >= from) return null;
    return quantityLabel(from - to, detail['unit'] as String? ?? '');
  } catch (_) {
    return null;
  }
}

/// «Ольга · вчера в 18:40», «Вы · неделю назад».
String changeSubtitle(KitChange change, String? me, DateTime now) =>
    '${changeAuthor(change, me)} · ${changeTime(change.at, now)}';

String changeAuthor(KitChange change, String? me) =>
    change.byId == me ? 'Вы' : change.byName ?? 'Бывший участник';

/// The last change of the package [medicineId].
KitChange? lastChangeOf(SharedKitSnapshot? kit, String medicineId) =>
    kit?.changes.where((item) => item.medicineId == medicineId).firstOrNull;

/// «Ольга: −2 таблетки вчера» on the package card and under the counter:
/// another person took some today or yesterday.
String? writeOffNote(
  SharedKitSnapshot? kit,
  String medicineId,
  String? me,
  DateTime now,
) {
  final change = lastChangeOf(kit, medicineId);
  if (change == null || change.byId == me) return null;
  final amount = writtenOff(change);
  final day = agoLabel(change.at, now);
  if (amount == null || (day != 'сегодня' && day != 'вчера')) return null;
  return '${changeAuthor(change, me)}: −$amount $day';
}

/// «Последнее изменение — Ольга, вчера в 18:40» in the list banner, if
/// another person made it.
String? lastChangeLabel(SharedKitSnapshot? kit, String? me, DateTime now) {
  final change = kit?.changes.firstOrNull;
  if (change == null || change.byId == me) return null;
  return 'Последнее изменение — ${changeAuthor(change, me)}, '
      '${changeTime(change.at, now)}';
}

/// «Может изменять · добавлено 4 лекарства».
String personSubtitle(KitPerson person) => person.added == 0
    ? person.role.label
    : '${person.role.label} · добавлено '
          '${russianCount(person.added, 'лекарство', 'лекарства', 'лекарств')}';

/// The text of the member's sheet (1695:25632).
String personDetails(KitPerson person, DateTime now) {
  final last = person.lastChangeAt;
  final parts = [
    if (person.added > 0)
      'добавлено '
          '${russianCount(person.added, 'лекарство', 'лекарства', 'лекарств')}',
    if (last != null) 'последнее изменение — ${changeTime(last, now)}',
  ];
  if (parts.isEmpty) return '';
  final text = parts.join(', ');
  return ' ${text[0].toUpperCase()}${text.substring(1)}.';
}

/// «Может изменять · ждём ответа, ссылка действует ещё 7 дней».
String inviteSubtitle(KitInvite invite, DateTime now) {
  final left = invite.expiresAt.difference(now);
  final days = (left.inMinutes / Duration.minutesPerDay).ceil();
  final term = days <= 1
      ? 'ещё меньше суток'
      : 'ещё ${russianCount(days, 'день', 'дня', 'дней')}';
  return '${invite.role.label} · ждём ответа, ссылка действует $term';
}

/// «Общий доступ» in the kit's menu: «Вы, Ольга и Сергей» for the owner,
/// «Владелец — Ольга, вы можете изменять», «Только просмотр, владелец —
/// Сергей» for a member.
String accessSummary(Pharmacy kit, SharedKitSnapshot? shared) {
  if (!kit.isOwn) {
    return kit.canEdit
        ? 'Владелец — ${kit.ownerLabel}, вы можете изменять'
        : 'Только просмотр, владелец — ${kit.ownerLabel}';
  }
  final names = [
    for (final person in shared?.members ?? const []) personName(person),
  ];
  if (names.isEmpty) {
    return shared != null && shared.invites.isNotEmpty
        ? 'Приглашение отправлено'
        : 'Только вы';
  }
  if (names.length > 3) {
    return 'Вы и ещё ${russianCount(names.length, 'участник', 'участника', 'участников')}';
  }
  return 'Вы${names.length == 1 ? '' : ', ${names.take(names.length - 1).join(', ')}'}'
      ' и ${names.last}';
}

/// The address an invitation opens. The token is in the fragment: browsers
/// do not send it to the web server. `/invite/` is the path the Android app
/// claims (AndroidManifest.xml).
String inviteLink(Uri origin, String token) =>
    '${origin.origin}/invite/#/invite/$token';
