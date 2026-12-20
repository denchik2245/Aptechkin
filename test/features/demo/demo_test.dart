import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/demo/demo_mode.dart';
import 'package:aptechka/features/demo/demo_state.dart';
import 'package:aptechka/features/inventory/data/medicine_repository.dart';
import 'package:aptechka/features/inventory/domain/kit_search.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('demo suggests medicine names only for unmatched text', () {
    final now = DateTime(2026, 12, 17);
    final state = demoState(now);
    KitSearchResult search(String text) => searchKits(state, text, now);
    final result = search('Парацитамол') as KitSearchByName;
    expect(result.similar, isTrue);
    expect(result.groups.single.hits.single.package.name, 'Парацетамол');
    expect((search('Ибупрофен') as KitSearchByName).similar, isFalse);
    expect(search('Живот'), isA<KitSearchBySymptom>());
    expect(search('Парацетамол 999'), isA<KitSearchNothing>());
  });

  test(
    'a fresh demo has relative dates, linked history and no cloud kits',
    () async {
      for (final now in [DateTime(2026, 12, 31, 23), DateTime(2028, 2, 29)]) {
        SharedPreferences.setMockInitialValues({});
        final store = LocalMedicineRepository(
          await SharedPreferences.getInstance(),
        );
        await store.save(demoState(now));
        final app = await store.load();
        expect(app.pharmacies, hasLength(3));
        expect(app.pharmacies.any((kit) => kit.inSharedCloud), isFalse);
        expect(app.medicines.map((m) => m.id).toSet(), hasLength(22));
        final photos = app.medicines.map((m) => m.photoId).whereType<String>();
        expect(photos, unorderedEquals(demoPhotos.keys));
        expect(app.medicines.any((m) => m.photoId == null), isTrue);
        expect(app.courses, hasLength(3));
        expect(
          app.reminders.where((r) {
            final course = app.courses.singleWhere((c) => c.id == r.courseId);
            return course.includes(now) && r.occursOn(now, course.startsAt);
          }),
          hasLength(2),
        );
        expect(
          app.medicines.map((m) => m.statusAt(now)).toSet(),
          MedicineStatus.values.toSet(),
        );
        expect(
          app.medicines
              .singleWhere((m) => m.id == 'saline')
              .daysUntilExpiry(now),
          3,
        );
        expect(
          app.medicines.singleWhere((m) => m.id == 'syrup').statusAt(now),
          MedicineStatus.expired,
        );
        expect(app.courses.where((c) => c.isCompletedAt(now)), hasLength(1));
        for (final r in app.reminders) {
          expect(app.medicines.map((m) => m.id), contains(r.medicineId));
          expect(app.courses.map((c) => c.id), contains(r.courseId));
        }
        expect(
          app.intakeRecords.map((record) => record.status),
          containsAll([IntakeStatus.skipped, IntakeStatus.taken]),
        );
        expect(
          app.intakeRecords.every(
            (record) => app.reminders.any((r) => r.id == record.reminderId),
          ),
          isTrue,
        );
      }
    },
  );

  testWidgets('demo skips sign-in, confirms reset and hides backup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = LocalMedicineRepository(
      await SharedPreferences.getInstance(),
    );
    await store.save(demoState(DateTime.now()));
    var resets = 0;
    DemoMode.current = DemoMode(restart: () => resets++, openApp: () {});
    addTearDown(() => DemoMode.current = null);
    appRouter.go(AppRoutes.settingsSignIn);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [accountApiProvider.overrideWithValue(null)],
        child: const AptechkaApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Начать заново'), findsNothing);
    expect(find.textContaining('Тестовый профиль'), findsOneWidget);
    expect(find.text('Мои аптечки'), findsOneWidget);
    appRouter.go(AppRoutes.settings);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать заново'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(resets, 0);
    await tester.tap(find.text('Начать заново'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сбросить'));
    await tester.pumpAndSettle();
    expect(resets, 1);
    expect(find.text('Начать пользоваться'), findsOneWidget);
    expect(find.text('Резервная копия'), findsNothing);
    expect(find.text('Войти в аккаунт'), findsNothing);
  });
}
