import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_chip.dart';
import 'package:aptechka/core/ui/app_field.dart';
import 'package:aptechka/core/ui/app_select.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/date_time_sheets.dart';
import 'package:aptechka/core/ui/input_sheets.dart';
import 'package:aptechka/core/ui/radio_card.dart';
import 'package:aptechka/core/ui/status_banner.dart';
import 'package:aptechka/core/ui/stock_control.dart';
import 'package:aptechka/core/ui/weekday_row.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart';
import 'package:aptechka/features/inventory/presentation/widgets/catalog_item.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/reminders/domain/course_form.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:aptechka/features/reminders/domain/treatment_course.dart';
import 'package:aptechka/features/reminders/domain/treatment_schedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'medicine_picker_sheet.dart';
import 'treatment_widgets.dart';

const _frequencies = {
  IntakeFrequency.daily: ('Каждый день', 'В одно и то же время'),
  IntakeFrequency.alternate: (
    'Через день',
    'Один день — приём, следующий — нет',
  ),
  IntakeFrequency.weekdays: ('По дням недели', 'Например, пн, ср и пт'),
  IntakeFrequency.cycles: ('Циклами', 'Столько-то дней приём, потом перерыв'),
};

const _conditions = [
  'До еды',
  'Во время еды',
  'После еды',
  'Независимо от еды',
];

String _capital(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// «Схема приёма» of one drug (1186:21995). Returns its reminders, one per
/// time of the day.
class RegimenEditorScreen extends ConsumerStatefulWidget {
  const RegimenEditorScreen({
    required this.medicine,
    required this.course,
    required this.existing,
    super.key,
  });
  final Medicine medicine;
  final TreatmentCourse course;
  final List<MedicationReminder> existing;

  @override
  ConsumerState<RegimenEditorScreen> createState() => _RegimenEditorState();
}

class _RegimenEditorState extends ConsumerState<RegimenEditorScreen> {
  late Medicine medicine = widget.medicine;
  late String unit = defaultDoseUnit(medicine);
  int amount = 1, cycleDays = 60, breakDays = 30;
  String condition = 'После еды';
  final hint = TextEditingController();
  IntakeFrequency frequency = IntakeFrequency.daily;
  Set<int> weekdays = {1, 3, 5};

  /// Minutes of the day, in order.
  List<int> times = [8 * 60];
  int? duration;

  @override
  void initState() {
    super.initState();
    final r = widget.existing.firstOrNull;
    if (r == null) return;
    amount = r.amount;
    if (r.unit.isNotEmpty) unit = unitSingular(r.unit);
    condition = r.condition.isEmpty
        ? 'Независимо от еды'
        : _capital(r.condition);
    hint.text = r.hint;
    frequency = r.frequency;
    weekdays = r.weekdays.toSet();
    cycleDays = r.cycleDays;
    breakDays = r.breakDays;
    duration = r.durationDays;
    times = {for (final r in widget.existing) r.hour * 60 + r.minute}.toList()
      ..sort();
  }

  @override
  void dispose() {
    hint.dispose();
    super.dispose();
  }

  List<MedicationReminder> get result => [
    for (final time in times)
      MedicationReminder(
        id:
            widget.existing
                .where((r) => r.hour * 60 + r.minute == time)
                .firstOrNull
                ?.id ??
            const Uuid().v4(),
        medicineId: medicine.id,
        courseId: widget.course.id,
        hour: time ~/ 60,
        minute: time % 60,
        dose: quantityLabel(amount, unit),
        amount: amount,
        unit: unit,
        condition: condition.toLowerCase(),
        hint: hint.text.trim(),
        enabled: true,
        frequency: frequency,
        weekdays: weekdays.toList()..sort(),
        cycleDays: cycleDays,
        breakDays: breakDays,
        durationDays: duration,
      ),
  ];

  String _timeLabel(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';

  void _toast(String text) => showAppToast(context, text, bottomOffset: 24);

  Future<void> _changeMedicine() async {
    final pick = await showMedicinePicker(
      context,
      state: ref.read(appControllerProvider).requireValue,
      title: 'Заменить препарат',
    );
    final chosen = pick?.medicine;
    if (chosen == null || chosen.id == medicine.id || !mounted) return;
    setState(() {
      medicine = chosen;
      unit = defaultDoseUnit(chosen);
    });
  }

  Future<void> _pickNumber(
    String title,
    String label,
    int value,
    int max,
    ValueChanged<int> update,
  ) async {
    final picked = await showNumberSheet(
      context,
      title: title,
      label: label,
      initial: value,
      min: 1,
      max: max,
    );
    if (picked != null && mounted) setState(() => update(picked));
  }

  Future<void> _pickUnit() async {
    final picked = await showChoiceSheet<String>(
      context,
      title: 'Единица',
      values: doseUnits(medicine, unit),
      selected: unit,
      label: (value) => value == 'мл' ? value : _capital(value),
    );
    if (picked != null && mounted) setState(() => unit = picked);
  }

  /// Changes [current] or, without it, adds a time.
  Future<void> _pickTime([int? current]) async {
    final initial = current ?? nextIntakeMinutes(times);
    final picked = await showTimeSheet(
      context,
      title: 'Время приёма',
      initial: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
      onRemove: current == null || times.length == 1
          ? null
          : () => setState(() => times.remove(current)),
    );
    if (picked == null || !mounted) return;
    final time = picked.hour * 60 + picked.minute;
    if (time == current) return;
    if (times.contains(time)) {
      _toast('Приём в ${_timeLabel(time)} уже есть');
      return;
    }
    setState(
      () => times = [
        for (final value in times)
          if (value != current) value,
        time,
      ]..sort(),
    );
  }

  Future<void> _pickDuration() async {
    const usual = [0, 5, 7, 10, 14, 30];
    const own = -1;
    final picked = await showChoiceSheet<int>(
      context,
      title: 'Сколько принимать',
      values: const [...usual, own],
      selected: duration == null
          ? 0
          : usual.contains(duration)
          ? duration
          : own,
      label: (value) => switch (value) {
        0 => 'Весь курс',
        own => 'Свой срок',
        _ => daysLabel(value),
      },
    );
    if (picked == null || !mounted) return;
    if (picked == own) {
      await _pickNumber(
        'Свой срок',
        'Сколько дней',
        duration ?? 7,
        3650,
        (value) => duration = value,
      );
    } else {
      setState(() => duration = picked == 0 ? null : picked);
    }
  }

  void _save() {
    if (frequency == IntakeFrequency.weekdays && weekdays.isEmpty) {
      _toast('Выберите хотя бы один день недели');
      return;
    }
    Navigator.pop(context, result);
  }

  /// Whether the package lasts for the course.
  Widget _stock() {
    final reminders = result;
    final start = widget.course.startsAt;
    final courseEnd = widget.course.endsAt;
    final ownEnd = duration == null
        ? null
        : DateTime(start.year, start.month, start.day + duration! - 1);
    // A drug never outlasts its course.
    final end =
        ownEnd == null || courseEnd != null && courseEnd.isBefore(ownEnd)
        ? courseEnd
        : ownEnd;
    final stock = amountLabel(medicine);
    if (!stockCountsDoses(reminders, medicine)) {
      return StatusBanner(
        tone: StatusBannerTone.info,
        title: 'Запас не рассчитан',
        text: medicine.tracksStock
            ? 'В аптечке: ${stock.toLowerCase()}. Доза и остаток считаются '
                  'по-разному'
            : 'Остаток этого лекарства не учитывается',
      );
    }
    if (end == null) {
      return StatusBanner(
        tone: StatusBannerTone.info,
        title: 'В аптечке $stock',
        text: 'У курса нет даты окончания, поэтому общий запас не считаем',
      );
    }
    final needed = TreatmentSchedule.requiredStock(
      reminders,
      start,
      end,
      start,
    );
    final missing = needed - medicine.quantity;
    return StatusBanner(
      tone: missing > 0 ? StatusBannerTone.warning : StatusBannerTone.ok,
      title: missing > 0
          ? 'Не хватает: ${quantityLabel(missing, medicine.unit)}'
          : 'Запаса хватит на весь курс',
      text: 'Нужно $needed, в аптечке — $stock',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider).requireValue;
    final courseDays = widget.course.durationDays;
    return TreatmentPage(
      title: 'Схема приёма',
      onBack: () => Navigator.pop(context),
      children: [
        CatalogListItem.package(
          package: medicine,
          title: medicineTitle(medicine),
          details: medicinePickDetails(state, medicine, DateTime.now()),
          onTap: _changeMedicine,
        ),
        TreatmentSection(
          'Доза за один приём',
          children: [
            StockCounter(
              title: 'Разовая доза',
              value: quantityLabel(amount, unit),
              caption: 'Количество из назначения',
              onMinus: amount > 1 ? () => setState(() => amount--) : null,
              onPlus: amount < 100 ? () => setState(() => amount++) : null,
              onValueTap: () => _pickNumber(
                'Разовая доза',
                'Количество',
                amount,
                100,
                (value) => amount = value,
              ),
            ),
            AppSelect(
              small: true,
              label: 'Единица',
              value: unit.isEmpty ? null : unit,
              onTap: _pickUnit,
            ),
          ],
        ),
        TreatmentSection(
          'Как часто',
          children: [
            for (final MapEntry(key: value, value: (title, subtitle))
                in _frequencies.entries)
              RadioCard(
                title: title,
                subtitle: subtitle,
                selected: value == frequency,
                onTap: () => setState(() => frequency = value),
              ),
          ],
        ),
        if (frequency == IntakeFrequency.weekdays)
          TreatmentSection(
            'Дни приёма',
            children: [
              WeekdayRow(
                selected: weekdays,
                onTap: (day) => setState(
                  () => weekdays.contains(day)
                      ? weekdays.remove(day)
                      : weekdays.add(day),
                ),
              ),
            ],
          ),
        if (frequency == IntakeFrequency.cycles)
          TreatmentSection(
            'Цикл',
            children: [
              AppSelect(
                small: true,
                label: 'Принимать',
                value: daysLabel(cycleDays),
                onTap: () => _pickNumber(
                  'Принимать',
                  'Сколько дней',
                  cycleDays,
                  365,
                  (value) => cycleDays = value,
                ),
              ),
              AppSelect(
                small: true,
                label: 'Перерыв',
                value: daysLabel(breakDays),
                onTap: () => _pickNumber(
                  'Перерыв',
                  'Сколько дней',
                  breakDays,
                  365,
                  (value) => breakDays = value,
                ),
              ),
            ],
          ),
        TreatmentSection(
          'Время',
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final time in times)
                  AppChip(
                    label: _timeLabel(time),
                    selected: false,
                    onTap: () => _pickTime(time),
                  ),
                if (times.length < 12)
                  AppChip(label: '+ Время', selected: false, onTap: _pickTime),
              ],
            ),
          ],
        ),
        TreatmentSection(
          'Условие',
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final value in _conditions)
                  AppChip(
                    label: value,
                    selected: value == condition,
                    onTap: () => setState(() => condition = value),
                  ),
              ],
            ),
            AppField(
              label: 'Подсказка · необязательно',
              controller: hint,
              placeholderWhenEmpty: true,
              maxLength: 200,
            ),
            const TreatmentNote('Например, «Запить стаканом воды»'),
          ],
        ),
        TreatmentSection(
          'Сколько принимать',
          children: [
            AppSelect(
              small: true,
              label: 'Длительность',
              value: duration != null
                  ? daysLabel(duration!)
                  : courseDays == null
                  ? 'Весь курс'
                  : 'Весь курс · ${daysLabel(courseDays)}',
              onTap: _pickDuration,
            ),
            _stock(),
          ],
        ),
        const SizedBox(height: 24),
        AppButton(label: 'Сохранить схему', onPressed: _save),
      ],
    );
  }
}
