import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_chip.dart';
import 'package:aptechka/core/ui/app_field.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/ui/flat_wheel.dart';
import 'package:aptechka/core/ui/form_section.dart';
import 'package:aptechka/core/ui/radio_card.dart';
import 'package:aptechka/core/ui/radio_row.dart';
import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/package_form.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:aptechka/features/medicines/domain/medicine_purpose.dart';
import 'package:flutter/material.dart';

// Pickers of the package form: «Добавление · 5 · Выбор значений и выход»
// (890:15550).

/// «Выбор / Форма выпуска» (894:17472): «radio row» group; a tap chooses.
Future<DrugFormOption?> showDrugFormSheet(
  BuildContext context, {
  String? current,
}) => showAppSheet<DrugFormOption>(
  context: context,
  title: 'Форма выпуска',
  builder: (sheetContext) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RadioRowGroup(
        children: [
          for (final option in drugFormOptions)
            RadioRow(
              label: option.label,
              icon: option.icon,
              selected: option.form == current,
              onTap: () => Navigator.pop(sheetContext, option),
            ),
        ],
      ),
      const SizedBox(height: 8),
      const FieldCaption(
        'От формы зависит, как считать остаток: штуками или примерно',
      ),
    ],
  ),
);

/// «Выбор / Срок годности» (894:17618): month and year wheels. Returns the
/// end of the month.
Future<DateTime?> showExpirySheet(BuildContext context, {DateTime? current}) {
  final now = DateTime.now();
  final initial = current ?? DateTime(now.year + 1, now.month);
  final firstYear = now.year - 5;
  return showAppSheet<DateTime>(
    context: context,
    title: 'Срок годности',
    builder: (_) =>
        _MonthYearPicker(initial: initial, firstYear: firstYear, years: 21),
  );
}

class _MonthYearPicker extends StatefulWidget {
  const _MonthYearPicker({
    required this.initial,
    required this.firstYear,
    required this.years,
  });
  final DateTime initial;
  final int firstYear;
  final int years;

  @override
  State<_MonthYearPicker> createState() => _MonthYearPickerState();
}

class _MonthYearPickerState extends State<_MonthYearPicker> {
  late int _month = widget.initial.month;
  late int _year = widget.initial.year
      .clamp(widget.firstYear, widget.firstYear + widget.years - 1)
      .toInt();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WheelPair(
          left: FlatWheel(
            count: 12,
            initial: _month - 1,
            label: (i) => monthName(i + 1),
            onChanged: (i) => _month = i + 1,
          ),
          right: FlatWheel(
            count: widget.years,
            initial: _year - widget.firstYear,
            label: (i) => '${widget.firstYear + i}',
            onChanged: (i) => _year = widget.firstYear + i,
          ),
        ),
        const SizedBox(height: 16),
        AppButton(
          label: 'Готово',
          onPressed: () => Navigator.pop(context, endOfMonth(_year, _month)),
        ),
      ],
    );
  }
}

/// Result of [showAfterOpeningSheet]: `days == null` is «Не знаю — не
/// учитывать».
typedef AfterOpeningPick = ({int? days});

/// «Выбор / Срок после вскрытия» (894:17748): a tap on a chip chooses, no
/// «Готово».
Future<AfterOpeningPick?> showAfterOpeningSheet(
  BuildContext context, {
  int? current,
}) => showAppSheet<AfterOpeningPick>(
  context: context,
  title: 'Срок после вскрытия',
  builder: (sheetContext) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final days in afterOpeningOptions)
            AppChip(
              label: afterOpeningLabel(days),
              selected: current == days,
              onTap: () => Navigator.pop(sheetContext, (days: days)),
            ),
        ],
      ),
      const SizedBox(height: 20),
      Align(
        alignment: Alignment.centerLeft,
        child: AppLinkButton(
          label: 'Не знаю — не учитывать',
          onPressed: () => Navigator.pop(sheetContext, (days: null)),
        ),
      ),
    ],
  ),
);

/// «Выбор / Аптечка» (894:17833): only kits the user can edit (no «Только
/// просмотр»); a tap on a card chooses, no «Готово».
Future<String?> showKitPickerSheet(
  BuildContext context, {
  required AppState state,
  required String current,
}) => showAppSheet<String>(
  context: context,
  title: 'В какую аптечку',
  builder: (sheetContext) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, kit)
          in state.pharmacies.where((kit) => kit.canEdit).indexed) ...[
        if (i > 0) const SizedBox(height: 8),
        RadioCard(
          title: kit.name,
          subtitle: kitPickerSubtitle(kit, state.medicinesIn(kit.id).length),
          selected: kit.id == current,
          onTap: () => Navigator.pop(sheetContext, kit.id),
        ),
      ],
    ],
  ),
);

/// Second line of a kit in «В какую аптечку» (894:17833): «14 лекарств»,
/// «Общая · 14 лекарств» for an own shared kit, «Общая · владелец Ольга»
/// for someone else's.
String kitPickerSubtitle(Pharmacy kit, int medicines) {
  final count = russianCount(medicines, 'лекарство', 'лекарства', 'лекарств');
  if (!kit.isOwn) return kit.accessLabel ?? count;
  return kit.isShared ? 'Общая · $count' : count;
}

/// Result of [showPurposeSheet]: the chosen marks and «Свой вариант».
typedef PurposePick = ({List<MedicinePurpose> purposes, String custom});

/// «Выбор / Для чего» (894:17683): several chips and «Свой вариант».
Future<PurposePick?> showPurposeSheet(
  BuildContext context, {
  String medicineName = '',
  List<MedicinePurpose> purposes = const [],
  String custom = '',
}) => showAppSheet<PurposePick>(
  context: context,
  title: 'Для чего это лекарство',
  subtitle: medicineName.trim().isEmpty ? null : medicineName.trim(),
  builder: (_) => _PurposePicker(purposes: purposes, custom: custom),
);

class _PurposePicker extends StatefulWidget {
  const _PurposePicker({required this.purposes, required this.custom});
  final List<MedicinePurpose> purposes;
  final String custom;

  @override
  State<_PurposePicker> createState() => _PurposePickerState();
}

class _PurposePickerState extends State<_PurposePicker> {
  late final _chosen = {...widget.purposes};
  late final _custom = TextEditingController(text: widget.custom);

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final purpose in MedicinePurpose.picker)
            AppChip(
              label: purpose.label,
              icon: purpose.chipIcon,
              whiteWhenSelected: true,
              selected: _chosen.contains(purpose),
              onTap: () => setState(() {
                if (!_chosen.remove(purpose)) _chosen.add(purpose);
              }),
            ),
        ],
      ),
      const SizedBox(height: 16),
      AppField(
        fieldKey: const ValueKey('purpose-custom-input'),
        label: 'Свой вариант',
        controller: _custom,
        placeholderWhenEmpty: true,
      ),
      const SizedBox(height: 16),
      AppButton(
        label: 'Готово',
        onPressed: () => Navigator.pop(context, (
          purposes: [
            for (final purpose in MedicinePurpose.values)
              if (_chosen.contains(purpose)) purpose,
          ],
          custom: _custom.text.trim(),
        )),
      ),
    ],
  );
}

/// «Заметка». Returns the new text ('' clears it).
Future<String?> showNoteSheet(BuildContext context, {String current = ''}) =>
    showAppSheet<String>(
      context: context,
      title: 'Заметка',
      builder: (_) => _NoteEditor(current: current),
    );

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({required this.current});
  final String current;

  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final _text = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppField(
        label: 'Заметка',
        controller: _text,
        autofocus: true,
        maxLength: 300,
        maxLines: 5,
      ),
      const SizedBox(height: 8),
      const FieldCaption('Будет видна в карточке упаковки'),
      const SizedBox(height: 8),
      AppButton(
        label: 'Сохранить',
        onPressed: () => Navigator.pop(context, _text.text.trim()),
      ),
    ],
  );
}

Future<int?> showQuantitySheet(
  BuildContext context, {
  required int? current,
  required bool allowZero,
}) => showAppSheet<int>(
  context: context,
  title: 'Количество',
  builder: (_) => _QuantityEditor(current: current, allowZero: allowZero),
);

class _QuantityEditor extends StatefulWidget {
  const _QuantityEditor({required this.current, required this.allowZero});
  final int? current;
  final bool allowZero;

  @override
  State<_QuantityEditor> createState() => _QuantityEditorState();
}

class _QuantityEditorState extends State<_QuantityEditor> {
  late final _text =
      TextEditingController(text: widget.current?.toString() ?? '')
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.current?.toString().length ?? 0,
        );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = int.tryParse(_text.text, radix: 10);
    final valid = count != null && count >= (widget.allowZero ? 0 : 1);
    void submit() => Navigator.pop(context, count);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          fieldKey: const ValueKey('piece-count'),
          label: 'Количество',
          keyboardType: TextInputType.number,
          controller: _text,
          autofocus: true,
          maxLength: 6,
          error: _text.text.isNotEmpty && !valid,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (valid) submit();
          },
        ),
        const SizedBox(height: 16),
        AppButton(label: 'Готово', onPressed: valid ? submit : null),
      ],
    );
  }
}
