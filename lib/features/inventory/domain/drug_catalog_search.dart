import 'dart:math' as math;

import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/inventory/data/mdlp_drug_catalog_service.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_entry.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_group.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_variant.dart';
import 'package:aptechka/features/inventory/domain/drug_name_matching.dart';

/// Rules of the Figma «Добавление / 4 · Поиск по названию» (890:15549):
/// search by trade name and by active ingredient, typo suggestions, and the
/// texts of the «catalog item» rows.

/// A catalog name group with its normalized name and ingredients.
class IndexedDrugGroup {
  IndexedDrugGroup(this.group)
    : name = normalizeDrugQuery(group.name),
      ingredients = {
        for (final entry in group.entries)
          if (entry.activeIngredient.trim().isNotEmpty)
            normalizeDrugQuery(entry.activeIngredient),
      }.toList(growable: false);

  final DrugCatalogGroup group;
  final String name;
  final List<String> ingredients;
}

/// Groups of [entries]; the same list (the catalog keeps one) is grouped
/// once, so reopening «Поиск по названию» does not redo the work.
List<IndexedDrugGroup> indexDrugGroups(List<DrugCatalogEntry> entries) =>
    _indexed[entries] ??= List.unmodifiable([
      for (final group in groupDrugCatalogEntries(entries))
        IndexedDrugGroup(group),
    ]);

final _indexed = Expando<List<IndexedDrugGroup>>();

class DrugSearchResult {
  const DrugSearchResult({
    this.byName = const [],
    this.byIngredient = const [],
    this.ingredient,
    this.similar = const [],
    this.dose,
  });

  /// «200 мг» when the query named a dose (1815:26641): the groups keep only
  /// those packages and the labels say «По названию и дозе».
  final String? dose;

  /// «По названию»: the name starts with the query.
  final List<DrugCatalogGroup> byName;

  /// «Содержат ибупрофен»: other names with the ingredient.
  final List<DrugCatalogGroup> byIngredient;

  /// «ибупрофен» for the «Содержат …» label.
  final String? ingredient;

  /// «Похожие» when nothing matches as typed; the first is «Возможно, вы
  /// искали».
  final List<DrugCatalogGroup> similar;

  bool get isEmpty => byName.isEmpty && byIngredient.isEmpty && similar.isEmpty;
}

final _words = RegExp(r'[a-zа-я0-9]+');

bool _ingredientMatches(String ingredient, String query) =>
    ingredient.startsWith(query) ||
    _words.allMatches(ingredient).any((m) => m.group(0)!.startsWith(query));

/// The query split into a name, a dose («ибупрофен 200», «0,05%») and a
/// form word («нурофен сироп»), as in the prototype (890:15549).
typedef DrugQuery = ({String name, String? dose, String? form});

const _formWords = <String, String>{
  'таблет': 'таблетки',
  'капсул': 'капсулы',
  'сироп': 'сироп',
  'суспенз': 'суспензия',
  'капл': 'капли',
  'спрей': 'спрей',
  'мазь': 'мазь',
  'мази': 'мазь',
  'гел': 'гель',
  'крем': 'крем',
  'порош': 'порошок',
  'раствор': 'раствор',
  'свеч': 'свечи',
  'пластыр': 'пластырь',
};

final _doseToken = RegExp(
  r'^(\d+(?:\.\d+)?)\s*(мг|мкг|г|мл|ме|%)?$',
  caseSensitive: false,
);

DrugQuery parseDrugQuery(String text) {
  final words = normalizeDrugQuery(text).split(' ')
    ..removeWhere((w) => w.isEmpty);
  // «200 мг» comes as two words.
  final joined = <String>[];
  for (final word in words) {
    if (joined.isNotEmpty &&
        RegExp(r'^\d+(?:\.\d+)?$').hasMatch(joined.last) &&
        RegExp(r'^(мг|мкг|г|мл|ме|%)$').hasMatch(word)) {
      joined[joined.length - 1] = '${joined.last}$word';
    } else {
      joined.add(word);
    }
  }
  String? dose;
  String? form;
  final name = <String>[];
  for (final word in joined) {
    final number = _doseToken.firstMatch(word.replaceAll(' ', ''));
    final formWord = _formWords.entries
        .where((e) => word.startsWith(e.key))
        .firstOrNull;
    if (number != null && name.isNotEmpty) {
      dose ??= number.group(1);
    } else if (formWord != null && name.isNotEmpty) {
      form ??= formWord.value;
    } else {
      name.add(word);
    }
  }
  return (name: name.join(' '), dose: dose, form: form);
}

/// The dose number of an entry matches «200» («200 мг», «200 мг/5 мл»).
bool _doseMatches(DrugCatalogEntry entry, String dose) {
  final numbers = RegExp(r'\d+(?:[.,]\d+)?')
      .allMatches(entry.dosage)
      .map((m) => m.group(0)!.replaceAll(',', '.'));
  return numbers.any((n) => double.tryParse(n) == double.tryParse(dose));
}

DrugCatalogGroup? _narrow(DrugCatalogGroup group, DrugQuery query) {
  final entries = [
    for (final entry in group.entries)
      if ((query.dose == null || _doseMatches(entry, query.dose!)) &&
          (query.form == null ||
              normalizeDrugQuery(entry.form).startsWith(
                query.form!.substring(0, math.min(4, query.form!.length)),
              )))
        entry,
  ];
  if (entries.isEmpty) return null;
  if (entries.length == group.entries.length) return group;
  return DrugCatalogGroup(key: group.key, entries: entries);
}

/// «По названию» (exact name first, then the user's own names, then the
/// rest) and «Содержит …»; a misspelt query gets «Похожие». [owned] are
/// name keys of packages already in the kits.
DrugSearchResult searchDrugGroups(
  List<IndexedDrugGroup> groups,
  String text, {
  Set<String> owned = const {},
}) {
  final query = parseDrugQuery(text);
  final name = query.name;
  if (name.isEmpty) return const DrugSearchResult();
  final byName = <DrugCatalogGroup>[];
  final byIngredient = <IndexedDrugGroup>[];
  for (final item in groups) {
    if (item.name.startsWith(name)) {
      if (_narrow(item.group, query) case final group?) byName.add(group);
    } else if (name.length >= 3 &&
        item.ingredients.any((value) => _ingredientMatches(value, name))) {
      if (_narrow(item.group, query) case final group?) {
        byIngredient.add(IndexedDrugGroup(group));
      }
    }
  }
  int rank(DrugCatalogGroup group) {
    final key = normalizeDrugQuery(group.name);
    if (key == name) return 0;
    if (owned.contains(group.key)) return 1;
    return 2;
  }

  int order(DrugCatalogGroup a, DrugCatalogGroup b) {
    final byRank = rank(a).compareTo(rank(b));
    return byRank != 0 ? byRank : 0;
  }

  final dose = query.dose == null
      ? null
      : _doseLabel([
          ...byName,
          for (final item in byIngredient) item.group,
        ], query.dose!);
  if (byName.isNotEmpty || byIngredient.isNotEmpty) {
    final ingredientGroups = [for (final item in byIngredient) item.group]
      ..sort(
        (a, b) => owned.contains(a.key) == owned.contains(b.key)
            ? 0
            : owned.contains(a.key)
            ? -1
            : 1,
      );
    return DrugSearchResult(
      byName: List.of(byName)..sort(order),
      byIngredient: ingredientGroups,
      ingredient: byIngredient.isEmpty
          ? null
          : _ingredientLabel(byIngredient.first.group, name),
      dose: dose,
    );
  }
  final similar = <({DrugCatalogGroup group, int distance})>[];
  for (final item in groups) {
    final distance = drugNameTypoDistance(item.name, name);
    if (distance != null) similar.add((group: item.group, distance: distance));
  }
  similar.sort((a, b) {
    final distance = a.distance.compareTo(b.distance);
    return distance != 0
        ? distance
        : drugNameSortKey(a.group.name)
              .compareTo(drugNameSortKey(b.group.name));
  });
  return DrugSearchResult(similar: [for (final item in similar) item.group]);
}

/// «200 мг» as the catalog writes the matching dose.
String _doseLabel(List<DrugCatalogGroup> groups, String dose) {
  for (final group in groups) {
    for (final entry in group.entries) {
      if (_doseMatches(entry, dose)) {
        final match = RegExp(r'(\d+(?:[.,]\d+)?)\s*(мг|мкг|г|мл|МЕ|%)')
            .firstMatch(entry.dosage);
        if (match != null) {
          return '${match.group(1)!.replaceAll('.', ',')} ${match.group(2)}'
              .replaceAll(' %', '%');
        }
      }
    }
  }
  return dose.replaceAll('.', ',');
}

/// Rows of one search section shown before «Ещё N» (893:17261).
const drugRowsShown = 3;

/// The ingredient the query matched, as written in the catalog, in lower
/// case: «ибупрофен».
String? _ingredientLabel(DrugCatalogGroup group, String query) {
  for (final entry in group.entries) {
    for (final part in entry.activeIngredient.split(RegExp(r'\s*\+\s*'))) {
      if (_ingredientMatches(normalizeDrugQuery(part), query)) {
        return readableDrugText(part).toLowerCase();
      }
    }
  }
  return null;
}

/// «Парацетамол, 500 мг» when every package has the same dose, else the
/// name alone.
String drugGroupTitle(DrugCatalogGroup group) {
  final doses = {
    for (final entry in group.entries)
      if (entry.dosage.trim().isNotEmpty) entry.dosage.trim(),
  };
  return doses.length == 1 &&
          group.entries.every((e) => e.dosage.trim().isNotEmpty)
      ? '${group.name}, ${doses.single}'
      : group.name;
}

/// «Таблетки» from «Таблетки, покрытые пленочной оболочкой».
String shortDrugForm(String form) {
  final word = RegExp(r'[A-Za-zА-Яа-яЁё]+').firstMatch(readableDrugText(form));
  if (word == null) return 'Форма не указана';
  final text = word.group(0)!.toLowerCase();
  return '${text[0].toUpperCase()}${text.substring(1)}';
}

/// «Таблетки, капсулы · 8 вариантов»; with [ingredient] a combination shows
/// its ingredients instead of the count: «Таблетки · ибупрофен + парацетамол».
String drugGroupDetails(DrugCatalogGroup group, {bool ingredient = false}) {
  final forms = <String>[];
  for (final entry in group.entries) {
    final form = shortDrugForm(entry.form).toLowerCase();
    if (!forms.contains(form)) forms.add(form);
  }
  // Three forms at most: some names come in a dozen.
  var formText = forms.length > 3
      ? '${forms.take(3).join(', ')}…'
      : forms.join(', ');
  if (formText.isNotEmpty) {
    formText = '${formText[0].toUpperCase()}${formText.substring(1)}';
  }
  final combination = group.entries.first.activeIngredient.contains('+');
  final tail = ingredient && combination
      ? readableDrugText(group.entries.first.activeIngredient).toLowerCase()
      : russianCount(group.variants.length, 'вариант', 'варианта', 'вариантов');
  return formText.isEmpty ? tail : '$formText · $tail';
}

/// «Нурофен, 200 мг» on a variant row.
String drugVariantTitle(DrugCatalogEntry entry) {
  final dose = entry.dosage.trim();
  return dose.isEmpty ? entry.displayName : '${entry.displayName}, $dose';
}

/// «Таблетки · 10 шт.», «Суспензия · 100 мл».
String drugVariantDetails(DrugCatalogVariant variant) {
  final entry = variant.entry;
  final pieces = variant.package.quantity;
  final description = readableDrugText(entry.packageDescription).trim();
  final String size;
  if (pieces != null) {
    size = '$pieces шт.';
  } else if (description.isEmpty) {
    size = '';
  } else {
    final index = description.toLowerCase().lastIndexOf(' по ');
    final text = index < 0 ? description : description.substring(index + 4);
    size = text.toLowerCase();
  }
  final form = shortDrugForm(entry.form);
  return size.isEmpty ? form : '$form · $size';
}

/// Form chips of «Поиск / Варианты препарата»: «Таблетки · 6».
List<(String, int)> drugVariantForms(List<DrugCatalogVariant> variants) {
  final counts = <String, int>{};
  for (final variant in variants) {
    final form = shortDrugForm(variant.entry.form);
    counts[form] = (counts[form] ?? 0) + 1;
  }
  return [for (final MapEntry(:key, :value) in counts.entries) (key, value)];
}

/// «20 шт.», «100 мл», «30 г» — the size chip of «Сколько … в упаковке»
/// (893:17423); `null` when the catalog does not say.
String? drugVariantSize(DrugCatalogVariant variant) {
  final pieces = variant.package.quantity;
  if (pieces != null) return '$pieces шт.';
  final match = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(мл|г)\b',
    caseSensitive: false,
  ).firstMatch(variant.entry.packageDescription);
  if (match == null) return null;
  final number = double.tryParse(match.group(1)!.replaceAll(',', '.'));
  if (number == null) return null;
  final text = number == number.roundToDouble()
      ? number.toInt().toString()
      : number.toString().replaceAll('.', ',');
  return '$text ${match.group(2)!.toLowerCase()}';
}

double _numberIn(String text) =>
    double.tryParse(
      RegExp(r'\d+(?:[.,]\d+)?')
              .firstMatch(text)
              ?.group(0)
              ?.replaceAll(',', '.') ??
          '',
    ) ??
    double.infinity;

/// The three steps of «Поиск / Варианты препарата» (893:17423): form, dose
/// and package size, each narrowing the next; a step with one option is
/// skipped (1833:26928).
class DrugVariantSteps {
  DrugVariantSteps(this.variants, {this.form, this.dose, this.size});

  final List<DrugCatalogVariant> variants;
  final String? form;
  final String? dose;
  final String? size;

  // Every list below is worked out once per instance. They used to be
  // getters calling one another for each variant: «Ибупрофен» (115
  // variants) took 20 s on a Mac and 38 s on an iPhone to open.
  late final List<String> _shortForms = [
    for (final variant in variants) shortDrugForm(variant.entry.form),
  ];

  /// «Таблетки 61», «Суспензия 21»: most packages first.
  late final List<(String, int)> forms = () {
    final counts = <String, int>{};
    for (final value in _shortForms) {
      counts[value] = (counts[value] ?? 0) + 1;
    }
    final list = [for (final e in counts.entries) (e.key, e.value)];
    list.sort((a, b) => b.$2.compareTo(a.$2));
    return list;
  }();

  late final String? chosenForm = forms.length == 1 ? forms.single.$1 : form;

  late final List<DrugCatalogVariant> _ofForm = [
    for (var i = 0; i < variants.length; i++)
      if (chosenForm == null || _shortForms[i] == chosenForm) variants[i],
  ];

  /// «200 мг», «400 мг» of the chosen form, smallest first.
  late final List<String> doses = {
    for (final variant in _ofForm)
      if (variant.entry.dosage.trim().isNotEmpty) variant.entry.dosage.trim(),
  }.toList()..sort((a, b) => _numberIn(a).compareTo(_numberIn(b)));

  late final String? chosenDose = doses.length <= 1 ? doses.firstOrNull : dose;

  late final List<DrugCatalogVariant> _ofDose = [
    for (final variant in _ofForm)
      if (chosenDose == null || variant.entry.dosage.trim() == chosenDose)
        variant,
  ];

  late final List<String?> _sizesOfDose = [
    for (final variant in _ofDose) drugVariantSize(variant),
  ];

  /// «10 шт.», «20 шт.», smallest first.
  late final List<String> sizes = {
    for (final value in _sizesOfDose) ?value,
  }.toList()..sort((a, b) => _numberIn(a).compareTo(_numberIn(b)));

  /// Steps on screen: one option means nothing to choose.
  bool get showForm => forms.length > 1;
  bool get showDose => doses.length > 1;
  bool get showSize => sizes.length > 1;

  /// Nothing to choose: one form, one dose and one size, even if the
  /// catalog has several such packages (ТераФлю 325 мг — two GTINs with the
  /// same 10 sachets). The screen then opens the form at once.
  bool get hasChoice => showForm || showDose || showSize;

  /// The package to open: «Другое» size or a single one takes the first of
  /// the chosen form and dose.
  DrugCatalogVariant? get result {
    if (showForm && form == null) return null;
    if (showDose && dose == null) return null;
    final candidates = _ofDose;
    if (candidates.isEmpty) return null;
    if (!showSize || size == null || size == otherSize) {
      return showSize && size == null ? null : candidates.first;
    }
    final index = _sizesOfDose.indexOf(size);
    return index < 0 ? candidates.first : candidates[index];
  }

  static const otherSize = 'Другое';
}

/// «таблетках», «суспензии»: the form after «бывает только в».
String formPrepositional(String form) {
  final lower = form.toLowerCase();
  for (final (stem, word) in const [
    ('таблет', 'таблетках'),
    ('капсул', 'капсулах'),
    ('суспенз', 'суспензии'),
    ('сироп', 'сиропе'),
    ('капл', 'каплях'),
    ('мазь', 'мази'),
    ('гел', 'геле'),
    ('спрей', 'спрее'),
    ('раствор', 'растворе'),
    ('крем', 'креме'),
    ('порош', 'порошке'),
    ('свеч', 'свечах'),
  ]) {
    if (lower.startsWith(stem)) return word;
  }
  return 'форме «$form»';
}
