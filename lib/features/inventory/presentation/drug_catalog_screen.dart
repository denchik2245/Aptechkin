import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_chip.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/empty_state_card.dart';
import 'package:aptechka/core/ui/nav_bars.dart';
import 'package:aptechka/core/ui/search_field.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/data/drug_catalog_service.dart';
import 'package:aptechka/features/inventory/data/recent_searches.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_group.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_search.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart';
import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/inventory/presentation/widgets/catalog_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Figma «Добавление препарата / 4 · Поиск по названию» (890:15549):
/// «Поиск / Начало» (recent searches, packages the user adds most),
/// «Результаты» (by name and by active ingredient), «Опечатка» («Возможно,
/// вы искали» and similar names) and «Ничего не найдено».
class DrugCatalogScreen extends ConsumerStatefulWidget {
  const DrugCatalogScreen({this.initialQuery = '', this.boundCode, super.key});

  /// «Найти вручную» of the all-kits search passes what was searched.
  final String initialQuery;

  /// A scanned code the catalog does not know («Нет в справочнике»): the
  /// form saves it on the package of the chosen drug.
  final String? boundCode;

  Map<String, String> get _codeParameter => {'code': ?boundCode};

  @override
  ConsumerState<DrugCatalogScreen> createState() => _DrugCatalogScreenState();
}

class _DrugCatalogScreenState extends ConsumerState<DrugCatalogScreen> {
  late final _query = TextEditingController(text: widget.initialQuery);
  final _scroll = ScrollController();
  List<IndexedDrugGroup> _groups = const [];
  DrugSearchResult _result = const DrugSearchResult();
  List<String> _recent = const [];
  bool _loading = true;
  bool _failed = false;
  bool _opening = false;

  /// Sections opened with «Ещё N …».
  bool _allByName = false;
  bool _allByIngredient = false;

  @override
  void initState() {
    super.initState();
    _load();
    RecentSearches.drugs.load().then((value) {
      if (mounted) setState(() => _recent = value);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final entries = await ref.read(drugCatalogServiceProvider).listAll();
      if (!mounted) return;
      setState(() {
        _groups = indexDrugGroups(entries);
        _loading = false;
        _result = searchDrugGroups(_groups, _query.text, owned: _owned());
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// Name keys of the packages in the kits: they come first.
  Set<String> _owned() {
    final state = ref.read(appControllerProvider).asData?.value;
    return {
      for (final medicine in state?.medicines ?? const [])
        drugCatalogNameKey(medicine.name),
    };
  }

  void _search(String text) {
    setState(() {
      _result = searchDrugGroups(_groups, text, owned: _owned());
      _allByName = false;
      _allByIngredient = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _setQuery(String text) {
    _query.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _search(text);
  }

  void _done() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.inventory);
    }
  }

  Future<void> _openForm() async {
    if (_opening) return;
    _opening = true;
    FocusScope.of(context).unfocus();
    try {
      final saved = await context.push<bool>(
        Uri(
          path: AppRoutes.medicineNew,
          queryParameters: widget._codeParameter,
        ).toString(),
      );
      if (mounted && saved == true) _done();
    } finally {
      _opening = false;
    }
  }

  Future<void> _openGroup(
    DrugCatalogGroup group, {
    Map<String, String> preselect = const {},
  }) async {
    if (_opening) return;
    _opening = true;
    FocusScope.of(context).unfocus();
    RecentSearches.drugs.remember(group.name).then((value) {
      if (mounted) setState(() => _recent = value);
    });
    try {
      final saved = await context.push<bool>(
        Uri(
          path: AppRoutes.medicineVariants,
          queryParameters: {
            'name': group.key,
            ...preselect,
            ...widget._codeParameter,
          },
        ).toString(),
        extra: group,
      );
      if (mounted && saved == true) _done();
    } finally {
      _opening = false;
    }
  }

  /// The barcode button of the empty field: a found package goes straight
  /// to the form.
  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final gtin = await context.push<String>(AppRoutes.scannerPick);
    if (gtin == null || !mounted) return;
    final entry = await ref.read(drugCatalogServiceProvider).findByGtin(gtin);
    if (!mounted) return;
    if (entry == null) {
      showAppToast(context, 'Не нашли препарат по коду');
      return;
    }
    final saved = await context.push<bool>(
      Uri(
        path: AppRoutes.medicineNew,
        queryParameters: {'catalog': gtin, 'source': 'barcode'},
      ).toString(),
      extra: entry,
    );
    if (mounted && saved == true) _done();
  }

  /// «Уже есть в аптечках» (893:17164): catalog names the user keeps, most
  /// packages first, with «У вас: таблетки, 200 мг».
  List<({DrugCatalogGroup group, String form, String dose, String kit})>
  _owned3() {
    final state = ref.watch(appControllerProvider).asData?.value;
    if (state == null || _groups.isEmpty) return const [];
    final counts = <String, int>{};
    final sample = <String, Medicine>{};
    for (final medicine in state.medicines) {
      final key = drugCatalogNameKey(medicine.name);
      counts[key] = (counts[key] ?? 0) + 1;
      sample[key] ??= medicine;
    }
    final byKey = {for (final item in _groups) item.group.key: item.group};
    final keys = counts.keys.where(byKey.containsKey).toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return [
      for (final key in keys.take(3))
        (
          group: byKey[key]!,
          form: shortDrugForm(sample[key]!.form),
          dose: sample[key]!.dosage.trim(),
          kit: state.kitById(sample[key]!.pharmacyId)?.name ?? '',
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const TitleNavBar.modal(title: 'Найти по названию'),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: _body(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final palette = context.palette;
    final bottom = 24 + MediaQuery.viewPaddingOf(context).bottom;
    final rows = <Widget Function()>[];
    void gap(double height) => rows.add(() => SizedBox(height: height));
    void label(String text) => rows.add(
      () => Semantics(
        header: true,
        child: Text(
          text,
          style: AppTypography.bodyMedium.copyWith(
            color: palette.textSecondary,
          ),
        ),
      ),
    );
    void groups(List<DrugCatalogGroup> items, {bool ingredient = false}) {
      for (var i = 0; i < items.length; i++) {
        final group = items[i];
        final form = group.entries.first;
        gap(8);
        rows.add(
          () => CatalogListItem(
            key: ValueKey('catalog-group-${group.key}'),
            title: drugGroupTitle(group),
            details: drugGroupDetails(group, ingredient: ingredient),
            gtin: group.entries
                .map((entry) => entry.gtin)
                .whereType<String>()
                .firstOrNull,
            photoName: group.name,
            formIcon: formIcon(form.form, unit: form.unit),
            onTap: () => _openGroup(group),
          ),
        );
      }
    }

    /// «Ещё 15 по названию», «Ещё 63 препарата» (893:17261).
    void more(int hidden, String text, VoidCallback onTap) {
      if (hidden <= 0) return;
      gap(4);
      rows.add(
        () => Align(
          alignment: Alignment.centerLeft,
          child: AppLinkButton(label: text, onPressed: onTap),
        ),
      );
    }

    void manual() {
      // 20 to the text; the 44 pt link centres its 22 pt line.
      gap(9);
      rows.add(
        () => Align(
          alignment: Alignment.centerLeft,
          child: AppLinkButton(
            label: 'Нет в справочнике? Заполнить вручную',
            onPressed: _openForm,
          ),
        ),
      );
    }

    final query = _query.text.trim();
    if (_loading) {
      // Not in Figma: a spinner and the way out while the 74 791 rows load.
      gap(20);
      rows.add(
        () => Semantics(
          liveRegion: true,
          child: Row(
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: palette.brandPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Загружаем справочник препаратов…',
                  style: AppTypography.bodySmall.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      manual();
    } else if (_failed) {
      gap(20);
      rows.add(
        () => Text(
          'Справочник недоступен',
          style: AppTypography.bodyMedium.copyWith(color: palette.textPrimary),
        ),
      );
      gap(12);
      rows.add(
        () =>
            AppButton.secondary(label: 'Повторить загрузку', onPressed: _load),
      );
      manual();
    } else if (query.isEmpty) {
      if (_recent.isNotEmpty) {
        gap(20);
        label('Недавние');
        gap(8);
        rows.add(
          () => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in _recent)
                AppChip(
                  label: item,
                  icon: 'search-16',
                  tintIcon: true,
                  selected: false,
                  onTap: () => _setQuery(item),
                ),
            ],
          ),
        );
      }
      final owned = _owned3();
      if (owned.isNotEmpty) {
        gap(20);
        label('Уже есть в аптечках');
        for (final item in owned) {
          gap(8);
          rows.add(
            () => CatalogListItem(
              key: ValueKey('catalog-owned-${item.group.key}'),
              title: item.group.name,
              details: [
                'У вас: ${item.form.toLowerCase()}',
                if (item.dose.isNotEmpty) item.dose,
              ].join(', '),
              gtin: item.group.entries
                  .map((entry) => entry.gtin)
                  .whereType<String>()
                  .firstOrNull,
              photoName: item.group.name,
              formIcon: formIcon(item.form),
              onTap: () => _openGroup(
                item.group,
                preselect: {
                  'form': item.form,
                  if (item.dose.isNotEmpty) 'dose': item.dose,
                  if (item.kit.isNotEmpty) 'kit': item.kit,
                },
              ),
            ),
          );
        }
      }
      manual();
    } else if (_result.isEmpty) {
      gap(80);
      rows.add(
        () => Center(
          child: EmptyStateCard(
            image: 'assets/illustrations/onboarding/empty-medicines.webp',
            imageZoom: 1.1146,
            title: 'Не нашли в справочнике',
            text:
                'В справочнике только лекарства, БАДов в нём нет. Заполните '
                'карточку сами — хватит названия, формы и срока',
            buttonLabel: 'Заполнить вручную',
            onPressed: _openForm,
          ),
        ),
      );
    } else if (_result.byName.isEmpty && _result.byIngredient.isEmpty) {
      final suggestion = _result.similar.first;
      gap(20);
      rows.add(
        () => Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Возможно, вы искали',
              style: AppTypography.bodySmall.copyWith(
                color: palette.textSecondary,
              ),
            ),
            AppChip(
              label: suggestion.name,
              selected: false,
              onTap: () => _setQuery(suggestion.name),
            ),
          ],
        ),
      );
      gap(20);
      label('Похожие');
      groups(_result.similar);
      manual();
    } else {
      final dose = _result.dose;
      final byName = _result.byName;
      if (byName.isNotEmpty) {
        gap(20);
        label(dose == null ? 'По названию' : 'По названию и дозе');
        groups(_allByName ? byName : byName.take(drugRowsShown).toList());
        if (!_allByName) {
          final hidden = byName.length - drugRowsShown;
          more(
            hidden,
            'Ещё $hidden по названию',
            () => setState(() => _allByName = true),
          );
        }
      }
      final byIngredient = _result.byIngredient;
      if (byIngredient.isNotEmpty) {
        gap(20);
        final ingredient = _result.ingredient ?? query.toLowerCase();
        label(
          dose == null ? 'Содержат $ingredient' : 'Содержат $ingredient, $dose',
        );
        groups(
          _allByIngredient
              ? byIngredient
              : byIngredient.take(drugRowsShown).toList(),
          ingredient: true,
        );
        if (!_allByIngredient) {
          final hidden = byIngredient.length - drugRowsShown;
          more(
            hidden,
            'Ещё ${russianCount(hidden, 'препарат', 'препарата', 'препаратов')}',
            () => setState(() => _allByIngredient = true),
          );
        }
      }
      manual();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: AppSearchField(
            fieldKey: const ValueKey('catalog-name-input'),
            controller: _query,
            hint: 'Название или вещество',
            onChanged: _search,
            onScan: _scan,
          ),
        ),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: ListView.builder(
              key: const ValueKey('catalog-list'),
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
              itemCount: rows.length,
              itemBuilder: (context, index) => rows[index](),
            ),
          ),
        ),
      ],
    );
  }
}
