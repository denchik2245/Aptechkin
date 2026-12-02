import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:flutter/material.dart';

/// Figma component «Expiration date» (671:2093):
/// «Все в норме», «Скоро истекут», «Просрочены», «Просрочено + Скоро».
class ExpirySummary extends StatelessWidget {
  const ExpirySummary({
    required this.expired,
    required this.soon,
    this.okLabel = 'В норме',
    this.empty = false,
    this.expiredText,
    this.soonText,
    super.key,
  });

  /// Overrides for illustrative copy, e.g. «2 просрочены» in onboarding.
  final String? expiredText;
  final String? soonText;

  final int expired;
  final int soon;
  final String okLabel;

  /// «Нет лекарств» with the grey `status / empty` icon (state «Нет
  /// лекарств», an empty kit).
  final bool empty;

  static String expiredLabel(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (mod10 == 1 && mod100 != 11) return '$count истёк';
    return '$count истекли';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final value = AppTypography.bodyMedium.copyWith(color: palette.textPrimary);
    Widget item(String icon, String text, double gap) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DesignIcon(icon, size: 18),
        SizedBox(width: gap),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: value,
          ),
        ),
      ],
    );
    final both = expired > 0 && soon > 0;
    final List<Widget> items = [
      if (expired > 0)
        item('status-fail-18', expiredText ?? expiredLabel(expired), 6),
      if (soon > 0)
        item('status-soon-18', soonText ?? '$soon скоро', both ? 5 : 6),
      if (expired == 0 && soon == 0)
        item(empty ? 'status-empty-16' : 'status-ok-18', okLabel, 6),
    ];
    return Column(
      // As tall as its two lines: in the onboarding hero (685:980) it sits
      // in a 446 pt Stack and would otherwise stretch to fill it.
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Сроки годности',
          style: AppTypography.caption.copyWith(color: palette.textMuted),
        ),
        SizedBox(height: both ? 4 : 3),
        Wrap(spacing: 16, runSpacing: 4, children: items),
      ],
    );
  }
}
