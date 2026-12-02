import 'package:aptechka/core/design/design.dart';
import 'package:flutter/material.dart';

/// Figma «Дни · строка» (1900:30087, from «Схемы приёма»): seven equal day
/// cells 44 pt tall, 6 pt apart, radius 14. A day is white with a
/// `divider/on-white` border, a chosen one `brand/primary` with white text.
class WeekdayRow extends StatelessWidget {
  const WeekdayRow({required this.selected, required this.onTap, super.key});

  static const labels = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
  static const _names = [
    'понедельник',
    'вторник',
    'среда',
    'четверг',
    'пятница',
    'суббота',
    'воскресенье',
  ];

  /// Chosen days, 1 = понедельник … 7 = воскресенье ([DateTime.weekday]).
  final Set<int> selected;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        for (var day = 1; day <= 7; day++) ...[
          if (day > 1) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              button: true,
              selected: selected.contains(day),
              label: _names[day - 1],
              excludeSemantics: true,
              child: Material(
                color: selected.contains(day)
                    ? palette.brandPrimary
                    : palette.surfaceCard,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: selected.contains(day)
                      ? BorderSide.none
                      : BorderSide(color: palette.divider),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onTap(day),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        labels[day - 1],
                        maxLines: 1,
                        style: AppTypography.labelLarge.copyWith(
                          color: selected.contains(day)
                              ? palette.textOnAccent
                              : palette.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
