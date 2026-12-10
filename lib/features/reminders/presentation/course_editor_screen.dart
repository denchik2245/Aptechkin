import 'dart:convert';

import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/action_group.dart';
import 'package:aptechka/core/ui/app_alert.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_chip.dart';
import 'package:aptechka/core/ui/app_field.dart';
import 'package:aptechka/core/ui/app_select.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/date_time_sheets.dart';
import 'package:aptechka/core/ui/form_section.dart';
import 'package:aptechka/core/ui/input_sheets.dart';
import 'package:aptechka/core/ui/status_banner.dart';
import 'package:aptechka/core/ui/switch_row.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/reminders/domain/course_form.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:aptechka/features/reminders/domain/treatment_course.dart';
import 'package:aptechka/features/reminders/domain/treatment_schedule.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import 'course_detail_screen.dart';
import 'medicine_picker_sheet.dart';
import 'regimen_editor_screen.dart';
import 'treatment_shopping.dart';
import 'treatment_widgets.dart';

class CourseEditorScreen extends ConsumerStatefulWidget {
  const CourseEditorScreen({this.editId, this.repeatId, super.key});
  final String? editId, repeatId;
  @override
  ConsumerState<CourseEditorScreen> createState() => _CourseEditorState();
}

class _CourseEditorState extends ConsumerState<CourseEditorScreen> {
  final name = TextEditingController();
  final scroll = ScrollController();
  bool nameMissing = false;
  final uuid = const Uuid();
  late String id;
  int step = 0;
  String person = 'Я';
  DateTime start = treatmentDay(DateTime.now());
  int? duration = 7;
  String? prescription;
  bool notifications = true,
      stockAlert = true,
      notifyFamily = false,
      saving = false,
      initialized = false;
  int repeatMinutes = 10;
  String visibility = 'Только я';
  List<MedicationReminder> reminders = [];
  // «Я» and the people of existing courses (initState); others via «+ Добавить».
  final people = <String>{'Я'};
  TreatmentCourse? original;
  @override
  void initState() {
    super.initState();
    id = widget.editId ?? uuid.v4();
  }

  @override
  void dispose() {
    name.dispose();
    scroll.dispose();
    super.dispose();
  }

  TreatmentCourse get draft => TreatmentCourse(
    id: id,
    name: name.text.trim(),
    person: person,
    startsAt: start,
    durationDays: duration,
    notifications: notifications,
    repeatMinutes: repeatMinutes,
    stockAlert: stockAlert,
    notifyFamily: notifyFamily,
    visibility: visibility,
    prescription: prescription,
    status: original?.status ?? CourseStatus.active,
    completedAt: original?.completedAt,
  );
  void initialize(AppState state) {
    if (initialized) return;
    initialized = true;
    people.addAll(state.courses.map((c) => c.person));
    final source = state.courses
        .where((c) => c.id == (widget.editId ?? widget.repeatId))
        .firstOrNull;
    if (source == null) return;
    original = widget.editId != null ? source : null;
    name.text = source.name;
    person = source.person;
    start = widget.editId != null
        ? source.startsAt
        : treatmentDay(DateTime.now());
    duration = source.durationDays;
    prescription = source.prescription;
    notifications = source.notifications;
    repeatMinutes = source.repeatMinutes;
    stockAlert = source.stockAlert;
    notifyFamily = source.notifyFamily;
    visibility = source.visibility;
    reminders = TreatmentSchedule.courseReminders(state, source.id)
        .map(
          (r) => r.copyWith(
            id: widget.repeatId != null ? uuid.v4() : r.id,
            courseId: id,
          ),
        )
        .toList();
  }

  /// Every step starts from its top.
  void goTo(int value) {
    setState(() => step = value);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void toast(String text) => showAppToast(context, text, bottomOffset: 24);

  Future<void> leave() async {
    if (step > 0) {
      goTo(step - 1);
      return;
    }
    if (name.text.isEmpty && reminders.isEmpty && prescription == null ||
        await showAppAlert(
          context: context,
          title: 'Выйти без сохранения?',
          message: widget.editId == null
              ? 'Курс не появится в списке'
              : 'Изменения курса не сохранятся',
          confirmLabel: 'Выйти',
          cancelLabel: 'Остаться',
        )) {
      if (mounted) {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AppRoutes.reminders);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider).asData?.value;
    if (state == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    initialize(state);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) leave();
      },
      child: TreatmentPage(
        title: widget.editId == null ? 'Новый курс' : 'Изменить курс',
        onBack: leave,
        controller: scroll,
        children: [
          TreatmentNote(
            'Шаг ${step + 1} из 3 · ${const ['Основное', 'Препараты', 'Напоминания'][step]}',
          ),
          const SizedBox(height: 8),
          Row(
            spacing: 4,
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: i <= step
                          ? context.palette.brandPrimary
                          : context.palette.buttonSecondary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
          ),
          if (step == 0) ...basic(),
          if (step == 1) ...medicines(state),
          if (step == 2) ...settings(state),
          const SizedBox(height: 24),
          AppButton(
            label: step < 2
                ? 'Далее'
                : widget.editId == null
                ? 'Создать курс'
                : 'Сохранить курс',
            onPressed: saving || step == 1 && reminders.isEmpty ? null : next,
          ),
        ],
      ),
    );
  }

  Future<void> addPerson() async {
    final result = await showTextSheet(
      context,
      title: 'Для кого курс',
      label: 'Имя',
      actionLabel: 'Добавить',
      caption: 'Например: «Мама», «Миша»',
    );
    if (result == null || !mounted) return;
    setState(() {
      people.add(result);
      person = result;
    });
  }

  Future<void> pickStart() async {
    final now = DateTime.now();
    final result = await showDateSheet(
      context,
      title: 'Начало курса',
      initial: start,
      first: DateTime(2020),
      last: DateTime(now.year + 10, 12, 31),
    );
    if (result != null && mounted) setState(() => start = result);
  }

  Future<void> pickDuration() async {
    final value = await showNumberSheet(
      context,
      title: 'Свой срок',
      label: 'Сколько дней',
      initial: duration ?? 7,
      min: 1,
      max: 3650,
    );
    if (value != null && mounted) setState(() => duration = value);
  }

  List<Widget> basic() {
    const usual = [5, 7, 10, 14];
    final custom = duration != null && !usual.contains(duration);
    final end = draft.endsAt;
    return [
      TreatmentSection(
        'Для кого',
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final value in people)
                AppChip(
                  label: value,
                  selected: value == person,
                  onTap: () => setState(() => person = value),
                ),
              AppChip(label: '+ Добавить', selected: false, onTap: addPerson),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: AppField(
              label: 'Название курса',
              controller: name,
              required: true,
              placeholderWhenEmpty: true,
              maxLength: 80,
              error: nameMissing,
              onChanged: (_) {
                if (nameMissing) setState(() => nameMissing = false);
              },
            ),
          ),
          FieldCaption(
            nameMissing ? 'Введите название курса' : 'Например, «Простуда»',
            error: nameMissing,
          ),
        ],
      ),
      TreatmentSection(
        'Срок',
        children: [
          AppSelect(
            small: true,
            label: 'Начало',
            value: shortDate(start),
            onTap: pickStart,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final days in usual)
                AppChip(
                  label: daysLabel(days),
                  selected: duration == days,
                  onTap: () => setState(() => duration = days),
                ),
              AppChip(
                label: custom ? daysLabel(duration!) : 'Свой срок',
                selected: custom,
                onTap: pickDuration,
              ),
              AppChip(
                label: 'Без окончания',
                selected: duration == null,
                onTap: () => setState(() => duration = null),
              ),
            ],
          ),
          TreatmentNote(
            end == null
                ? 'Напоминания будут приходить, пока вы не завершите курс'
                : 'Последний день — ${shortDate(end)} включительно',
          ),
        ],
      ),
      TreatmentSection(
        'Назначение · необязательно',
        children: [
          ActionGroup(
            radius: AppRadius.md,
            children: [
              if (prescription == null)
                ActionRow(
                  title: 'Прикрепить фото',
                  subtitle: 'Чтобы назначение врача не потерялось',
                  onTap: attach,
                )
              else ...[
                ActionRow(
                  title: 'Фото назначения',
                  subtitle: 'Открыть',
                  trailing: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: Image.memory(
                      base64Decode(prescription!.split(',').last),
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) =>
                          const SizedBox.square(dimension: 48),
                    ),
                  ),
                  onTap: () => showPrescription(context, prescription!),
                ),
                ActionRow(title: 'Заменить фото', onTap: attach),
                ActionRow(
                  title: 'Удалить фото',
                  destructive: true,
                  onTap: () => setState(() => prescription = null),
                ),
              ],
            ],
          ),
        ],
      ),
    ];
  }

  Future<void> attach() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Фотографии',
            extensions: ['jpg', 'jpeg', 'png', 'webp'],
            mimeTypes: ['image/jpeg', 'image/png', 'image/webp'],
            uniformTypeIdentifiers: [
              'public.jpeg',
              'public.png',
              'org.webmproject.webp',
            ],
          ),
        ],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 4 * 1024 * 1024) {
        if (mounted) {
          toast('Выберите фото размером до 4 МБ');
        }
        return;
      }
      final codec = await decodeImageFromList(bytes);
      codec.dispose();
      final extension = file.name.split('.').last.toLowerCase();
      final mime = extension == 'png'
          ? 'image/png'
          : extension == 'webp'
          ? 'image/webp'
          : 'image/jpeg';
      if (mounted) {
        setState(
          () => prescription = 'data:$mime;base64,${base64Encode(bytes)}',
        );
      }
    } catch (_) {
      if (mounted) {
        toast('Не удалось открыть фото. Выберите JPG или PNG');
      }
    }
  }

  List<Widget> medicines(AppState state) {
    final ids = reminders.map((r) => r.medicineId).toSet();
    final warning = stockWarning(
      state.copyWith(
        reminders: [
          ...state.reminders.where((r) => r.courseId != id),
          ...reminders,
        ],
      ),
      draft,
    );
    return [
      TreatmentSection(
        ids.isEmpty ? 'Препараты' : 'Препараты · ${ids.length}',
        children: [
          if (ids.isEmpty)
            const TreatmentNote(
              'Добавьте препараты из аптечки и укажите, как их принимать',
            ),
          for (final mid in ids)
            CourseDrugCard(
              state: state,
              reminders: reminders.where((r) => r.medicineId == mid).toList(),
              onEdit: () => editDrug(state, mid),
              onRemove: () => setState(
                () => reminders.removeWhere((r) => r.medicineId == mid),
              ),
            ),
          if (warning != null)
            StatusBanner(
              tone: StatusBannerTone.warning,
              title: 'Не хватит на курс',
              text: warning,
              actionLabel: 'Добавить в покупки',
              onAction: () => showTreatmentShopping(context, ref, ids),
            ),
          AppButton.secondary(
            label: 'Добавить препарат',
            onPressed: () => addDrug(state),
          ),
        ],
      ),
    ];
  }

  Future<void> addDrug(AppState state) async {
    final pick = await showMedicinePicker(
      context,
      state: state,
      title: 'Добавить препарат',
      canAdd: true,
    );
    if (pick == null || !mounted) return;
    final medicine = pick.medicine;
    if (medicine == null) {
      context.push(AppRoutes.medicineSelect);
      return;
    }
    await editDrug(state, medicine.id);
  }

  /// Opens «Схема приёма» of a drug: a new one or one already in the course.
  Future<void> editDrug(AppState state, String mid) async {
    final m = state.medicines.where((m) => m.id == mid).firstOrNull;
    if (m == null) return;
    final result = await Navigator.of(context).push<List<MedicationReminder>>(
      MaterialPageRoute(
        builder: (_) => RegimenEditorScreen(
          medicine: m,
          course: draft,
          existing: reminders.where((r) => r.medicineId == mid).toList(),
        ),
      ),
    );
    if (result == null || !mounted) return;
    // «Схема приёма» may have changed the drug to one already in the course.
    final replaced = {mid, ...result.map((r) => r.medicineId)};
    setState(
      () => reminders = [
        ...reminders.where((r) => !replaced.contains(r.medicineId)),
        ...result,
      ],
    );
  }

  List<Widget> settings(AppState state) {
    final palette = context.palette;
    return [
      const SizedBox(height: 24),
      TreatmentCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              name.text.trim(),
              style: AppTypography.bodyLarge.copyWith(
                color: palette.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            TreatmentNote('${coursePerson(draft)} · ${courseDates(draft)}'),
            for (final mid in reminders.map((r) => r.medicineId).toSet())
              if (state.medicines.where((m) => m.id == mid).firstOrNull
                  case final m?) ...[
                const SizedBox(height: 12),
                Text(
                  medicineTitle(m),
                  style: AppTypography.bodyMedium.copyWith(
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                TreatmentNote(
                  regimenLines(
                    reminders.where((r) => r.medicineId == mid).toList(),
                  ),
                ),
              ],
          ],
        ),
      ),
      TreatmentSection(
        'Напоминания',
        children: [
          SwitchRow(
            title: 'Напоминать о приёме',
            value: notifications,
            onChanged: (v) => setState(() => notifications = v),
          ),
          if (notifications)
            AppSelect(
              small: true,
              label: 'Повтор',
              value: repeatLabel(repeatMinutes),
              onTap: () async {
                final v = await showRepeatSheet(context, repeatMinutes);
                if (v != null && mounted) setState(() => repeatMinutes = v);
              },
            ),
          SwitchRow(
            title: 'Предупредить о запасе',
            value: stockAlert,
            onChanged: (v) => setState(() => stockAlert = v),
          ),
          TreatmentNote(
            duration == null
                ? 'Напомним, если запаса осталось меньше чем на 7 дней'
                : 'Напомним, если запаса не хватит до конца курса',
          ),
        ],
      ),
      // «Близкие» (notify on a missed intake, who sees the course) come with
      // shared access; until then the fields are kept as they are, not shown.
    ];
  }

  Future<void> next() async {
    if (step == 0) {
      if (name.text.trim().isEmpty) {
        setState(() => nameMissing = true);
        await scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
        return;
      }
      FocusScope.of(context).unfocus();
      goTo(1);
      return;
    }
    if (step == 1) {
      goTo(2);
      return;
    }
    setState(() => saving = true);
    try {
      await ref
          .read(appControllerProvider.notifier)
          .saveCourse(draft, reminders);
      if (mounted) context.go(AppRoutes.course(id));
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        toast('Не удалось сохранить курс. Проверьте препараты');
      }
    }
  }
}

/// «Повтор»: how soon to remind again about an unmarked intake.
Future<int?> showRepeatSheet(BuildContext context, int current) =>
    showChoiceSheet<int>(
      context,
      title: 'Повтор',
      values: repeatChoices,
      selected: current,
      label: repeatLabel,
    );
