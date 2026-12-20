import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_select.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/ui/flat_wheel.dart';
import 'package:aptechka/core/ui/radio_card.dart';
import 'package:aptechka/core/utils/date_labels.dart';
import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/features/inventory/domain/package_detail.dart';
import 'package:aptechka/features/inventory/domain/package_form.dart';
import 'package:aptechka/features/inventory/presentation/add_medicine_sheets.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/medicines/domain/stock_level.dart';
import 'package:flutter/material.dart';

/// Sheets of the Figma «Карточка лекарства / 5 · Действия» (875:12470).
/// «Сколько осталось?» for counted packages and «Перенести …» are shared
/// with the list: `showStockSheet` / `showMoveSheet` in
/// `inventory_sheets.dart`.

/// «Сколько осталось?» for packages tracked by level (880:14928).
Future<StockLevel?> showLevelSheet(BuildContext context, Medicine package) =>
    showAppSheet<StockLevel>(
      context: context,
      title: 'Сколько осталось?',
      builder: (_) => _LevelPicker(package: package),
    );

class _LevelPicker extends StatefulWidget {
  const _LevelPicker({required this.package});
  final Medicine package;

  @override
  State<_LevelPicker> createState() => _LevelPickerState();
}

class _LevelPickerState extends State<_LevelPicker> {
  late StockLevel? _level = widget.package.stockLevel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final package = widget.package;
    final contents = readableDrugText(package.packageDescription ?? '');
    final name = [
      readableDrugName(package.name),
      if (contents.isNotEmpty)
        contents[0].toLowerCase() + contents.substring(1),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$name. Достаточно оценить на глаз',
          style: AppTypography.bodySmall.copyWith(color: palette.textSecondary),
        ),
        // Full first, as in the mockup.
        for (final level in StockLevel.values.reversed) ...[
          const SizedBox(height: 8),
          RadioCard(
            title: level.label,
            selected: level == _level,
            onTap: () => setState(() => _level = level),
          ),
        ],
        const SizedBox(height: 8),
        AppButton(
          label: 'Сохранить',
          onPressed: _level == null || _level == package.stockLevel
              ? null
              : () => Navigator.pop(context, _level),
        ),
      ],
    );
  }
}

/// Result of [showOpenSheet]: `days == null` — the term after opening is
/// not known yet.
typedef OpeningPick = ({DateTime openedAt, int? days});

/// «Отметить вскрытие» (880:15059): when and for how long it keeps.
Future<OpeningPick?> showOpenSheet(BuildContext context, Medicine package) =>
    showAppSheet<OpeningPick>(
      context: context,
      title: 'Отметить вскрытие',
      builder: (_) => _OpenEditor(package: package),
    );

class _OpenEditor extends StatefulWidget {
  const _OpenEditor({required this.package});
  final Medicine package;

  @override
  State<_OpenEditor> createState() => _OpenEditorState();
}

class _OpenEditorState extends State<_OpenEditor> {
  final _today = DateUtils.dateOnly(DateTime.now());
  DateTime? _otherDate;
  bool _other = false;
  late int? _days = widget.package.afterOpeningDays;

  Future<void> _pickDate() async {
    final date = await showOpenDateSheet(
      context,
      widget.package,
      current: _otherDate ?? _today.subtract(const Duration(days: 1)),
    );
    if (date == null || !mounted) return;
    setState(() {
      _otherDate = date;
      _other = true;
    });
  }

  Future<void> _pickTerm() async {
    final pick = await showAfterOpeningSheet(context, current: _days);
    if (pick == null || !mounted) return;
    setState(() => _days = pick.days);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = AppTypography.bodySmall.copyWith(
      color: palette.textSecondary,
    );
    final openedAt = _other ? _otherDate : _today;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.package.unit == 'банка'
              ? 'Когда открыли банку?'
              : 'Когда открыли ${containerFor(widget.package.form)}?',
          style: secondary,
        ),
        const SizedBox(height: 8),
        RadioCard(
          title: 'Сегодня, ${shortDate(_today)}',
          selected: !_other,
          onTap: () => setState(() => _other = false),
        ),
        const SizedBox(height: 8),
        RadioCard(
          title: 'Другая дата',
          subtitle: _otherDate == null ? null : compactDate(_otherDate!),
          selected: _other,
          onTap: _pickDate,
        ),
        const SizedBox(height: 8),
        AppSelect(
          label: 'Срок после вскрытия',
          value: _days == null ? null : afterOpeningLabel(_days!),
          onTap: _pickTerm,
        ),
        const SizedBox(height: 8),
        Text(
          'Смотрите в инструкции: «после вскрытия хранить не более…». '
          'Не знаете — оставьте пустым, мы напомним уточнить',
          style: secondary,
        ),
        const SizedBox(height: 8),
        AppButton(
          label: 'Отметить вскрытие',
          onPressed: openedAt == null
              ? null
              : () => Navigator.pop<OpeningPick>(context, (
                  openedAt: openedAt,
                  days: _days,
                )),
        ),
      ],
    );
  }
}

/// «Дата вскрытия» (1717:25211): day · month wheels over the last 12
/// months, like «Срок годности» (894:17618).
Future<DateTime?> showOpenDateSheet(
  BuildContext context,
  Medicine package, {
  DateTime? current,
}) => showAppSheet<DateTime>(
  context: context,
  title: 'Дата вскрытия',
  subtitle:
      '${readableDrugName(package.name)}. Не помните точно — укажите примерно',
  builder: (_) => _OpenDatePicker(current: current),
);

class _OpenDatePicker extends StatefulWidget {
  const _OpenDatePicker({this.current});
  final DateTime? current;

  @override
  State<_OpenDatePicker> createState() => _OpenDatePickerState();
}

class _OpenDatePickerState extends State<_OpenDatePicker> {
  final _today = DateUtils.dateOnly(DateTime.now());
  late final _months = openingMonths(_today);
  late int _month = _initialMonth();
  late int _day = (widget.current ?? _today).day;

  int _initialMonth() {
    final current = widget.current;
    if (current == null) return _months.length - 1;
    final index = _months.indexWhere(
      (m) => m.year == current.year && m.month == current.month,
    );
    return index < 0 ? _months.length - 1 : index;
  }

  int get _days => openingDays(_months[_month], _today);

  @override
  Widget build(BuildContext context) {
    final month = _months[_month];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WheelPair(
          left: FlatWheel(
            count: _days,
            initial: (_day - 1).clamp(0, _days - 1),
            label: (i) => '${i + 1}',
            onChanged: (i) => _day = i + 1,
          ),
          right: FlatWheel(
            count: _months.length,
            initial: _month,
            label: (i) {
              final name = monthGenitive(_months[i]);
              return name[0].toUpperCase() + name.substring(1);
            },
            onChanged: (i) => setState(() => _month = i),
          ),
        ),
        const SizedBox(height: 16),
        AppButton(
          label: 'Готово',
          onPressed: () => Navigator.pop(
            context,
            DateTime(month.year, month.month, _day.clamp(1, _days)),
          ),
        ),
      ],
    );
  }
}

/// «Убрать …?» with the reason (880:15272).
Future<RemovalReason?> showRemoveSheet(
  BuildContext context,
  Medicine package, {
  RemovalReason? suggested,
}) => showAppSheet<RemovalReason>(
  context: context,
  title: 'Убрать ${readableDrugName(package.name)}?',
  builder: (_) => _RemoveReasonPicker(suggested: suggested),
);

class _RemoveReasonPicker extends StatefulWidget {
  const _RemoveReasonPicker({this.suggested});
  final RemovalReason? suggested;

  @override
  State<_RemoveReasonPicker> createState() => _RemoveReasonPickerState();
}

class _RemoveReasonPickerState extends State<_RemoveReasonPicker> {
  late RemovalReason? _reason = widget.suggested;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Почему убираете? Так точнее видно, чего не хватает',
          style: AppTypography.bodySmall.copyWith(color: palette.textSecondary),
        ),
        for (final reason in RemovalReason.values) ...[
          const SizedBox(height: 8),
          RadioCard(
            title: reason.label,
            selected: reason == _reason,
            onTap: () => setState(() => _reason = reason),
          ),
        ],
        const SizedBox(height: 8),
        AppButton.destructive(
          label: 'Убрать из аптечки',
          onPressed: _reason == null
              ? null
              : () => Navigator.pop(context, _reason),
        ),
      ],
    );
  }
}
