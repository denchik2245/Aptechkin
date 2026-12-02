import 'dart:convert';

import 'package:aptechka/features/inventory/domain/drug_catalog_entry.dart';
import 'package:aptechka/features/inventory/domain/drug_name_matching.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

final _gtinPattern = RegExp(r'^\d{14}$');

/// Lower case, «ё» → «е», «,» → «.», and every run of spaces and the marks
/// ® ™ + - – — becomes one space; leading and trailing spaces are trimmed
/// first. One pass without regular expressions: it runs for every catalog
/// row (74 791) when the catalog opens, and the regex version took about
/// 1.3 s of the 2.1 s.
String normalizeDrugQuery(String value) {
  final text = value.trim().toLowerCase();
  final out = StringBuffer();
  var space = false;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (_isQuerySeparator(unit)) {
      space = true;
      continue;
    }
    if (space) {
      out.writeCharCode(0x20);
      space = false;
    }
    out.writeCharCode(switch (unit) {
      0x451 => 0x435, // ё → е
      0x2C => 0x2E, // , → .
      _ => unit,
    });
  }
  if (space) out.writeCharCode(0x20);
  return out.toString();
}

/// The marks ® ™ + - – — and the characters of `\s`.
bool _isQuerySeparator(int unit) => switch (unit) {
  0xAE || 0x2122 || 0x2B || 0x2D || 0x2013 || 0x2014 => true,
  0x20 || 0x09 || 0x0A || 0x0B || 0x0C || 0x0D || 0xA0 || 0x1680 => true,
  >= 0x2000 && <= 0x200A => true,
  0x2028 || 0x2029 || 0x202F || 0x205F || 0x3000 || 0xFEFF => true,
  _ => false,
};

// Russian names come first; ё is sorted together with е. Keep all GTIN variants.
String drugNameSortKey(String name) {
  final normalized = normalizeDrugQuery(name);
  final first = normalized.isEmpty ? 0 : normalized.codeUnitAt(0);
  final group = first >= 0x430 && first <= 0x44f
      ? 0
      : first >= 0x61 && first <= 0x7a
      ? 1
      : 2;
  return '$group:$normalized';
}

List<DrugCatalogEntry> alphabetizeDrugEntries(List<DrugCatalogEntry> entries) {
  // Keys are built once per row, not on each of the ~1.2 million comparisons.
  final names = [for (final entry in entries) drugNameSortKey(entry.name)];
  final variants = [
    for (final entry in entries)
      '${entry.form} ${entry.dosage} ${entry.manufacturer} '
          '${entry.packageDescription}',
  ];
  final order = List<int>.generate(entries.length, (i) => i)
    ..sort((a, b) {
      final name = names[a].compareTo(names[b]);
      if (name != 0) return name;
      final status = (entries[a].isInactive ? 1 : 0).compareTo(
        entries[b].isInactive ? 1 : 0,
      );
      if (status != 0) return status;
      final variant = variants[a].compareTo(variants[b]);
      return variant != 0 ? variant : entries[a].id.compareTo(entries[b].id);
    });
  return List<DrugCatalogEntry>.unmodifiable([
    for (final i in order) entries[i],
  ]);
}

class MdlpDrugCatalogService implements DrugCatalogService {
  MdlpDrugCatalogService({Future<String> Function()? loadAsset})
    : _loadAsset =
          loadAsset ??
          (() =>
              rootBundle.loadString('assets/drug_catalog/mdlp_catalog.json'));

  final Future<String> Function() _loadAsset;
  Future<_CatalogData>? _pending;
  _CatalogData? _loaded;

  @override
  String get sourceLabel {
    final metadata = _loaded?.metadata;
    if (metadata == null) return 'МДЛП · Честный знак · полная выгрузка';
    final date = (metadata['validDate'] as String)
        .split('-')
        .reversed
        .join('.');
    return 'МДЛП · $date · ${metadata['recordCount']} записей';
  }

  Future<_CatalogData> _catalog() async {
    if (_loaded != null) return _loaded!;
    final pending = _pending ??= _loadAsset().then(
      (raw) => compute(_parseCatalog, raw),
    );
    try {
      return _loaded = await pending;
    } catch (_) {
      // A transient asset loading failure must remain retryable.
      if (identical(_pending, pending)) _pending = null;
      rethrow;
    }
  }

  @override
  Future<List<DrugCatalogEntry>> listAll() async =>
      (await _catalog()).alphabeticalEntries;

  @override
  Future<List<DrugCatalogEntry>> search(String query, {int limit = 6}) async {
    final normalized = normalizeDrugQuery(query);
    if (normalized.length < 2 || limit <= 0) return const [];
    final catalog = await _catalog();
    final index = catalog.searchIndex;
    final words = normalized.split(' ');
    // Exact matches precede typo suggestions; status breaks equal relevance.
    // Every source row remains addressable by GTIN; search avoids identical
    // cards. Exact ranks are 0–3 and typo ranks 4+, so the typo pass runs
    // only when the exact matches do not fill [limit].
    final buckets = List.generate(12, (_) => <DrugCatalogEntry>[]);
    final seen = <String>{};
    void add(DrugCatalogEntry entry, int rank) {
      if (!seen.add(_fingerprint(entry))) return;
      final bucket = buckets[rank * 2 + (entry.isInactive ? 1 : 0)];
      if (bucket.length < limit) bucket.add(entry);
    }

    final exact = List<bool>.filled(catalog.entries.length, false);
    for (var i = 0; i < catalog.entries.length; i++) {
      if (!words.every(index.text[i].contains)) continue;
      exact[i] = true;
      final name = index.names[i];
      add(
        catalog.entries[i],
        name == normalized
            ? 0
            : name.startsWith(normalized)
            ? 1
            : name.contains(normalized)
            ? 2
            : 3,
      );
    }
    if (buckets.fold(0, (sum, items) => sum + items.length) < limit) {
      final typoDistances = <String, int>{};
      for (var i = 0; i < catalog.entries.length; i++) {
        if (exact[i]) continue;
        final name = index.names[i];
        final distance = typoDistances.putIfAbsent(
          name,
          () => drugNameTypoDistance(name, normalized) ?? -1,
        );
        if (distance >= 0) add(catalog.entries[i], 3 + distance);
      }
    }
    return buckets.expand((items) => items).take(limit).toList(growable: false);
  }

  static String _fingerprint(DrugCatalogEntry entry) => [
    entry.name,
    entry.activeIngredient,
    entry.form,
    entry.dosage,
    entry.manufacturer,
    entry.packageDescription,
    entry.registrationId,
    entry.registrationStatus,
  ].join('\u0001');

  @override
  Future<DrugCatalogEntry?> findByGtin(String gtin) async =>
      (await _catalog()).byGtin[gtin];
}

class _CatalogData {
  _CatalogData(
    this.metadata,
    this.entries,
    this.byGtin,
    this.alphabeticalEntries,
  );
  final Map<String, dynamic> metadata;
  final List<DrugCatalogEntry> entries;
  final Map<String, DrugCatalogEntry> byGtin;
  final List<DrugCatalogEntry> alphabeticalEntries;

  /// Normalized names and search texts for [MdlpDrugCatalogService.search]
  /// (the field under «Препарат»), built on the first search: «Поиск по
  /// названию» does not need them, and opening it stays fast.
  late final _SearchIndex searchIndex = _SearchIndex.of(entries);
}

class _SearchIndex {
  _SearchIndex(this.names, this.text);

  /// Each catalog string is normalized once: 74 791 rows share about
  /// 116 000 different strings.
  factory _SearchIndex.of(List<DrugCatalogEntry> entries) {
    final cache = <String, String>{};
    String norm(String value) =>
        cache.putIfAbsent(value, () => normalizeDrugQuery(value));
    return _SearchIndex(
      [for (final entry in entries) norm(entry.name)],
      [
        for (final entry in entries)
          // Fields joined after normalizing: the words of a query have no
          // spaces, so this matches the same rows as normalizing the whole.
          [
            entry.name,
            entry.activeIngredient,
            entry.form,
            entry.dosage,
            entry.manufacturer,
            entry.packageDescription,
            entry.registrationId,
          ].map(norm).join(' '),
      ],
    );
  }

  final List<String> names;
  final List<String> text;
}

_CatalogData _parseCatalog(String raw) {
  final data = jsonDecode(raw) as Map<String, dynamic>;
  const fields = [
    'gtin',
    'name',
    'activeIngredient',
    'form',
    'dosage',
    'unit',
    'manufacturer',
    'packageDescription',
    'registrationId',
    'registrationStatus',
  ];
  if (data['schemaVersion'] != 1 ||
      !listEquals(data['fields'] as List, fields)) {
    throw const FormatException('Неизвестный формат справочника');
  }
  final strings = (data['strings'] as List).cast<String>();
  final entries = <DrugCatalogEntry>[];
  final gtins = <String, DrugCatalogEntry>{};
  final metadata = data['metadata'] as Map<String, dynamic>;
  final sourceVersion = metadata['validDate'] as String;
  for (final rawRow in data['entries'] as List) {
    final row = (rawRow as List).cast<int>();
    if (row.length != fields.length) {
      throw const FormatException('Повреждена запись справочника');
    }
    String cell(int column) => strings[row[column]];
    final gtin = cell(0);
    if (!_gtinPattern.hasMatch(gtin) || gtins.containsKey(gtin)) {
      throw const FormatException('Повреждён GTIN справочника');
    }
    final entry = DrugCatalogEntry(
      id: 'mdlp:$gtin',
      gtin: gtin,
      name: cell(1),
      activeIngredient: cell(2),
      form: cell(3),
      dosage: cell(4),
      unit: cell(5),
      manufacturer: cell(6),
      packageDescription: cell(7),
      registrationId: cell(8),
      registrationStatus: cell(9),
      sourceVersion: sourceVersion,
    );
    entries.add(entry);
    gtins[gtin] = entry;
  }
  if (entries.isEmpty ||
      entries.length != metadata['recordCount'] ||
      DateTime.tryParse(metadata['validDate'] as String) == null) {
    throw const FormatException('Неполный справочник');
  }
  return _CatalogData(
    metadata,
    entries,
    gtins,
    alphabetizeDrugEntries(entries),
  );
}
