import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/ui/flat_wheel.dart';
import 'package:aptechka/core/utils/date_labels.dart';
import 'package:flutter/material.dart';

/// Hour · minute wheels in the app sheet instead of the Material clock. Not
/// drawn in Figma: built like «Срок годности» (894:17618).
///
/// With [onRemove] a red [removeLabel] button closes the sheet and removes
/// the time («Время» chips of «Схема приёма»).
Future<TimeOfDay?> showTimeSheet(
  BuildContext context, {
  required String title,
  required TimeOfDay initial,
  String removeLabel = 'Убрать время',
  VoidCallback? onRemove,
}) {
  var hour = initial.hour;
  var minute = initial.minute;
  return showAppSheet<TimeOfDay>(
    context: context,
    title: title,
    builder: (sheetContext) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WheelPair(
          separator: ':',
          left: FlatWheel(
            count: 24,
            initial: hour,
            label: _twoDigits,
            onChanged: (i) => hour = i,
          ),
          right: FlatWheel(
            count: 60,
            initial: minute,
            label: _twoDigits,
            onChanged: (i) => minute = i,
          ),
        ),
        const SizedBox(height: 16),
        AppButton(
          label: 'Готово',
          onPressed: () => Navigator.pop(
            sheetContext,
            TimeOfDay(hour: hour, minute: minute),
          ),
        ),
        if (onRemove != null) ...[
          const SizedBox(height: AppSpacing.cardGap),
          AppButton.secondaryDestructive(
            label: removeLabel,
            onPressed: () {
              Navigator.pop(sheetContext);
              onRemove();
            },
          ),
        ],
      ],
    ),
  );
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// Day · month wheels from [first] to [last], like «Дата вскрытия»
/// (1717:25211). Months of another year carry the year: «Января 2027».
Future<DateTime?> showDateSheet(
  BuildContext context, {
  required String title,
  required DateTime initial,
  required DateTime first,
  required DateTime last,
  String? subtitle,
}) => showAppSheet<DateTime>(
  context: context,
  title: title,
  subtitle: subtitle,
  builder: (_) => _DatePicker(
    initial: DateUtils.dateOnly(initial),
    first: DateUtils.dateOnly(first),
    last: DateUtils.dateOnly(last),
  ),
);

class _DatePicker extends StatefulWidget {
  const _DatePicker({
    required this.initial,
    required this.first,
    required this.last,
  });
  final DateTime initial;
  final DateTime first;
  final DateTime last;

  @override
  State<_DatePicker> createState() => _DatePickerState();
}

class _DatePickerState extends State<_DatePicker> {
  late final _start = widget.initial.isBefore(widget.first)
      ? widget.first
      : widget.initial.isAfter(widget.last)
      ? widget.last
      : widget.initial;
  late int _month = DateUtils.monthDelta(widget.first, _start);
  late int _day = _start.day;

  DateTime _monthAt(int index) =>
      DateTime(widget.first.year, widget.first.month + index);

  /// Days of the chosen month, up to [_DatePicker.last] in its month.
  int get _days {
    final month = _monthAt(_month);
    return DateUtils.isSameMonth(month, widget.last)
        ? widget.last.day
        : DateUtils.getDaysInMonth(month.year, month.month);
  }

  String _monthLabel(int index) {
    final month = _monthAt(index);
    final name = shortDate(month).split(' ').last;
    final label = name[0].toUpperCase() + name.substring(1);
    return month.year == DateTime.now().year ? label : '$label ${month.year}';
  }

  @override
  Widget build(BuildContext context) => Column(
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
          count: DateUtils.monthDelta(widget.first, widget.last) + 1,
          initial: _month,
          label: _monthLabel,
          onChanged: (i) => setState(() => _month = i),
        ),
      ),
      const SizedBox(height: 16),
      AppButton(
        label: 'Готово',
        onPressed: () {
          final month = _monthAt(_month);
          final date = DateTime(month.year, month.month, _day.clamp(1, _days));
          Navigator.pop(
            context,
            date.isBefore(widget.first) ? widget.first : date,
          );
        },
      ),
    ],
  );
}
