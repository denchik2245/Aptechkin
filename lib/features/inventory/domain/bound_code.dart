import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_entry.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';

// A code the catalog does not know («Нет в справочнике», 890:15546) stays
// on the package the user then found by name or filled in by hand. The
// next scan of that code finds the drug through the saved package.

/// Prefix of [packageAsCatalogEntry] ids for packages without a catalog
/// entry; such an id is never saved as `catalogEntryId`.
const _packagePrefix = 'package:';

/// The saved package with [gtin]: in [kitId] first, then the most recently
/// added anywhere.
Medicine? packageWithCode(AppState state, String gtin, {String? kitId}) {
  final matches = state.medicines.where((item) => item.gtin == gtin).toList()
    ..sort((a, b) {
      final aKit = a.pharmacyId == kitId ? 0 : 1;
      final bKit = b.pharmacyId == kitId ? 0 : 1;
      if (aKit != bKit) return aKit - bKit;
      final aAdded = a.addedAt ?? DateTime(0);
      final bAdded = b.addedAt ?? DateTime(0);
      return bAdded.compareTo(aAdded);
    });
  return matches.firstOrNull;
}

/// The drug of a saved package as a catalog entry, so the scanner's quick
/// card and the form show it like a found one.
DrugCatalogEntry packageAsCatalogEntry(Medicine package) {
  final entryId = package.catalogEntryId;
  return DrugCatalogEntry(
    id: entryId ?? '$_packagePrefix${package.id}',
    gtin: entryId != null && entryId.startsWith('mdlp:')
        ? entryId.substring(5)
        : package.gtin,
    name: package.name,
    activeIngredient: package.activeIngredient ?? '',
    form: package.form,
    dosage: package.dosage,
    unit: package.unit,
    manufacturer: package.manufacturer ?? '',
    packageDescription: package.packageDescription ?? '',
    registrationId: package.registrationId ?? '',
    registrationStatus: package.registrationStatus ?? '',
    sourceVersion: package.catalogVersion ?? '',
  );
}

/// `catalogEntryId` to save for [entry]: `null` for a drug that came from
/// a saved package without a catalog entry.
String? savedCatalogEntryId(DrugCatalogEntry entry) =>
    entry.id.startsWith(_packagePrefix) ? null : entry.id;
