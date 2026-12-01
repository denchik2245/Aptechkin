import 'package:aptechka/core/design/design.dart';
import 'package:flutter/material.dart';

/// Figma «info row» (715:2420): a row inside a white group — an optional
/// 20 pt status icon without a tile, a Body/Medium title and an optional
/// Body/Small line («Ревизия»: plan and summary). Not a choice: for picking
/// one item use `SettingsRow` with `SettingsTrailing.check`.
class InfoRow extends StatelessWidget {
  const InfoRow({required this.title, this.details, this.icon, super.key});

  final String title;
  final String? details;

  /// Usually a `DesignIcon` of 18–20 pt; laid out in a 20 pt box.
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          if (icon != null) ...[
            SizedBox(width: 20, height: 20, child: Center(child: icon)),
            const SizedBox(width: 12),
          ],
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
                if (details != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    details!,
                    style: AppTypography.bodySmall.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
