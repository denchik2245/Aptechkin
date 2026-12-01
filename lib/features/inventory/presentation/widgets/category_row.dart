import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/chevron_arrow.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:aptechka/features/inventory/domain/kit_state.dart';
import 'package:flutter/material.dart';

/// Figma «category row» (1677:24431): 44 pt icon plate, category, status
/// icon and the reason with the medicine in the status colour, «Arrow».
/// `none` rows have no background: they sit in one card with dividers
/// ([CategoryRowGroup]).
class CategoryRow extends StatelessWidget {
  const CategoryRow({required this.row, required this.onTap, super.key});

  final KitCategoryState row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final (String? icon, Color color) = switch (row.tone) {
      CategoryTone.fail => ('status-fail-18', palette.fail),
      CategoryTone.warning => ('status-warning-18', palette.warning),
      CategoryTone.ok => ('status-ok-18', palette.textSecondary),
      CategoryTone.none => (null, palette.textSecondary),
    };
    final content = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: palette.surfacePlate,
                borderRadius: BorderRadius.circular(14),
              ),
              child: DesignIcon(row.category.icon, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.category.label,
                    style: AppTypography.bodyMedium.copyWith(
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (icon != null) ...[
                        DesignIcon(icon, size: 14),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          row.reason,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodySmall.copyWith(color: color),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const ChevronArrow(),
          ],
        ),
      ),
    );
    return Semantics(
      button: true,
      label: '${row.category.label}. ${row.reason}',
      excludeSemantics: true,
      child: row.tone == CategoryTone.none
          ? content
          : Material(
              color: palette.surfaceCard,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: content,
            ),
    );
  }
}

/// «Нет в «Доме»» (1677:24971): `none` rows in one white card with
/// dividers.
class CategoryRowGroup extends StatelessWidget {
  const CategoryRowGroup({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.surfaceCard,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 70),
                child: Container(height: 0.5, color: palette.divider),
              ),
            child,
          ],
        ],
      ),
    );
  }
}
