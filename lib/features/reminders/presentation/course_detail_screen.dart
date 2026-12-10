import 'dart:convert';

import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/action_group.dart';
import 'package:aptechka/core/ui/app_alert.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_chip.dart';
import 'package:aptechka/core/ui/app_select.dart';
import 'package:aptechka/core/ui/status_banner.dart';
import 'package:aptechka/core/ui/switch_row.dart';
import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart';
import 'package:aptechka/features/inventory/presentation/widgets/package_photo_viewer.dart';
import 'package:aptechka/features/reminders/domain/course_form.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:aptechka/features/reminders/domain/treatment_course.dart';
import 'package:aptechka/features/reminders/domain/treatment_schedule.dart';
import 'package:aptechka/features/shell/presentation/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'course_editor_screen.dart' show showRepeatSheet;
import 'intake_actions.dart';
import 'treatment_shopping.dart';
import 'treatment_widgets.dart';
import 'widgets/today_widgets.dart';

String courseDates(TreatmentCourse c) =>
    '${shortDate(c.startsAt)}${c.endsAt == null ? ' · постоянно' : ' — ${shortDate(c.endsAt!)}'}';
String coursePerson(TreatmentCourse c) => c.person == 'Я'
    ? 'Для меня'
    : c.person == 'Мама'
    ? 'Для мамы'
    : c.person == 'Миша'
    ? 'Для Миши'
    : 'Для: ${c.person}';
List<IntakeRecord> courseRecords(AppState state, String id) {
  final ids = state.reminders
      .where((r) => r.courseId == id)
      .map((r) => r.id)
      .toSet();
  return state.intakeRecords.where((r) => ids.contains(r.reminderId)).toList();
}

String? stockWarning(AppState state, TreatmentCourse c) {
  final rs = TreatmentSchedule.courseReminders(state, c.id);
  for (final id in rs.map((r) => r.medicineId).toSet()) {
    final m = state.medicines.where((m) => m.id == id).firstOrNull;
    if (m == null) continue;
    final group = rs.where((r) => r.medicineId == id).toList();
    if (!stockCountsDoses(group, m)) continue;
    final from = treatmentDay(DateTime.now()).isBefore(c.startsAt)
        ? c.startsAt
        : treatmentDay(DateTime.now());
    final required = TreatmentSchedule.requiredStock(
      group,
      c.startsAt,
      c.endsAt ?? from.add(const Duration(days: 7)),
      from,
    );
    if (required > m.quantity) {
      return '${readableDrugName(m.name)}: '
          '${c.endsAt == null ? 'на 7 дней' : 'до конца курса'} нужно '
          '$required, в аптечке — ${amountLabel(m)}';
    }
  }
  return null;
}

class CourseDetailScreen extends ConsumerWidget {
  const CourseDetailScreen({required this.id, super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider).asData?.value;
    final c = state?.courses.where((c) => c.id == id).firstOrNull;
    if (c == null || state == null) {
      return TreatmentPage(
        title: 'Курс',
        children: const [TreatmentNote('Курс не найден')],
      );
    }
    final done = c.isCompletedAt(DateTime.now());
    final rs = TreatmentSchedule.courseReminders(state, id);
    final records = courseRecords(state, id);
    final taken = records.where((r) => r.status == IntakeStatus.taken).length;
    final skipped = records
        .where((r) => r.status == IntakeStatus.skipped)
        .length;
    final warning = stockWarning(state, c);
    final now = treatmentDay(DateTime.now());
    var ahead = 0;
    if (!done && c.endsAt != null) {
      for (
        var day = now;
        !day.isAfter(c.endsAt!);
        day = DateTime(day.year, day.month, day.day + 1)
      ) {
        ahead += TreatmentSchedule.forDay(
          state,
          day,
          courseId: id,
          history: true,
        ).where((s) => !s.marked).length;
      }
    }
    final controller = ref.read(appControllerProvider.notifier);
    final palette = context.palette;
    final recent = c.recentDays(now);
    return TreatmentPage(
      title: c.name,
      bottomBar: const AppNavigationBar(selectedIndex: 1),
      children: [
        if (done) ...[
          StatusBanner(
            tone: StatusBannerTone.ok,
            title:
                'Курс завершён${c.completedAt == null ? '' : ' ${shortDate(c.completedAt!)}'}',
            text:
                'Принято $taken из ${taken + skipped}. Если симптомы остались, '
                'обратитесь к врачу',
          ),
          const SizedBox(height: 16),
        ],
        TreatmentCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                done
                    ? 'Завершён'
                    : c.status == CourseStatus.paused
                    ? 'На паузе'
                    : c.durationDays == null
                    ? 'Постоянный курс'
                    : now.isBefore(c.startsAt)
                    ? 'Начнётся ${shortDate(c.startsAt)}'
                    : 'День ${c.dayNumber(now)} из ${c.durationDays}',
                style: AppTypography.bodyMedium.copyWith(
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              TreatmentNote('${coursePerson(c)} · ${courseDates(c)}'),
              if (c.durationDays != null) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: c.dayNumber(now) / c.durationDays!,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                  color: palette.brandPrimary,
                  backgroundColor: palette.background,
                ),
              ],
              const SizedBox(height: 12),
              Row(
                spacing: 8,
                children: [
                  for (final (n, label, color) in [
                    (taken, 'принято', palette.success),
                    (skipped, 'пропущено', palette.fail),
                    if (c.endsAt != null)
                      (ahead, 'впереди', palette.textPrimary),
                  ])
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: palette.background,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$n',
                              style: AppTypography.bodyLarge.copyWith(
                                color: n == 0 ? palette.textPrimary : color,
                              ),
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                style: AppTypography.caption.copyWith(
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        TreatmentSection(
          'Препараты',
          children: [
            for (final mid in rs.map((r) => r.medicineId).toSet())
              CourseDrugCard(
                state: state,
                reminders: rs.where((r) => r.medicineId == mid).toList(),
              ),
            if (!done && warning != null)
              StatusBanner(
                tone: StatusBannerTone.warning,
                title: 'Не хватит на курс',
                text: warning,
                actionLabel: 'Добавить в покупки',
                onAction: () => showTreatmentShopping(
                  context,
                  ref,
                  rs.map((r) => r.medicineId),
                ),
              ),
          ],
        ),
        if (c.prescription case final prescription?)
          TreatmentSection(
            'Назначение',
            children: [
              ActionGroup(
                radius: AppRadius.md,
                children: [
                  ActionRow(
                    title: 'Фото назначения',
                    onTap: () => showPrescription(context, prescription),
                  ),
                ],
              ),
            ],
          ),
        if (recent.isNotEmpty)
          TreatmentSection(
            'Последние дни',
            trailing: AppLinkButton(
              label: 'Вся история',
              small: true,
              onPressed: () => context.push(AppRoutes.courseHistory(id)),
            ),
            children: [
              ActionGroup(
                radius: AppRadius.md,
                children: [
                  for (final day in recent)
                    _DayRow(
                      day: day,
                      daysAgo: treatmentDaysBetween(day, now),
                      slots: TreatmentSchedule.forDay(
                        state,
                        day,
                        courseId: id,
                        history: true,
                      ),
                      onTap: () => context.push(AppRoutes.courseHistory(id)),
                    ),
                ],
              ),
            ],
          ),
        if (!done) ...[
          TreatmentSection(
            'Напоминания',
            children: [
              SwitchRow(
                title: 'Напоминать о приёме',
                value: c.notifications,
                onChanged: (v) => treatmentAction(
                  context,
                  () => controller.updateCourse(c.copyWith(notifications: v)),
                ),
              ),
              if (c.notifications)
                AppSelect(
                  small: true,
                  label: 'Повтор',
                  value: repeatLabel(c.repeatMinutes),
                  onTap: () async {
                    final v = await showRepeatSheet(context, c.repeatMinutes);
                    if (v == null || !context.mounted) return;
                    await treatmentAction(
                      context,
                      () =>
                          controller.updateCourse(c.copyWith(repeatMinutes: v)),
                    );
                  },
                ),
              ActionGroup(
                radius: AppRadius.md,
                children: [
                  ActionRow(
                    title: 'Как выглядит напоминание',
                    onTap: () =>
                        context.push(AppRoutes.notificationPreview(id)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),
          AppButton.secondary(
            label: 'Изменить курс',
            onPressed: () => context.push(AppRoutes.treatmentEdit(id)),
          ),
          const SizedBox(height: 8),
          AppButton.secondary(
            label: c.status == CourseStatus.paused
                ? 'Продолжить'
                : 'Приостановить',
            onPressed: () => treatmentAction(
              context,
              () => controller.updateCourse(
                c.copyWith(
                  status: c.status == CourseStatus.paused
                      ? CourseStatus.active
                      : CourseStatus.paused,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          AppTextButton(
            label: 'Завершить курс',
            color: palette.fail,
            onPressed: () async {
              final confirmed = await showAppAlert(
                context: context,
                title: 'Завершить курс?',
                message: 'Напоминания остановятся. История приёмов сохранится',
                confirmLabel: 'Завершить',
              );
              if (!confirmed || !context.mounted) return;
              await treatmentAction(
                context,
                () => controller.updateCourse(
                  c.copyWith(
                    status: CourseStatus.completed,
                    completedAt: DateTime.now(),
                  ),
                ),
              );
            },
          ),
        ] else ...[
          const SizedBox(height: 24),
          AppButton.secondary(
            label: 'Повторить курс',
            onPressed: () => context.push(AppRoutes.treatmentRepeat(id)),
          ),
          const SizedBox(height: 8),
          AppTextButton(
            label: 'Удалить курс',
            color: palette.fail,
            onPressed: () async {
              final confirmed = await showAppAlert(
                context: context,
                title: 'Удалить курс?',
                message: 'Курс и его история приёмов удалятся',
                confirmLabel: 'Удалить',
              );
              if (!confirmed || !context.mounted) return;
              await treatmentAction(context, () => controller.deleteCourse(id));
              if (context.mounted) context.go(AppRoutes.reminders);
            },
          ),
        ],
      ],
    );
  }
}

/// A day of «Последние дни»: a dot per intake and «2 из 3».
class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.day,
    required this.daysAgo,
    required this.slots,
    required this.onTap,
  });
  final DateTime day;
  final int daysAgo;
  final List<TreatmentIntake> slots;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final prefix = switch (daysAgo) {
      0 => 'Сегодня, ',
      1 => 'Вчера, ',
      _ => '',
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '$prefix${shortDate(day)}',
                style: AppTypography.bodySmall.copyWith(
                  color: palette.textPrimary,
                ),
              ),
            ),
            for (final slot in slots.take(7))
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(right: 4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: switch (slot.record?.status) {
                    IntakeStatus.taken => palette.success,
                    IntakeStatus.skipped => palette.fail,
                    _ => palette.divider,
                  },
                ),
              ),
            const SizedBox(width: 4),
            TreatmentNote(
              '${slots.where((s) => s.marked).length} из ${slots.length}',
            ),
          ],
        ),
      ),
    );
  }
}

/// A drug of the course (1864:29268): the name, the schedule, the stock and,
/// in the form, «Изменить схему» and «Убрать».
class CourseDrugCard extends StatelessWidget {
  const CourseDrugCard({
    required this.state,
    required this.reminders,
    this.onEdit,
    this.onRemove,
    super.key,
  });
  final AppState state;
  final List<MedicationReminder> reminders;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final id = reminders.first.medicineId;
    final m = state.medicines.where((m) => m.id == id).firstOrNull;
    if (m == null) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.fromLTRB(16, 16, 16, onEdit == null ? 16 : 4),
      decoration: BoxDecoration(
        color: palette.surfaceCard,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            medicineTitle(m),
            style: AppTypography.bodyMedium.copyWith(
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          TreatmentNote(
            '${regimenLines(reminders)}\n'
            'В аптечке: ${amountLabel(m).toLowerCase()}',
          ),
          if (onEdit != null)
            Wrap(
              spacing: 24,
              children: [
                AppLinkButton(
                  label: 'Изменить схему',
                  small: true,
                  onPressed: onEdit,
                ),
                AppLinkButton(
                  label: 'Убрать',
                  small: true,
                  onPressed: onRemove,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// «1 таблетка · каждый день» and «08:00, 13:00 · после еды».
String regimenLines(List<MedicationReminder> reminders) {
  final r = reminders.first;
  return [
    '${r.dose} · ${frequencyLabel(r)}',
    [
      reminders.map((r) => r.timeLabel).join(', '),
      if (r.condition.isNotEmpty) r.condition,
    ].join(' · '),
  ].join('\n');
}

String frequencyLabel(MedicationReminder r) => switch (r.frequency) {
  IntakeFrequency.daily => 'каждый день',
  IntakeFrequency.alternate => 'через день',
  IntakeFrequency.weekdays =>
    r.weekdays
        .map((d) => const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'][d - 1])
        .join(', '),
  IntakeFrequency.cycles =>
    '${daysLabel(r.cycleDays)} приём, ${daysLabel(r.breakDays)} перерыв',
};

/// «Назначение / Фото» (1880:30176): the same viewer as a package photo.
Future<void> showPrescription(BuildContext context, String uri) =>
    showPackagePhoto(
      context,
      image: MemoryImage(base64Decode(uri.split(',').last)),
      name: 'Назначение врача',
      caption: 'Видите только вы',
      semanticLabel: 'Фото назначения врача',
    );

class CourseHistoryScreen extends ConsumerStatefulWidget {
  const CourseHistoryScreen({required this.id, super.key});
  final String id;
  @override
  ConsumerState<CourseHistoryScreen> createState() => _CourseHistoryState();
}

class _CourseHistoryState extends ConsumerState<CourseHistoryScreen> {
  String filter = 'Все';
  int days = 30;
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider).asData?.value;
    final c = state?.courses.where((c) => c.id == widget.id).firstOrNull;
    if (state == null || c == null) {
      return const TreatmentPage(
        title: 'История приёмов',
        children: [TreatmentNote('Курс не найден')],
      );
    }
    final rs = state.reminders.where((r) => r.courseId == c.id).toList();
    final names = state.medicines
        .where((m) => rs.any((r) => r.medicineId == m.id))
        .map((m) => m.name)
        .toList();
    final end = c.endsAt != null && c.endsAt!.isBefore(DateTime.now())
        ? c.endsAt!
        : treatmentDay(DateTime.now());
    final length = treatmentDaysBetween(c.startsAt, end) + 1;
    return TreatmentPage(
      title: 'История приёмов',
      bottomBar: const AppNavigationBar(selectedIndex: 1),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            spacing: 8,
            children: [
              for (final value in {'Все', 'Пропущенные', ...names})
                AppChip(
                  label: readableDrugName(value),
                  selected: value == filter,
                  onTap: () => setState(() => filter = value),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const TreatmentNote('Нажмите на приём, чтобы изменить отметку'),
        for (var i = 0; i < length && i < days; i++)
          Builder(
            builder: (context) {
              final date = DateTime(end.year, end.month, end.day - i);
              final slots =
                  TreatmentSchedule.forDay(
                        state,
                        date,
                        courseId: c.id,
                        history: true,
                      )
                      .where(
                        (s) =>
                            filter == 'Все' ||
                            filter == 'Пропущенные' &&
                                s.record?.status == IntakeStatus.skipped ||
                            s.medicine.name == filter,
                      )
                      .toList();
              if (slots.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TreatmentSection(
                    shortDate(date),
                    children: [
                      for (final s in slots)
                        IntakeRow(
                          intake: s,
                          history: true,
                          onTap: () => showIntakeAction(context, ref, s),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        if (length <= 0)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: TreatmentNote('Приёмы ещё не начались'),
          ),
        if (length > days)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: AppButton.secondary(
              label: 'Показать ещё',
              onPressed: () => setState(() => days += 30),
            ),
          ),
      ],
    );
  }
}
