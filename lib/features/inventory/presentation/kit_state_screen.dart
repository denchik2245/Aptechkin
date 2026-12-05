import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/empty_state_card.dart';
import 'package:aptechka/core/ui/nav_bars.dart';
import 'package:aptechka/core/ui/status_banner.dart';
import 'package:aptechka/core/widgets/async_value_view.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:aptechka/features/inventory/domain/kit_search.dart';
import 'package:aptechka/features/inventory/domain/kit_state.dart';
import 'package:aptechka/features/inventory/presentation/inventory_sheets.dart';
import 'package:aptechka/features/inventory/presentation/widgets/category_row.dart';
import 'package:aptechka/features/inventory/presentation/widgets/package_card.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/shell/presentation/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Shell of both screens: «nav bar / title», content, tab bar on «Аптечка».
class _KitStateScaffold extends ConsumerWidget {
  const _KitStateScaffold({required this.title, required this.builder});
  final String title;
  final Widget Function(BuildContext context, AppState state) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: context.palette.background,
    extendBody: true,
    bottomNavigationBar: const AppNavigationBar(selectedIndex: 0),
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          TitleNavBar(title: title),
          Expanded(
            child: AsyncValueView(
              value: ref.watch(appControllerProvider),
              data: (state) => Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSpacing.maxContentWidth,
                  ),
                  child: builder(context, state),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

const _listPadding = EdgeInsets.fromLTRB(16, 8, 16, 132);

/// «Что есть от…» (1677:24971): categories by the «Для чего» marks in three
/// groups — «Требуют внимания», «Есть», «Нет в «Доме»».
class KitStateScreen extends StatelessWidget {
  const KitStateScreen({required this.kitId, super.key});
  final String kitId;

  @override
  Widget build(BuildContext context) => _KitStateScaffold(
    title: 'Что есть от…',
    builder: (context, state) {
      final palette = context.palette;
      final kit = state.pharmacies.where((item) => item.id == kitId);
      if (kit.isEmpty) return const _Missing('Аптечка не найдена');
      final groups = kitCategories(
        state,
        kitId,
        DateTime.now(),
        warningDays: state.settings.expiryWarningDays,
        lowStockThreshold: state.settings.lowStockThreshold,
      );
      void open(KitCategoryState row) =>
          context.push(AppRoutes.kitStateCategory(kitId, row.category.name));
      Widget title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: AppTypography.bodyMedium.copyWith(
              color: palette.textSecondary,
            ),
          ),
        ),
      );
      List<Widget> cards(String text, List<KitCategoryState> rows) => [
        const SizedBox(height: 24),
        title(text),
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          CategoryRow(row: row, onTap: () => open(row)),
        ],
      ];
      return ListView(
        padding: _listPadding,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Аптечка «${kit.first.name}»',
              style: AppTypography.h2.copyWith(color: palette.textPrimary),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'По вашим отметкам «Для чего», срокам и остатку',
            style: AppTypography.bodySmall.copyWith(
              color: palette.textSecondary,
            ),
          ),
          if (groups.attention.isNotEmpty)
            ...cards('Требуют внимания', groups.attention),
          if (groups.present.isNotEmpty) ...cards('Есть', groups.present),
          if (groups.missing.isNotEmpty) ...[
            const SizedBox(height: 24),
            title('Нет ${kitLocativeLower(kit.first.name)}'),
            CategoryRowGroup(
              children: [
                for (final row in groups.missing)
                  CategoryRow(row: row, onTap: () => open(row)),
              ],
            ),
          ],
          const SizedBox(height: 24),
          Text(
            'Это ориентир, а не рекомендация к покупке — состав аптечки '
            'лучше обсудить с врачом.',
            style: AppTypography.bodySmall.copyWith(
              color: palette.textSecondary,
            ),
          ),
        ],
      );
    },
  );
}

/// «Что есть от… / Категория» (863:12343, 1677:25938, 1677:25711,
/// 1677:25822) and «Пустая категория» (863:12448).
class KitCategoryScreen extends ConsumerWidget {
  const KitCategoryScreen({
    required this.kitId,
    required this.category,
    super.key,
  });
  final String kitId;
  final String category;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    await ref.read(appControllerProvider.notifier).selectPharmacy(kitId);
    if (context.mounted) await context.push(AppRoutes.scanner);
  }

  /// «Убрать Отофизин»: the package leaves the kit, the toast can undo it.
  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    AppState state,
    Medicine package,
  ) async {
    final controller = ref.read(appControllerProvider.notifier);
    final snapshot = await controller.removePackage(package.id);
    if (!context.mounted) return;
    showAppToast(
      context,
      '${readableDrugName(package.name)} убран из аптечки',
      actionLabel: 'Отменить',
      onAction: () => controller.restoreSnapshot(snapshot),
    );
  }

  /// «Перенести в «Дом»»: the usual «Перенести» sheet with this kit chosen.
  Future<void> _bring(
    BuildContext context,
    WidgetRef ref,
    AppState state,
    Medicine package,
  ) async {
    final target = await showMoveSheet(
      context,
      state: state,
      package: package,
      toKitId: kitId,
    );
    if (target == null) return;
    await ref
        .read(appControllerProvider.notifier)
        .movePackage(package.id, kitId: target.kitId, place: target.place);
    if (!context.mounted || target.kitId == package.pharmacyId) return;
    showAppToast(
      context,
      '${readableDrugName(package.name)} перенесён в '
      '«${state.kitById(target.kitId)?.name ?? ''}»',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parsed = KitCategory.parse(category);
    return _KitStateScaffold(
      title: parsed?.label ?? 'Категория',
      builder: (context, state) {
        if (parsed == null ||
            !state.pharmacies.any((item) => item.id == kitId)) {
          return const _Missing('Категория не найдена');
        }
        final now = DateTime.now();
        final warningDays = state.settings.expiryWarningDays;
        final row = kitCategory(
          state,
          kitId,
          parsed,
          now,
          warningDays: warningDays,
          lowStockThreshold: state.settings.lowStockThreshold,
        );
        if (row.isEmpty) {
          return SingleChildScrollView(
            padding: _listPadding.copyWith(top: 8 + 115 + 66),
            child: Center(
              child: EmptyStateCard(
                image: 'assets/illustrations/onboarding/empty-medicines.webp',
                imageZoom: 1.1146,
                title: parsed.emptyTitle,
                text: parsed.emptyText,
                buttonLabel: 'Добавить лекарство',
                onPressed: () => _add(context, ref),
              ),
            ),
          );
        }
        final banner = categoryBanner(state, kitId, row, now);
        final kitNames = {for (final kit in state.pharmacies) kit.id: kit.name};
        final kit = state.kitById(kitId);
        Widget card(Medicine package, {bool withKit = false}) => PackageCard(
          package: package,
          now: now,
          warningDays: warningDays,
          place: withKit
              ? [
                  ?kitNames[package.pharmacyId],
                  if (package.location.trim().isNotEmpty)
                    package.location.trim(),
                ].join(' · ')
              : null,
          onTap: () => context.push(AppRoutes.medicine(package.id)),
        );
        // The main action follows the situation (1677:25711, 1677:25822).
        final problem = row.problem;
        final Widget? main =
            row.tone == CategoryTone.fail &&
                problem != null &&
                kit?.canEdit == true
            ? AppButton(
                label: 'Убрать ${readableDrugName(problem.name)}',
                onPressed: () => _remove(context, ref, state, problem),
              )
            : row.tone == CategoryTone.none &&
                  row.elsewhere.isNotEmpty &&
                  kit?.canEdit == true
            ? AppButton(
                label: 'Перенести в «${kit!.name}»',
                onPressed: () =>
                    _bring(context, ref, state, row.elsewhere.first),
              )
            : null;
        return ListView(
          padding: _listPadding,
          children: [
            if (banner != null) ...[
              StatusBanner(
                tone: switch (banner.tone) {
                  CategoryBannerTone.warning => StatusBannerTone.warning,
                  CategoryBannerTone.fail => StatusBannerTone.fail,
                  CategoryBannerTone.info => StatusBannerTone.info,
                },
                title: banner.title,
                text: banner.text,
              ),
              const SizedBox(height: 8),
            ],
            for (final package in row.here) ...[
              card(package),
              const SizedBox(height: 8),
            ],
            for (final package in row.elsewhere) ...[
              card(package, withKit: true),
              const SizedBox(height: 8),
            ],
            if (main != null) ...[main, const SizedBox(height: 8)],
            if (kit?.canEdit == true)
              AppButton.secondary(
                label: 'Добавить лекарство',
                onPressed: () => _add(context, ref),
              ),
          ],
        );
      },
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      text,
      style: AppTypography.bodyMedium.copyWith(
        color: context.palette.textSecondary,
      ),
    ),
  );
}
