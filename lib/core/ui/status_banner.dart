import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/chevron_arrow.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:flutter/material.dart';

enum StatusBannerTone { warning, fail, info, ok }

/// Figma «status banner» (697:1093), variant A: a white card with the
/// status icon in a 36 pt tinted circle, title, text and an optional action
/// line. [showArrow] puts the «Arrow» on the right instead of an action
/// (the list banner «… требуют внимания»), [onClose] adds the 20 pt cross
/// («Закрыть»).
class StatusBanner extends StatelessWidget {
  const StatusBanner({
    required this.tone,
    required this.title,
    required this.text,
    this.actionLabel,
    this.onAction,
    this.showArrow = false,
    this.onClose,
    super.key,
  });

  final StatusBannerTone tone;
  final String title;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool showArrow;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final (Color color, String icon, double iconSize) = switch (tone) {
      StatusBannerTone.warning => (palette.warning, 'status-warning-18', 18.0),
      StatusBannerTone.fail => (palette.fail, 'status-fail-18', 18.0),
      StatusBannerTone.info => (palette.brandPrimary, 'status-info-18', 18.0),
      StatusBannerTone.ok => (palette.success, 'status-ok-20', 20.25),
    };
    return Material(
      color: palette.surfaceCard,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onAction,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: DesignIcon(icon, size: iconSize),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.bodyMedium.copyWith(
                        color: palette.textPrimary,
                      ),
                    ),
                    // A title-only banner, e.g. the batch summary when every
                    // package has its date (892:17128).
                    if (text.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        text,
                        style: AppTypography.bodySmall.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                    if (actionLabel != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        actionLabel!,
                        // Figma: the «fail» action is red, others blue.
                        style: AppTypography.bodyMedium.copyWith(
                          color: tone == StatusBannerTone.fail
                              ? palette.fail
                              : palette.brandPrimary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (showArrow) ...[
                const SizedBox(width: 10),
                const ChevronArrow(),
              ],
              if (onClose != null) ...[
                const SizedBox(width: 10),
                Semantics(
                  button: true,
                  label: 'Закрыть',
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onClose,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: DesignIcon(
                        'banner-close-20',
                        size: 20,
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
