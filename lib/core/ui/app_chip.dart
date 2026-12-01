import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:flutter/material.dart';

/// Figma «chip» (715:2445): card with a divider border, or `surface/choice`
/// when selected. Label/Large text, optional 16 pt icon.
class AppChip extends StatelessWidget {
  const AppChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.tintIcon = false,
    this.whiteWhenSelected = false,
    this.count,
    super.key,
  });

  /// A grey number after the label: «Таблетки 61» (893:17423).
  final String? count;

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? icon;

  /// Paints a one-colour [icon] like the label (e.g. «search-16»).
  final bool tintIcon;

  /// Keeps the icon's own colours, but paints it white when selected
  /// (the «Для чего» chips, 894:17683).
  final bool whiteWhenSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? palette.surfaceChoice : palette.surfaceCard,
        // The selected chip keeps an invisible border, so both states are
        // the same height (2026-11-28).
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? Colors.transparent : palette.divider,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  DesignIcon(
                    icon!,
                    size: 16,
                    color: selected && (tintIcon || whiteWhenSelected)
                        ? palette.textOnAccent
                        : tintIcon
                        ? palette.textPrimary
                        : null,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.labelLarge.copyWith(
                      color: selected
                          ? palette.textOnAccent
                          : palette.textPrimary,
                    ),
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    count!,
                    style: AppTypography.labelLarge.copyWith(
                      color: selected
                          ? palette.textOnAccent.withValues(alpha: 0.6)
                          : palette.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
