import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_chip.dart';
import 'package:aptechka/core/ui/nav_bars.dart';
import 'package:aptechka/features/inventory/data/drug_catalog_service.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_group.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_search.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_variant.dart';
import 'package:aptechka/features/inventory/domain/kit_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Figma «Поиск / Варианты препарата» (893:17423, 1833:26928): «Форма» →
/// «Дозировка» → «Сколько … в упаковке» chips and «Дальше». A step with one
/// option is skipped; from «Уже есть в аптечках» the form and dose come
/// preselected with «Выбрали как у вас в «Доме» — можно изменить».
class DrugCatalogVariantsScreen extends ConsumerStatefulWidget {
  const DrugCatalogVariantsScreen({
    required this.groupKey,
    this.initialGroup,
    this.initialForm,
    this.initialDose,
    this.fromKit,
    this.boundCode,
    super.key,
  });
  final String groupKey;
  final DrugCatalogGroup? initialGroup;
  final String? initialForm;
  final String? initialDose;

  /// Name of the kit the preselection came from.
  final String? fromKit;

  /// A scanned code unknown to the catalog, passed on to the form.
  final String? boundCode;

  @override
  ConsumerState<DrugCatalogVariantsScreen> createState() =>
      _DrugCatalogVariantsScreenState();
}

class _DrugCatalogVariantsScreenState
    extends ConsumerState<DrugCatalogVariantsScreen> {
  DrugCatalogGroup? _group;
  List<DrugCatalogVariant> _variants = const [];
  late String? _form = widget.initialForm;
  late String? _dose = widget.initialDose;
  String? _size;
  bool _loading = false;
  bool _failed = false;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialGroup;
    if (initial != null) {
      _setGroup(initial);
    } else {
      _load();
    }
  }

  void _setGroup(DrugCatalogGroup group) {
    _group = group;
    _variants = group.variants;
    // Nothing to choose (one package, or several alike): straight to the
    // form. Before, «осталось выбрать упаковку» showed no choices at all.
    final steps = _steps;
    final result = steps.result;
    if (!steps.hasChoice && result != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _choose(result, replace: true);
      });
    }
  }

  DrugVariantSteps get _steps =>
      DrugVariantSteps(_variants, form: _form, dose: _dose, size: _size);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final entries = await ref.read(drugCatalogServiceProvider).listAll();
      if (!mounted) return;
      final matches = entries
          .where((entry) => drugCatalogNameKey(entry.name) == widget.groupKey)
          .toList(growable: false);
      setState(() {
        if (matches.isNotEmpty) {
          _setGroup(DrugCatalogGroup(key: widget.groupKey, entries: matches));
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _choose(
    DrugCatalogVariant variant, {
    bool replace = false,
  }) async {
    final entry = variant.entry;
    await _openForm(
      replace: replace,
      extra: variant.isAmbiguous ? variant : entry,
      parameters: variant.isAmbiguous
          ? {
              'candidates': variant.entries
                  .map((e) => e.gtin)
                  .whereType<String>()
                  .join(','),
            }
          : entry.gtin == null
          ? null
          : {'catalog': entry.gtin!},
    );
  }

  Future<void> _openForm({
    Object? extra,
    Map<String, String>? parameters,
    bool replace = false,
  }) async {
    if (_opening) return;
    final query = {...?parameters, 'code': ?widget.boundCode};
    if (replace) {
      context.pushReplacement(
        Uri(
          path: AppRoutes.medicineNew,
          queryParameters: query.isEmpty ? null : query,
        ).toString(),
        extra: extra,
      );
      return;
    }
    setState(() => _opening = true);
    try {
      final saved = await context.push<bool>(
        Uri(
          path: AppRoutes.medicineNew,
          queryParameters: query.isEmpty ? null : query,
        ).toString(),
        extra: extra,
      );
      if (!mounted || saved != true) return;
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go(AppRoutes.inventory);
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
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
            TitleNavBar.modal(title: _title),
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

  Widget _manualLink(String name) => Align(
    alignment: Alignment.centerLeft,
    child: AppLinkButton(
      label: 'Нет в справочнике? Заполнить вручную',
      onPressed: _opening ? null : () => _openForm(parameters: {'name': name}),
    ),
  );

  Widget _body(BuildContext context) {
    final palette = context.palette;
    final bottom = 24 + MediaQuery.viewPaddingOf(context).bottom;
    final group = _group;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_failed || group == null) {
      return ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, bottom),
        children: [
          Text(
            _failed
                ? 'Не удалось загрузить варианты препарата'
                : 'Препарат не найден в справочнике',
            style: AppTypography.bodyMedium.copyWith(
              color: palette.textPrimary,
            ),
          ),
          if (_failed) ...[
            const SizedBox(height: 12),
            AppButton.secondary(label: 'Повторить загрузку', onPressed: _load),
          ],
          const SizedBox(height: 12),
          _manualLink(widget.groupKey),
        ],
      );
    }
    final steps = _steps;
    final result = steps.result;
    final unit = steps.sizes.any((size) => size.endsWith('шт.'))
        ? _piecesWord(steps.chosenForm)
        : null;
    Widget step(String title, List<Widget> chips) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: AppTypography.bodyMedium.copyWith(
                color: palette.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: chips),
        ],
      ),
    );
    final note = _note(steps, group);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    note,
                    style: AppTypography.bodySmall.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              if (steps.showForm)
                step('Форма', [
                  for (final (form, count) in steps.forms)
                    AppChip(
                      key: ValueKey('variant-filter-$form'),
                      label: form,
                      count: '$count',
                      selected: _form == form,
                      onTap: () => setState(() {
                        _form = form;
                        _dose = null;
                        _size = null;
                      }),
                    ),
                ]),
              if (steps.showDose)
                step('Дозировка', [
                  for (final dose in steps.doses)
                    AppChip(
                      label: dose,
                      selected: _dose == dose,
                      onTap: () => setState(() {
                        _dose = dose;
                        _size = null;
                      }),
                    ),
                ]),
              if (steps.showSize)
                step(
                  unit == null
                      ? 'Сколько в упаковке'
                      : 'Сколько $unit в упаковке',
                  [
                    for (final size in [
                      ...steps.sizes,
                      DrugVariantSteps.otherSize,
                    ])
                      AppChip(
                        label: size,
                        selected: _size == size,
                        onTap: () => setState(() => _size = size),
                      ),
                  ],
                ),
              const SizedBox(height: 11),
              _manualLink(group.name),
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: palette.background,
            border: Border(top: BorderSide(color: palette.divider, width: 0.5)),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottom),
            child: SizedBox(
              width: double.infinity,
              child: AppButton(
                key: const ValueKey('variants-next'),
                label: 'Дальше',
                onPressed: result == null || _opening
                    ? null
                    : () => _choose(result),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// «Ибупрофен», or «Нурофен, 200 мг» when the dose is the only one.
  String get _title {
    final group = _group;
    if (group == null) return 'Варианты';
    final steps = _steps;
    return !steps.showDose && steps.chosenDose != null
        ? '${group.name}, ${steps.chosenDose}'
        : group.name;
  }

  String? _note(DrugVariantSteps steps, DrugCatalogGroup group) {
    if (widget.fromKit case final kit?
        when _form == widget.initialForm && _dose == widget.initialDose) {
      return 'Выбрали как у вас ${kitLocativeLower(kit)} — можно поменять';
    }
    if (!steps.showForm && !steps.showDose && steps.chosenForm != null) {
      final form = formPrepositional(steps.chosenForm!);
      final dose = steps.chosenDose;
      return '${group.name} бывает только в $form'
          '${dose == null ? '' : ' по $dose'} — осталось выбрать упаковку.';
    }
    return null;
  }

  static String? _piecesWord(String? form) {
    final lower = form?.toLowerCase() ?? '';
    if (lower.startsWith('таблет')) return 'таблеток';
    if (lower.startsWith('капсул')) return 'капсул';
    if (lower.startsWith('свеч')) return 'свечей';
    return null;
  }
}
