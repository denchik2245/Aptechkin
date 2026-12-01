import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_chip.dart';
import 'package:aptechka/core/ui/app_select.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_entry.dart';
import 'package:aptechka/features/inventory/domain/package_form.dart';
import 'package:aptechka/features/inventory/presentation/add_medicine_sheets.dart';
import 'package:aptechka/features/inventory/presentation/widgets/catalog_item.dart';
import 'package:aptechka/features/scanner/domain/scanned_code.dart';
import 'package:flutter/material.dart';

/// What the quick card adds: the place and the date the user picked
/// (`null` with «Укажу позже»).
typedef QuickAddPick = ({String place, DateTime? expiry});

/// Figma «quick card» (1751:26598, 892:16950, 892:16994): over the dimmed
/// camera — the drug row (a tap opens the full form), «Срок годности *»
/// with «Укажу позже», place chips «Положить в «Дом»», «Добавить» and
/// «Не добавлять».
class QuickAddCard extends StatefulWidget {
  const QuickAddCard({
    required this.entry,
    required this.code,
    required this.kitName,
    required this.places,
    required this.initialPlace,
    required this.onDetails,
    required this.onSkip,
    required this.onAdd,
    this.busy = false,
    super.key,
  });

  final DrugCatalogEntry entry;
  final ScannedCode code;
  final String kitName;
  final List<String> places;
  final String? initialPlace;
  final VoidCallback onDetails;
  final VoidCallback onSkip;
  final ValueChanged<QuickAddPick> onAdd;
  final bool busy;

  @override
  State<QuickAddCard> createState() => _QuickAddCardState();
}

class _QuickAddCardState extends State<QuickAddCard> {
  late String? _place = widget.initialPlace;

  /// Medicine DataMatrix codes rarely carry the date (AI 17), so the user
  /// enters it; a date from the code only fills the field.
  late DateTime? _expiry = widget.code.expiry;
  bool _later = false;

  Future<void> _pickExpiry() async {
    final date = await showExpirySheet(context, current: _expiry);
    if (date != null && mounted) {
      setState(() {
        _expiry = date;
        _later = false;
      });
    }
  }

  /// The chosen place first, the rest in the user's order (2026-11-28).
  List<String> get _ribbon => [
    if (widget.initialPlace case final first?
        when widget.places.contains(first))
      first,
    for (final item in widget.places)
      if (item != widget.initialPlace) item,
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ready = !widget.busy && (_expiry != null || _later);
    return Container(
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        34 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CatalogItemCard(
            entry: widget.entry,
            onChange: widget.onDetails,
            actionSemantics: 'Подробнее о препарате',
          ),
          const SizedBox(height: 16),
          AppSelect(
            label: 'Срок годности',
            required: true,
            value: _expiry == null ? null : monthYearLabel(_expiry!),
            onTap: _pickExpiry,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: AppChip(
              label: 'Укажу позже',
              selected: _later,
              onTap: () => setState(() {
                _later = !_later;
                if (_later) _expiry = null;
              }),
            ),
          ),
          if (widget.places.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Положить в «${widget.kitName}»',
              style: AppTypography.caption.copyWith(
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                children: [
                  for (final (i, item) in _ribbon.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    AppChip(
                      label: item,
                      icon: item == _place ? 'pin-16-white' : 'pin-16-brand',
                      selected: item == _place,
                      onTap: () => setState(() => _place = item),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: 'Добавить',
            onPressed: ready
                ? () => widget.onAdd((place: _place ?? '', expiry: _expiry))
                : null,
          ),
          const SizedBox(height: 8),
          AppButton.secondary(
            label: 'Не добавлять',
            onPressed: widget.busy ? null : widget.onSkip,
          ),
        ],
      ),
    );
  }
}
