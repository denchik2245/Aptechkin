import 'package:aptechka/core/ui/app_toast.dart';

import 'dart:async';

import 'package:aptechka/app/app.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/data/drug_catalog_service.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_group.dart';
import 'package:aptechka/features/inventory/presentation/drug_name_field.dart';
import 'package:aptechka/features/inventory/presentation/widgets/catalog_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package_form_helpers.dart';

import '../../support/demo_state.dart';

const _entries = [
  DrugCatalogEntry(
    id: 'a',
    gtin: '04603988017259',
    name: 'Лоперамид',
    activeIngredient: 'Лоперамид',
    form: 'Капсулы',
    dosage: '2 мг',
    unit: 'капсул',
    manufacturer: 'АО Обновление',
    packageDescription: '2 x УПАКОВКА ЯЧЕЙКОВАЯ КОНТУРНАЯ по 10 шт',
    registrationId: 'ЛП-005975',
    registrationStatus: 'Действующий',
  ),
  DrugCatalogEntry(
    id: 'b',
    gtin: '04603988017242',
    name: 'Лоперамид',
    activeIngredient: 'Лоперамид',
    form: 'Капсулы',
    dosage: '2 мг',
    unit: 'капсул',
    manufacturer: 'АО Обновление',
    packageDescription: '2 x УПАКОВКА ЯЧЕЙКОВАЯ КОНТУРНАЯ по 10 шт',
    registrationId: 'ЛП-005975',
    registrationStatus: 'Действующий',
  ),
  DrugCatalogEntry(
    id: 'c',
    gtin: '04605949000195',
    name: 'Лоперамид',
    activeIngredient: 'Лоперамид',
    form: 'Таблетки',
    dosage: '2 мг',
    unit: 'таблеток',
    manufacturer: 'ЗАО Биоком',
    packageDescription: 'УПАКОВКА ЯЧЕЙКОВАЯ КОНТУРНАЯ по 10 шт',
    registrationId: 'ЛС-001166',
    registrationStatus: 'Недействующий',
  ),
];

class _Catalog implements DrugCatalogService {
  _Catalog({this.resolver});
  final Future<DrugCatalogEntry?> Function(String)? resolver;
  @override
  String get sourceLabel => 'Тестовый справочник';
  @override
  Future<List<DrugCatalogEntry>> listAll() async => _entries;
  @override
  Future<DrugCatalogEntry?> findByGtin(String gtin) async {
    if (resolver != null) return resolver!(gtin);
    for (final entry in _entries) {
      if (entry.gtin == gtin) return entry;
    }
    return null;
  }

  @override
  Future<List<DrugCatalogEntry>> search(String query, {int limit = 6}) async =>
      _entries.take(limit).toList();
}

void main() {
  // Saving shows «… добавлен в «Дом» · Ещё одно» (894:18224).
  tearDown(hideAppToast);
  final group = DrugCatalogGroup(key: 'лоперамид', entries: _entries);

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    DrugCatalogService? catalog,
    String path = '/medicine/variants?name=лоперамид',
    DrugCatalogGroup? initialGroup,
  }) async {
    SharedPreferences.setMockInitialValues(demoPreferences());
    final container = ProviderContainer(
      overrides: [
        drugCatalogServiceProvider.overrideWithValue(catalog ?? _Catalog()),
      ],
    );
    addTearDown(container.dispose);
    await container.read(appControllerProvider.future);
    // The phone's large text (iOS «Размер текста»).
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.binding.setSurfaceSize(const Size(320, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    appRouter.go('/inventory');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AptechkaApp(),
      ),
    );
    await tester.pumpAndSettle();
    appRouter.push(path, extra: initialGroup ?? group);
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> reveal(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    final form = PackageFormDriver(tester);
    await form.expiryLater();
    await form.save();
  }

  Future<void> next(WidgetTester tester) async {
    final button = find.byKey(const ValueKey('variants-next'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('several alike packages open the form at once', (tester) async {
    // Capsules 2 мг, 2 × 10: the same form, dose and size under two GTINs
    // (as ТераФлю 325 мг) — no «осталось выбрать упаковку» without choices.
    await mount(
      tester,
      initialGroup: DrugCatalogGroup(
        key: 'лоперамид',
        entries: _entries.take(2).toList(),
      ),
    );
    expect(find.text('Новая упаковка'), findsOneWidget);
    expect(find.byKey(const ValueKey('variants-next')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('steps: form chips with counts, one dose and size skipped', (
    tester,
  ) async {
    await mount(tester);
    // One dose for all packages: it goes into the title (1833:26928).
    expect(find.text('Лоперамид, 2 мг'), findsOneWidget);
    expect(find.text('Форма'), findsOneWidget);
    expect(find.text('Дозировка'), findsNothing);
    expect(
      find.byKey(const ValueKey('variant-filter-Капсулы')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('variant-filter-Таблетки')),
      findsOneWidget,
    );
    expect(find.textContaining('GTIN'), findsNothing);
    expect(find.textContaining('ЛП-'), findsNothing);
    final button = tester.widget<AppButton>(
      find.byKey(const ValueKey('variants-next')),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'group selection fills full package quantity without inventing record identity',
    (tester) async {
      final container = await mount(tester);
      await tester.tap(find.byKey(const ValueKey('variant-filter-Капсулы')));
      await tester.pumpAndSettle();
      await next(tester);
      await save(tester);
      final added = container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .last;
      expect(added.gtin, isNull);
      expect(added.catalogEntryId, isNull);
      expect(added.manufacturer, 'АО Обновление');
      expect(added.packageDescription, _entries.first.packageDescription);
      expect(added.registrationId, 'ЛП-005975');
      expect(added.quantity, 20);
      expect(added.expiryDate, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a code unknown to the catalog reaches the saved package', (
    tester,
  ) async {
    // «Нет в справочнике» → «Найти по названию» (890:15546).
    const code = '04699999999990';
    final container = await mount(
      tester,
      path: '/medicine/variants?name=лоперамид&code=$code',
    );
    await tester.tap(find.byKey(const ValueKey('variant-filter-Капсулы')));
    await tester.pumpAndSettle();
    await next(tester);
    await save(tester);
    final added = container
        .read(appControllerProvider)
        .requireValue
        .medicines
        .last;
    expect(added.name, 'Лоперамид');
    expect(added.gtin, code);
  });

  testWidgets(
    'group selection restores from URL without choosing the first GTIN',
    (tester) async {
      final container = await mount(tester);
      appRouter.pop();
      await tester.pumpAndSettle();
      appRouter.push('/medicine/new?candidates=04603988017259,04603988017242');
      await tester.pumpAndSettle();
      await save(tester);
      final added = container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .last;
      expect(added.name, 'Лоперамид');
      expect(added.catalogEntryId, isNull);
      expect(added.gtin, isNull);
      expect(added.quantity, 20);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'scanner result assigns exact identity and GTIN, including a grouped member',
    (tester) async {
      final container = await mount(tester);
      appRouter.pop();
      await tester.pumpAndSettle();
      appRouter.push('/medicine/new?scanned=04603988017242');
      await tester.pumpAndSettle();
      await save(tester);
      final added = container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .last;
      expect(added.catalogEntryId, 'b');
      expect(added.gtin, '04603988017242');
      expect(added.quantity, 20);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'late scan lookup cannot replace manual name or scanned identity',
    (tester) async {
      final response = Completer<DrugCatalogEntry?>();
      await mount(tester, catalog: _Catalog(resolver: (_) => response.future));
      appRouter.pop();
      await tester.pumpAndSettle();
      appRouter.push('/medicine/new?scanned=04603988017242');
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const ValueKey('drug-name-input')));
      await tester.enterText(
        find.byKey(const ValueKey('drug-name-input')),
        'Другой',
      );
      response.complete(_entries[1]);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('drug-name-input')),
            )
            .controller!
            .text,
        'Другой',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('manual escape retains only the name', (tester) async {
    await mount(tester);
    final manual = find.text('Нет в справочнике? Заполнить вручную');
    await reveal(tester, manual);
    await tester.tap(manual);
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const ValueKey('drug-name-input')));
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('drug-name-input')))
          .controller!
          .text,
      'Лоперамид',
    );
    await reveal(tester, find.byKey(const ValueKey('drug-dosage-input')));
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('drug-dosage-input')),
          )
          .controller!
          .text,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  for (final edited in [false, true]) {
    testWidgets(
      'inline selection updates automatic quantity and preserves manual input: $edited',
      (tester) async {
        final container = await mount(tester);
        appRouter.pop();
        await tester.pumpAndSettle();
        appRouter.push('/medicine/new', extra: _entries.first);
        await tester.pumpAndSettle();
        final form = PackageFormDriver(tester);
        await form.expectShown(find.text('Целая упаковка — 20 капсул'));
        if (edited) {
          await form.tap(find.text('Уже начата'));
          expect(await form.quantity(), '20 капсул');
          await form.minus(13);
        }
        await form.tap(find.byType(CatalogItemCard));
        await form.enter('drug-name-input', 'Лоперами');
        final choice = find
            .descendant(
              of: find.byType(DrugNameField),
              matching: find.byType(CatalogListItem),
            )
            .last;
        await form.tap(choice);
        if (edited) {
          expect(await form.quantity(), '7 таблеток');
        } else {
          await form.expectShown(find.text('Целая упаковка — 10 таблеток'));
        }
        await save(tester);
        final added = container
            .read(appControllerProvider)
            .requireValue
            .medicines
            .last;
        expect(added.quantity, edited ? 7 : 10);
        expect(added.unit, 'таблеток');
        expect(added.catalogEntryId, 'c');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'late catalog load keeps quantity explicitly edited before it resolves',
    (tester) async {
      final response = Completer<DrugCatalogEntry?>();
      final container = await mount(
        tester,
        catalog: _Catalog(resolver: (_) => response.future),
      );
      appRouter.pop();
      await tester.pumpAndSettle();
      appRouter.push('/medicine/new?scanned=04603988017242');
      await tester.pumpAndSettle();
      final form = PackageFormDriver(tester);
      await form.plus();
      await form.minus();
      response.complete(_entries[1]);
      await tester.pumpAndSettle();
      expect(await form.quantity(), '1 капсула');
      await save(tester);
      expect(
        container
            .read(appControllerProvider)
            .requireValue
            .medicines
            .last
            .quantity,
        1,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unknown package count and mismatched units are not filled from dosage or volume',
    (tester) async {
      await mount(tester);
      appRouter.pop();
      await tester.pumpAndSettle();
      for (final entry in [
        const DrugCatalogEntry(
          id: 'unknown',
          name: 'Препарат',
          activeIngredient: '',
          form: 'Таблетки',
          dosage: '500 мг',
          unit: 'таблеток',
          packageDescription: 'ФЛАКОН по 10.000 мл',
        ),
        const DrugCatalogEntry(
          id: 'unit',
          name: 'Препарат',
          activeIngredient: '',
          form: 'Капсулы',
          dosage: '2 мг',
          unit: 'мл',
          packageDescription: '2 x УПАКОВКА ЯЧЕЙКОВАЯ КОНТУРНАЯ по 10 шт',
        ),
      ]) {
        appRouter.push('/medicine/new', extra: entry);
        await tester.pumpAndSettle();
        expect(await PackageFormDriver(tester).quantity(), startsWith('1 '));
        appRouter.pop();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('editing the name clears automatic package count', (
    tester,
  ) async {
    await mount(tester);
    appRouter.pop();
    await tester.pumpAndSettle();
    appRouter.push('/medicine/new', extra: _entries.first);
    await tester.pumpAndSettle();
    final form = PackageFormDriver(tester);
    await form.expectShown(find.text('Целая упаковка — 20 капсул'));
    await form.tap(find.byType(CatalogItemCard));
    await form.enter('drug-name-input', 'Другой препарат');
    // An own medicine: the amount is unknown (890:16557).
    expect(await form.quantity(), 'Не указано');
    expect(tester.takeException(), isNull);
  });
}
