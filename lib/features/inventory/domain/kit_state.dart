import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/kit_search.dart';
import 'package:aptechka/features/inventory/domain/package_detail.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/medicines/domain/medicine_purpose.dart';
import 'package:aptechka/features/medicines/domain/stock_level.dart';

/// Categories of «Что есть от…» (863:12157), built from the «Для чего»
/// marks. The enum name is used in the route.
enum KitCategory {
  fever('Температура и боль', 'purpose/fever', [
    MedicinePurpose.fever,
    MedicinePurpose.headache,
  ], 'Нет лекарств от температуры и боли'),
  cold('Простуда', 'purpose/runny_nose', [
    MedicinePurpose.cold,
  ], 'Нет лекарств от простуды'),
  musclesAndJoints('Мышцы и суставы', 'purpose/wounds', [
    MedicinePurpose.musclesAndJoints,
  ], 'Нет средств для мышц и суставов'),
  ear('Боль в ухе', 'purpose/ear', [
    MedicinePurpose.ear,
  ], 'Нет лекарств от боли в ухе'),
  allergy('Аллергия', 'purpose/allergy', [
    MedicinePurpose.allergy,
  ], 'Нет лекарств от аллергии'),
  wounds('Ушибы и раны', 'purpose/wounds', [
    MedicinePurpose.wounds,
  ], 'Нет средств от ушибов и ран'),
  runnyNose('Насморк', 'purpose/runny_nose', [
    MedicinePurpose.runnyNose,
  ], 'Нет лекарств от насморка'),
  cough('Кашель', 'purpose/cough', [
    MedicinePurpose.cough,
  ], 'Нет лекарств от кашля'),
  throat('Горло', 'purpose/throat', [
    MedicinePurpose.throat,
  ], 'Нет лекарств для горла'),
  stomach('Живот', 'purpose/stomach', [
    MedicinePurpose.stomach,
  ], 'Нет лекарств для живота');

  const KitCategory(this.label, this.icon, this.purposes, this.emptyTitle);
  final String label;

  /// «icons / Purpose» icon in `assets/icons/figma/`.
  final String icon;
  final List<MedicinePurpose> purposes;

  /// Title of «Пустая категория» (863:12448).
  final String emptyTitle;

  /// «Ни в одной аптечке нет лекарств с отметкой «Аллергия». …».
  String get emptyText {
    final marks = [for (final purpose in purposes) '«${purpose.label}»'];
    final mark = marks.length == 1
        ? 'отметкой ${marks.single}'
        : 'отметками ${marks.join(' или ')}';
    return 'Ни в одной аптечке нет лекарств с $mark. Если такое лекарство '
        'уже есть, добавьте отметку в его карточке.';
  }

  static KitCategory? parse(String? value) =>
      values.where((item) => item.name == value).firstOrNull;
}

/// «category row» tones (1677:24431): fail — expired or used up,
/// warning — low, expiring soon or opened with little time left, ok — at
/// least one package in order, none — nothing in this kit.
enum CategoryTone { fail, warning, ok, none }

/// What is wrong with one package of a category, the worst first.
enum _Problem { expired, usedUp, low, soon }

/// One category of one kit.
class KitCategoryState {
  const KitCategoryState({
    required this.category,
    required this.tone,
    required this.reason,
    required this.here,
    required this.elsewhere,
    this.problem,
    this.expiringSoon = false,
  });

  final KitCategory category;
  final CategoryTone tone;

  /// Second line of the row, with the medicine: «Отофизин — срок истёк»,
  /// «Ибупрофен, Парацетамол», «Есть на «Даче»».
  final String reason;

  /// Every package of the category in the kit, soonest date first.
  final List<Medicine> here;

  /// Usable packages of the category in the other kits.
  final List<Medicine> elsewhere;

  /// The package behind a fail or warning row.
  final Medicine? problem;

  /// A warning row because [problem] expires soon (not because it is low).
  final bool expiringSoon;

  /// Nothing of the category anywhere: «Пустая категория».
  bool get isEmpty => here.isEmpty && elsewhere.isEmpty;

  bool get needsAttention =>
      tone == CategoryTone.fail || tone == CategoryTone.warning;
}

/// The three groups of «Что есть от…» (1677:24971).
class KitCategoryGroups {
  const KitCategoryGroups(this.attention, this.present, this.missing);

  /// «Требуют внимания»: packages here, none in order.
  final List<KitCategoryState> attention;

  /// «Есть»: at least one package in order.
  final List<KitCategoryState> present;

  /// «Нет в «Доме»»: nothing here; those found in other kits first.
  final List<KitCategoryState> missing;
}

_Problem? _problemOf(
  Medicine package,
  DateTime now,
  int warningDays,
  int lowStockThreshold,
) {
  if (expiredAfterOpening(package, now) ||
      package.statusAt(now, warningDays: warningDays) ==
          MedicineStatus.expired) {
    return _Problem.expired;
  }
  if (isUsedUp(package)) return _Problem.usedUp;
  final kind = stockKindOf(package);
  if ((kind == StockKind.count && package.quantity <= lowStockThreshold) ||
      (kind == StockKind.level &&
          package.stockLevel == StockLevel.almostEmpty)) {
    return _Problem.low;
  }
  if (package.statusAt(now, warningDays: warningDays) ==
      MedicineStatus.expiringSoon) {
    return _Problem.soon;
  }
  return null;
}

bool _usable(Medicine package, DateTime now, int warningDays) =>
    !isUsedUp(package) &&
    !expiredAfterOpening(package, now) &&
    package.statusAt(now, warningDays: warningDays) != MedicineStatus.expired;

String _reason(Medicine package, _Problem problem, DateTime now) {
  final name = package.name;
  switch (problem) {
    case _Problem.expired:
      return '$name — срок истёк';
    case _Problem.usedUp:
      return '$name — закончился';
    case _Problem.low:
      return '$name — ${amountLabel(package).toLowerCase()}';
    case _Problem.soon:
      final days = package.daysUntilExpiry(now) ?? 0;
      final left = days <= 0 ? 'сегодня' : 'ещё ${_days(days)}';
      return package.openedAt != null
          ? '$name — вскрыт, $left'
          : '$name — истекает${days <= 0 ? ' сегодня' : ' через ${_days(days)}'}';
  }
}

/// Rows of «Что есть от…» for [kitId].
KitCategoryGroups kitCategories(
  AppState state,
  String kitId,
  DateTime now, {
  int warningDays = 30,
  int lowStockThreshold = 2,
}) {
  final rows = [
    for (final category in KitCategory.values)
      kitCategory(
        state,
        kitId,
        category,
        now,
        warningDays: warningDays,
        lowStockThreshold: lowStockThreshold,
      ),
  ];
  return KitCategoryGroups(
    [
      ...rows.where((row) => row.tone == CategoryTone.fail),
      ...rows.where((row) => row.tone == CategoryTone.warning),
    ],
    rows.where((row) => row.tone == CategoryTone.ok).toList(),
    [
      ...rows.where((r) => r.tone == CategoryTone.none && !r.isEmpty),
      ...rows.where((r) => r.tone == CategoryTone.none && r.isEmpty),
    ],
  );
}

KitCategoryState kitCategory(
  AppState state,
  String kitId,
  KitCategory category,
  DateTime now, {
  int warningDays = 30,
  int lowStockThreshold = 2,
}) {
  bool inCategory(Medicine package) => category.purposes.any(package.isFor);
  final here = [
    for (final package in state.medicinesIn(kitId))
      if (inCategory(package)) package,
  ]..sort(compareByExpiry);
  final elsewhere = [
    for (final kit in state.pharmacies)
      if (kit.id != kitId)
        for (final package in state.medicinesIn(kit.id))
          if (inCategory(package) && _usable(package, now, warningDays))
            package,
  ]..sort(compareByExpiry);
  if (here.isEmpty) {
    return KitCategoryState(
      category: category,
      tone: CategoryTone.none,
      reason: elsewhere.isEmpty
          ? 'Нет ни в одной аптечке'
          : 'Есть ${_inKitsShort(state, elsewhere)}',
      here: here,
      elsewhere: elsewhere,
    );
  }
  final problems = {
    for (final package in here)
      package: _problemOf(package, now, warningDays, lowStockThreshold),
  };
  final fine = [
    for (final package in here)
      if (problems[package] == null) package,
  ];
  if (fine.isNotEmpty) {
    final names = {for (final package in fine) package.name}.toList();
    return KitCategoryState(
      category: category,
      tone: CategoryTone.ok,
      reason: names.length == 1
          ? '${names.single} · ${amountLabel(fine.first).toLowerCase()}'
          : names.join(', '),
      here: here,
      elsewhere: elsewhere,
    );
  }
  final worst = _Problem.values.firstWhere(problems.containsValue);
  final package = here.firstWhere((item) => problems[item] == worst);
  return KitCategoryState(
    category: category,
    tone: worst == _Problem.expired || worst == _Problem.usedUp
        ? CategoryTone.fail
        : CategoryTone.warning,
    reason: _reason(package, worst, now),
    here: here,
    elsewhere: elsewhere,
    problem: package,
    expiringSoon: worst == _Problem.soon,
  );
}

/// «на «Даче»», «в «Доме»», «в аптечках «Дача» и «Машина»».
String _inKitsShort(AppState state, List<Medicine> packages) {
  final ids = {for (final package in packages) package.pharmacyId}.toList();
  if (ids.length == 1) {
    return kitLocativeLower(state.kitName(ids.single));
  }
  final names = [for (final id in ids) '«${state.kitName(id)}»'];
  return 'в аптечках ${names.sublist(0, names.length - 1).join(', ')} '
      'и ${names.last}';
}

/// Subtitle of «Что есть от…» in the kit menu (827:6006):
/// «3 категории требуют внимания».
String kitStateSummary(KitCategoryGroups groups) {
  final count = groups.attention.length;
  if (count == 0) return 'Всё в порядке';
  final verb = count % 10 == 1 && count % 100 != 11 ? 'требует' : 'требуют';
  return '${russianCount(count, 'категория', 'категории', 'категорий')} '
      '$verb внимания';
}

enum CategoryBannerTone { warning, fail, info }

/// The «status banner» of «Что есть от… / Категория».
class CategoryBanner {
  const CategoryBanner(this.tone, this.title, this.text);
  final CategoryBannerTone tone;
  final String title;
  final String text;
}

/// «Скоро истечёт» (863:12343), «Осталось мало» (1677:25938), «Срок
/// истёк» (1677:25711), «В «Доме» нет» (1677:25822); `null` for a category
/// in order or with nothing at all.
CategoryBanner? categoryBanner(
  AppState state,
  String kitId,
  KitCategoryState row,
  DateTime now,
) {
  final other = row.elsewhere.isEmpty
      ? 'В других аптечках годных нет'
      : foundInKitsText(state, row.elsewhere, verb: 'Ещё есть');
  final package = row.problem;
  switch (row.tone) {
    case CategoryTone.ok:
      return null;
    case CategoryTone.none:
      if (row.elsewhere.isEmpty) return null;
      final ids = {for (final item in row.elsewhere) item.pharmacyId};
      final where = ids.length == 1
          ? _withPlace(
              'Есть ${kitLocativeLower(state.kitName(ids.single))}',
              row.elsewhere,
            )
          : 'Есть ${_inKitsShort(state, row.elsewhere)}';
      return CategoryBanner(
        CategoryBannerTone.info,
        '${kitLocative(state.kitName(kitId))} нет',
        '$where. Можно перенести, если нужно держать под рукой',
      );
    case CategoryTone.fail:
      final today = DateTime(now.year, now.month, now.day);
      final days = package?.effectiveExpiryDate == null
          ? 0
          : today.difference(package!.effectiveExpiryDate!).inDays;
      if (package != null && isUsedUp(package)) {
        return CategoryBanner(
          CategoryBannerTone.fail,
          'Закончилось',
          '${package.name} закончился. $other',
        );
      }
      return CategoryBanner(
        CategoryBannerTone.fail,
        'Срок истёк',
        '${package?.name ?? ''} истёк '
            '${days <= 0 ? 'сегодня' : '${_days(days)} назад'} — его лучше '
            'убрать. $other',
      );
    case CategoryTone.warning:
      if (package == null) return null;
      final days = package.daysUntilExpiry(now) ?? 0;
      if (row.expiringSoon) {
        final first = package.openedAt != null
            ? '${package.name} вскрыт — использовать '
                  '${days <= 0 ? 'сегодня' : 'ещё ${_days(days)}'}'
            : '${package.name} истекает '
                  '${days <= 0 ? 'сегодня' : 'через ${_days(days)}'}';
        return CategoryBanner(
          CategoryBannerTone.warning,
          'Скоро истечёт',
          '$first. $other',
        );
      }
      return CategoryBanner(
        CategoryBannerTone.warning,
        'Осталось мало',
        '${row.reason}. $other',
      );
  }
}

/// «Есть на «Даче» — ящик в прихожей» when all lie in one place.
String _withPlace(String text, List<Medicine> packages) {
  final places = {for (final package in packages) package.location.trim()};
  if (places.length != 1 || places.single.isEmpty) return text;
  final place = places.single;
  return '$text — ${place[0].toLowerCase()}${place.substring(1)}';
}

String _days(int n) => russianCount(n, 'день', 'дня', 'дней');

extension on AppState {
  String kitName(String id) =>
      pharmacies.where((kit) => kit.id == id).firstOrNull?.name ?? '';
}
