import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_chip.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/chevron_arrow.dart';
import 'package:aptechka/core/ui/empty_state_card.dart';
import 'package:aptechka/core/ui/search_field.dart';
import 'package:aptechka/core/ui/status_banner.dart';
import 'package:aptechka/core/widgets/async_value_view.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/data/drug_catalog_service.dart';
import 'package:aptechka/features/inventory/data/recent_searches.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/kit_search.dart';
import 'package:aptechka/features/inventory/presentation/widgets/package_card.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/medicines/domain/medicine_purpose.dart';
import 'package:aptechka/features/shell/presentation/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// «Аптечка · 4 · Поиск по всем аптечкам» (825:4881): start with «Недавние»
/// and «Что есть от…», results by kit, «В «Доме» нет», «Ничего не
/// найдено» and the search by symptom.
class KitSearchScreen extends ConsumerStatefulWidget {
  const KitSearchScreen({super.key});

  @override
  ConsumerState<KitSearchScreen> createState() => _KitSearchScreenState();
}

class _KitSearchScreenState extends ConsumerState<KitSearchScreen> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  List<String> _recent = const [];

  /// The package read by «Есть ли дома?» (1531:24180): its readable name
  /// and active ingredient. Cleared as soon as the query is edited.
  ({String name, String ingredient})? _scanned;
  bool _allSymptoms = false;

  @override
  void initState() {
    super.initState();
    RecentSearches.kits.load().then((value) {
      if (mounted) setState(() => _recent = value);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _setQuery(String text) {
    _query.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _scanned = null);
  }

  /// «Поиск / Сканер»: scan a package, look it up in the catalog and show
  /// whether it or one with the same active ingredient is at home.
  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final gtin = await context.push<String>(AppRoutes.scannerFind);
    if (gtin == null || !mounted) return;
    final entry = await ref.read(drugCatalogServiceProvider).findByGtin(gtin);
    if (!mounted) return;
    if (entry == null) {
      showAppToast(context, 'Не нашли препарат по коду');
      return;
    }
    final text = [
      entry.displayName,
      if (entry.dosage.isNotEmpty) entry.dosage,
    ].join(' ');
    _query.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(
      () => _scanned = (
        name: entry.displayName,
        ingredient: entry.activeIngredient,
      ),
    );
  }

  void _open(Medicine package) {
    FocusScope.of(context).unfocus();
    RecentSearches.kits.remember(_query.text).then((value) {
      if (mounted) setState(() => _recent = value);
    });
    context.push(AppRoutes.medicine(package.id));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.background,
      extendBody: true,
      bottomNavigationBar: AppNavigationBar(
        selectedIndex: -1,
        searchSelected: true,
        onSearch: _focus.requestFocus,
      ),
      body: SafeArea(
        bottom: false,
        child: AsyncValueView(
          value: ref.watch(appControllerProvider),
          data: _content,
        ),
      ),
    );
  }

  Widget _content(AppState state) {
    final palette = context.palette;
    final now = DateTime.now();
    final warningDays = state.settings.expiryWarningDays;
    final scanned = _scanned;
    final result = scanned != null
        ? searchKitsForScan(
            state,
            name: scanned.name,
            ingredient: scanned.ingredient,
          )
        : searchKits(state, _query.text, now, warningDays: warningDays);
    final kitNames = {for (final kit in state.pharmacies) kit.id: kit.name};

    List<Widget> cards(List<KitSearchGroup> groups, {bool withKit = false}) => [
      for (final group in groups) ...[
        const SizedBox(height: 20),
        _SectionLabel(group.title),
        for (final hit in group.hits) ...[
          const SizedBox(height: 8),
          PackageCard(
            package: hit.package,
            now: now,
            warningDays: warningDays,
            statusNote: hit.ingredient,
            place: withKit ? _kitPlace(kitNames, hit.package) : null,
            onTap: () => _open(hit.package),
          ),
        ],
      ],
    ];

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 132),
          children: [
            Semantics(
              header: true,
              child: Text(
                'Поиск',
                style: AppTypography.h1.copyWith(color: palette.textHeading),
              ),
            ),
            const SizedBox(height: 20),
            AppSearchField(
              hint: 'Название или вещество',
              controller: _query,
              focusNode: _focus,
              onChanged: (_) => setState(() => _scanned = null),
              onScan: _scan,
            ),
            ...switch (result) {
              KitSearchIdle() => _idle(state),
              KitSearchScanned(:final banner, :final groups) => [
                const SizedBox(height: 20),
                StatusBanner(
                  tone: banner.found
                      ? StatusBannerTone.ok
                      : StatusBannerTone.info,
                  title: banner.title,
                  text: banner.text,
                ),
                ...cards(groups),
              ],
              KitSearchByName(:final groups, :final missing, :final similar) =>
                [
                  if (similar) ...[
                    const SizedBox(height: 20),
                    const _SectionLabel('Похожие результаты'),
                  ],
                  if (missing != null) ...[
                    const SizedBox(height: 20),
                    StatusBanner(
                      tone: StatusBannerTone.info,
                      title: missing.title,
                      text: missing.text,
                    ),
                  ],
                  ...cards(groups),
                ],
              KitSearchBySymptom(groups: final found) => [
                const SizedBox(height: 20),
                _Hint(
                  'По вашим отметкам «Для чего». Это не замена консультации '
                  'врача — перед приёмом проверьте инструкцию.',
                ),
                ...cards(found, withKit: true),
              ],
              // «Ни в одной аптечке нет» (835:9170, 1523:23750, 1532:24783):
              // the card of «Не нашли в справочнике»; nothing to add for a
              // symptom.
              KitSearchNothing() => [
                const SizedBox(height: 20 + 100),
                Center(
                  child: EmptyStateCard(
                    image:
                        'assets/illustrations/onboarding/empty-medicines.webp',
                    imageZoom: 1.1146,
                    title: 'Ни в одной аптечке нет',
                    text: result.text,
                    buttonLabel: result.purpose != null
                        ? null
                        : 'Добавить лекарство',
                    onPressed: () => context.push(
                      AppRoutes.medicineSelectQuery(
                        _scanned?.name ?? _query.text.trim(),
                      ),
                    ),
                  ),
                ),
              ],
            },
          ],
        ),
      ),
    );
  }

  /// «Поиск / Начало» (835:8835): «Недавние» in one scrolling row and the
  /// «Что есть от…» list of marks found in all kits.
  List<Widget> _idle(AppState state) {
    final symptoms = symptomCounts(state);
    final shown = !_allSymptoms && symptoms.length > symptomRowsShown
        ? symptoms.take(symptomRowsShown - 1).toList()
        : symptoms;
    final hidden = symptoms.length - shown.length;
    return [
      if (_recent.isNotEmpty) ...[
        const SizedBox(height: 20),
        const _SectionLabel('Недавние'),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              for (final (i, text) in _recent.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                AppChip(
                  label: text,
                  icon: 'search-16',
                  tintIcon: true,
                  selected: false,
                  onTap: () => _setQuery(text),
                ),
              ],
            ],
          ),
        ),
      ],
      if (symptoms.isNotEmpty) ...[
        const SizedBox(height: 20),
        const _SectionLabel('Что есть от…'),
        const SizedBox(height: 8),
        _SymptomList(
          rows: shown,
          more: hidden,
          onTap: (purpose) => _setQuery(purpose.label),
          onMore: () => setState(() => _allSymptoms = true),
        ),
      ],
    ];
  }
}

/// «list» of «Что есть от…» (1591:25319): a white group of rows with the
/// mark's icon on a plate, its name, the number of packages and «Arrow».
class _SymptomList extends StatelessWidget {
  const _SymptomList({
    required this.rows,
    required this.more,
    required this.onTap,
    required this.onMore,
  });

  final List<SymptomCount> rows;
  final int more;
  final ValueChanged<MedicinePurpose> onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget row({
      required Widget icon,
      required String title,
      String? count,
      required VoidCallback onTap,
      required bool first,
    }) => InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        decoration: first
            ? null
            : BoxDecoration(
                border: Border(
                  top: BorderSide(color: palette.divider, width: 0.5),
                ),
              ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: palette.surfacePlate,
                borderRadius: BorderRadius.circular(10),
              ),
              child: icon,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: AppTypography.bodyMedium.copyWith(
                  color: palette.textPrimary,
                ),
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 12),
              Text(
                count,
                style: AppTypography.paragraph.copyWith(
                  color: palette.textSecondary,
                ),
              ),
            ],
            const SizedBox(width: 12),
            const ChevronArrow(),
          ],
        ),
      ),
    );
    return Material(
      color: palette.surfaceCard,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, item) in rows.indexed)
            row(
              icon: DesignIcon(item.purpose.listIcon, size: 22),
              title: item.purpose.label,
              count: '${item.count}',
              onTap: () => onTap(item.purpose),
              first: i == 0,
            ),
          if (more > 0)
            row(
              icon: const DesignIcon('purpose/other', size: 22),
              title: 'Ещё $more',
              onTap: onMore,
              first: false,
            ),
        ],
      ),
    );
  }
}

/// «Дом · Ящик стола»: in the search by symptom cards of all kits are mixed.
String _kitPlace(Map<String, String> kitNames, Medicine package) {
  final kit = kitNames[package.pharmacyId];
  final place = package.location.trim();
  return [?kit, if (place.isNotEmpty) place].join(' · ');
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: AppTypography.bodyMedium.copyWith(
        color: context.palette.textSecondary,
      ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppTypography.bodySmall.copyWith(
      color: context.palette.textSecondary,
    ),
  );
}
