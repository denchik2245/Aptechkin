import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/data/drug_catalog_service.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/bound_code.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/settings/domain/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package_form_helpers.dart';

import '../../support/demo_state.dart';

/// A code the catalog does not know stays on the package («Нет в
/// справочнике», 890:15546), and the next scan finds the drug by it.
void main() {
  const code = '04699999999990';

  Medicine package(
    String id, {
    String kit = 'home',
    DateTime? added,
    String? entryId,
  }) => Medicine(
    id: id,
    pharmacyId: kit,
    name: 'Магний B6',
    form: 'Таблетки',
    dosage: '',
    quantity: 30,
    unit: 'таблеток',
    location: '',
    gtin: code,
    catalogEntryId: entryId,
    addedAt: added,
  );

  group('domain', () {
    test('packageWithCode prefers the kit, then the newest', () {
      final state = AppState(
        pharmacies: const [],
        medicines: [
          package('old', added: DateTime(2026)),
          package('new', added: DateTime(2026, 5)),
          package('dacha', kit: 'dacha', added: DateTime(2026, 9)),
        ],
        selectedPharmacyId: 'home',
        reminders: const [],
        intakeRecords: const [],
      );
      expect(packageWithCode(state, code)?.id, 'dacha');
      expect(packageWithCode(state, code, kitId: 'home')?.id, 'new');
      expect(packageWithCode(state, '04600000000000'), isNull);
    });

    test('a package without a catalog entry saves no catalogEntryId', () {
      final own = packageAsCatalogEntry(package('own'));
      expect(own.name, 'Магний B6');
      expect(own.gtin, code);
      expect(savedCatalogEntryId(own), isNull);

      final catalog = packageAsCatalogEntry(
        package('mdlp', entryId: 'mdlp:04600000000009'),
      );
      expect(catalog.gtin, '04600000000009');
      expect(savedCatalogEntryId(catalog), 'mdlp:04600000000009');
    });
  });

  group('form', () {
    tearDown(hideAppToast);

    Future<ProviderContainer> mount(WidgetTester tester, String path) async {
      SharedPreferences.setMockInitialValues(demoPreferences());
      final container = ProviderContainer(
        overrides: [
          drugCatalogServiceProvider.overrideWithValue(
            const DemoDrugCatalogService(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);
      await container
          .read(appControllerProvider.notifier)
          .updateSettings(const AppSettings(appearance: AppAppearance.light));
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      appRouter.go('/inventory');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AptechkaApp(),
        ),
      );
      await tester.pumpAndSettle();
      appRouter.push(path);
      await tester.pumpAndSettle();
      return container;
    }

    Medicine lastSaved(ProviderContainer container) =>
        container.read(appControllerProvider).requireValue.medicines.last;

    testWidgets('«Заполнить вручную»: typing the name keeps the code', (
      tester,
    ) async {
      final container = await mount(tester, '/medicine/new?scanned=$code');
      final form = PackageFormDriver(tester);
      await form.enter('drug-name-input', 'Магний B6');
      await form.chooseForm('Таблетки, капсулы');
      await form.expiryLater();
      await form.save();
      expect(lastSaved(container).name, 'Магний B6');
      expect(lastSaved(container).gtin, code);
      expect(lastSaved(container).catalogEntryId, isNull);
    });

    testWidgets('«Найти по названию» passes the code to the form', (
      tester,
    ) async {
      final container = await mount(tester, '/medicine/new?code=$code');
      final form = PackageFormDriver(tester);
      await form.enter('drug-name-input', 'Магний B6');
      await form.chooseForm('Таблетки, капсулы');
      await form.expiryLater();
      await form.save();
      expect(lastSaved(container).gtin, code);
    });

    testWidgets('the next scan of the code finds the saved drug', (
      tester,
    ) async {
      final container = await mount(tester, '/medicine/new?scanned=$code');
      final form = PackageFormDriver(tester);
      await form.enter('drug-name-input', 'Магний B6');
      await form.chooseForm('Таблетки, капсулы');
      await form.expiryLater();
      await form.save();
      final count = container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .length;

      appRouter.push('/medicine/new?scanned=$code');
      await tester.pumpAndSettle();
      expect(find.textContaining('Магний B6'), findsWidgets);
      await form.expiryLater();
      await form.save();
      final medicines = container
          .read(appControllerProvider)
          .requireValue
          .medicines;
      expect(medicines.length, count + 1);
      expect(medicines.last.name, 'Магний B6');
      expect(medicines.last.gtin, code);
      expect(medicines.last.catalogEntryId, isNull);
    });
  });
}
