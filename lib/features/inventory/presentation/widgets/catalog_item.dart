import 'dart:typed_data';

import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/core/ui/chevron_arrow.dart';
import 'package:aptechka/features/inventory/data/drug_catalog_service.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_variant.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart'
    as domain;
import 'package:aptechka/features/inventory/presentation/widgets/package_card.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:flutter/material.dart';

/// Figma «catalog item», type «form» (889:15558): the catalog entry at the
/// top of the package form and on the scanner's quick card — photo, name
/// with dosage, form with the package size and «Arrow»; a tap changes the
/// drug (form) or opens the full form (quick card).
class CatalogItemCard extends StatelessWidget {
  const CatalogItemCard({
    required this.entry,
    required this.onChange,
    this.showPhoto = true,
    this.photo,
    this.actionLabel = 'Изменить',
    this.actionSemantics = 'Изменить препарат',
    this.source,
    super.key,
  });

  final DrugCatalogEntry entry;
  final VoidCallback onChange;

  /// «Изменить» in the form, «Подробнее» on the scanner's quick card
  /// (890:15548).
  final String actionLabel;
  final String actionSemantics;

  /// Replaces «Из справочника · …», e.g. «Срок до мая 2027 — из кода».
  final String? source;

  /// `false` when the entry stands for several packages and the photo of
  /// one of them could mislead.
  final bool showPhoto;
  final Uint8List? photo;

  static String titleOf(DrugCatalogEntry entry) => entry.dosage.trim().isEmpty
      ? entry.displayName
      : '${entry.displayName}, ${dosageDisplay(entry.dosage)}';

  /// «Таблетки · 20 шт. в упаковке», «Суспензия · флакон 100 мл».
  static String detailsOf(DrugCatalogEntry entry) {
    final package = describeDrugPackage(entry);
    final form = entry.displayForm;
    final String size;
    if (package.quantity != null) {
      size = '${package.quantity} шт. в упаковке';
    } else if (entry.packageDescription.trim().isEmpty) {
      return form;
    } else {
      final text = entry.displayPackage;
      size = text.isEmpty ? '' : text[0].toLowerCase() + text.substring(1);
    }
    return [form, size].where((part) => part.isNotEmpty).join(' · ');
  }

  static String sourceOf(DrugCatalogEntry entry) =>
      entry.manufacturer.trim().isEmpty
      ? 'Из справочника'
      : 'Из справочника · ${entry.displayManufacturer}';

  @override
  Widget build(BuildContext context) => _CatalogRow(
    title: titleOf(entry),
    details: detailsOf(entry),
    gtin: showPhoto ? entry.gtin : null,
    photo: photo,
    photoName: entry.name,
    formIcon: domain.formIcon(entry.form, unit: entry.unit),
    semantics: actionSemantics,
    onTap: onChange,
  );
}

/// Figma «catalog item», type «list» (889:15566): a row in the search and
/// the variants — 56×72 photo, title, details, an optional source line and
/// a chevron.
class CatalogListItem extends StatelessWidget {
  const CatalogListItem({
    required this.title,
    required this.details,
    required this.onTap,
    this.gtin,
    this.photoName = '',
    this.source,
    this.formIcon = 'form-bandage-24',
    super.key,
  }) : package = null;

  /// A package from a kit: its own photo, else the one of the catalog.
  CatalogListItem.package({
    required Medicine this.package,
    required this.title,
    required this.details,
    required this.onTap,
    super.key,
  }) : gtin = null,
       photoName = '',
       source = null,
       formIcon = domain.formIcon(package.form, unit: package.unit);

  final Medicine? package;

  final String title;
  final String details;

  /// A note under the details — only for records that need it
  /// («запись недействующая»).
  final String? source;

  /// Placeholder when the catalog has no photo.
  final String formIcon;

  /// The photo of this GTIN, when the catalog has one.
  final String? gtin;
  final String photoName;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _CatalogRow(
    title: title,
    details: details,
    note: source,
    package: package,
    gtin: gtin,
    photoName: photoName,
    formIcon: formIcon,
    onTap: onTap,
  );
}

/// The shared layout of both types (889:15576): white 16 pt card, the
/// 56×72 photo (radius 12) 4 from the edge, 16 to the text, «Arrow» 16
/// from the right.
class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    required this.title,
    required this.details,
    required this.gtin,
    required this.photoName,
    required this.formIcon,
    required this.onTap,
    this.note,
    this.semantics,
    this.photo,
    this.package,
  });

  final String title;
  final String details;
  final String? note;
  final String? gtin;
  final String photoName;
  final String formIcon;
  final String? semantics;
  final Uint8List? photo;
  final Medicine? package;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      hint: semantics,
      child: Material(
        color: palette.surfaceCard,
        borderRadius: BorderRadius.circular(AppRadius.md),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
            child: Row(
              children: [
                if (photo case final bytes?)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: Image.memory(
                      bytes,
                      width: 56,
                      height: 72,
                      fit: BoxFit.cover,
                      semanticLabel: 'Ваше фото упаковки',
                    ),
                  )
                else if (package case final package?)
                  PackagePhoto(
                    package: package,
                    width: 56,
                    height: 72,
                    placeholderIcon: formIcon,
                  )
                else
                  PackagePhoto.gtin(
                    gtin: gtin,
                    name: photoName,
                    width: 56,
                    height: 72,
                    placeholderIcon: formIcon,
                  ),
                const SizedBox(width: 16),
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
                      const SizedBox(height: 2),
                      Text(
                        details,
                        style: AppTypography.bodySmall.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                      if (note case final note? when note.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          note,
                          style: AppTypography.caption.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                const ChevronArrow(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
