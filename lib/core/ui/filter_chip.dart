import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:flutter/material.dart';

/// Colour of the status dot in a [AppFilterChip].
enum FilterChipTone { none, fail, warning, neutral }

/// Figma «filter chip» (1420:22582): a 36 pt white capsule above the list of
/// medicines with a label and a count; [tone] adds an 8 pt status dot,
/// [selected] paints it `brand/primary`. [icon] is the 16 pt pin of
/// «Место: …»; [onClear] adds the grey cross that resets the place.
class AppFilterChip extends StatelessWidget {
  const AppFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.tone = FilterChipTone.none,
    this.icon,
    this.onClear,
    super.key,
  });

  final String label;
  final String? count;
  final bool selected;
  final VoidCallback onTap;
  final FilterChipTone tone;
  final String? icon;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dot = switch (tone) {
      FilterChipTone.none => null,
      FilterChipTone.fail => palette.fail,
      FilterChipTone.warning => palette.warning,
      FilterChipTone.neutral => palette.textSecondary,
    };
    final labelColor = selected ? palette.textOnAccent : palette.textPrimary;
    final countColor = selected
        ? palette.textOnAccent.withValues(alpha: 0.75)
        : palette.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? palette.brandPrimary : palette.surfaceCard,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 0, onClear != null ? 9 : 14, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (dot != null && !selected) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (icon != null) ...[
                    DesignIcon(
                      icon!,
                      size: 16,
                      color: selected ? palette.textOnAccent : null,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: AppTypography.labelLarge.copyWith(color: labelColor),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      count!,
                      style: AppTypography.labelLarge.copyWith(
                        color: countColor,
                      ),
                    ),
                  ],
                  if (onClear != null) ...[
                    const SizedBox(width: 6),
                    Semantics(
                      button: true,
                      label: 'Сбросить',
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onClear,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 9),
                          child: DesignIcon('clear-18', size: 18),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
