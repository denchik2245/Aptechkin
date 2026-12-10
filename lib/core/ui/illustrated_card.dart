import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:flutter/material.dart';

/// Card in the middle of the screen with a 230 pt illustration over its top
/// edge, title and text 8 apart, steps on a plate, buttons 24 below:
/// «Перед доступом к камере» (891:16411), «Нет доступа к камере» (713:2225,
/// 1751:26533), «Приглашение» (1695:25654), «Доступ закрыт» (837:9717).
class IllustratedCard extends StatelessWidget {
  const IllustratedCard({
    required this.image,
    required this.title,
    required this.text,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
    this.steps = const [],
    this.bottomInset = 24,
    super.key,
  });

  final String image;
  final String title;
  final String text;
  final List<String> steps;
  final String primaryLabel;

  /// `null` — the button is disabled while the action runs.
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  /// Space under the card, e.g. for the tab bar.
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 93 + 16, 16, bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 93 - 16 - bottomInset).clamp(
              0,
              double.infinity,
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 358),
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(24, 120, 24, 24),
                    decoration: BoxDecoration(
                      color: palette.surfaceCard,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: AppTypography.h3.copyWith(
                            color: palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          text,
                          textAlign: TextAlign.center,
                          style: AppTypography.bodySmall.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                        if (steps.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: palette.surfacePlate,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (final (i, step) in steps.indexed) ...[
                                  if (i > 0) const SizedBox(height: 8),
                                  Text(
                                    '${i + 1}. $step',
                                    style: AppTypography.bodySmall.copyWith(
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        AppButton(label: primaryLabel, onPressed: onPrimary),
                        if (secondaryLabel case final label?) ...[
                          const SizedBox(height: 8),
                          AppButton.secondary(
                            label: label,
                            onPressed: onSecondary,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Positioned(
                    top: -93,
                    child: Image.asset(
                      image,
                      width: 230,
                      height: 230,
                      excludeFromSemantics: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
