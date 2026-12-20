import 'package:aptechka/app/app.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/data/account_api.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:aptechka/features/inventory/presentation/widgets/package_hero.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:aptechka/features/inventory/presentation/add_medicine_screen.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/inventory/data/drug_photo_catalog.dart';
import 'package:aptechka/features/medicines/domain/stock_level.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:aptechka/features/reminders/domain/treatment_course.dart';
import 'package:aptechka/features/shell/presentation/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/demo_state.dart';

class _Pilot extends AccountController {
  @override
  Future<AccountState> build() async => const AccountState(
    account: CloudAccount(id: 'pilot', name: 'Test', leafletSearch: true),
  );
}

class _Instructions extends Fake implements AccountApi {
  int calls = 0;
  @override
  Future<Map<String, Object?>> leaflet(Map<String, Object?> product) async {
    calls++;
    return {
      'source': 'https://grls.minzdrav.gov.ru/example.pdf',
      'kind': 'pdf',
      'description': 'Короткое описание',
      'steps': ['Первый пункт'],
    };
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(demoPreferences()));
  tearDown(hideAppToast);

  final clock = DateTime.now();
  final today = DateTime(clock.year, clock.month, clock.day);
  final syrup = Medicine(
    id: 'syrup',
    name: 'Нурофен для детей',
    form: 'Суспензия для приёма внутрь',
    dosage: '',
    quantity: 1,
    unit: 'флакон',
    location: 'Верхняя полка',
    expiryDate: DateTime(today.year + 1, 4, 30),
    stockLevel: StockLevel.full,
    description: 'Жаропонижающее для детей с 3 месяцев',
  );
  final thermometer = Medicine(
    id: 'device',
    name: 'Термометр электронный',
    form: 'Прибор',
    dosage: '',
    quantity: 1,
    unit: 'шт.',
    location: 'Ящик стола',
    noExpiry: true,
    tracksStock: false,
    notes: 'Батарейка LR41.',
    addedAt: today,
  );
  final expired = Medicine(
    id: 'expired',
    name: 'Отофизин',
    form: 'Капли ушные',
    dosage: '',
    quantity: 1,
    unit: 'флакон',
    location: 'Сумка в прихожей',
    expiryDate: today.subtract(const Duration(days: 10)),
    stockLevel: StockLevel.lessThanHalf,
  );
  final openedExpired = Medicine(
    id: 'opened-expired',
    name: 'Тобрекс',
    form: 'Капли глазные',
    dosage: '',
    quantity: 1,
    unit: 'флакон',
    location: 'Холодильник',
    expiryDate: DateTime(today.year + 2, 3, 31),
    openedAt: today.subtract(const Duration(days: 40)),
    afterOpeningDays: 28,
    stockLevel: StockLevel.lessThanHalf,
  );
  final pills = Medicine(
    id: 'pills',
    name: 'Амброксол',
    form: 'Таблетки',
    dosage: '30 мг',
    quantity: 2,
    unit: 'таблетки',
    location: 'Верхняя полка',
    expiryDate: DateTime(today.year + 1, 1, 31),
    gtin: '04600000009999',
    packageDescription: '2 x БЛИСТЕР по 10 шт',
  );
  final course = TreatmentCourse(
    id: 'cold',
    name: 'Простуда',
    person: 'Я',
    startsAt: today,
  );
  final doses = [
    for (final (id, hour) in [('r1', 8), ('r2', 14), ('r3', 20)])
      MedicationReminder(
        id: id,
        medicineId: 'pills',
        hour: hour,
        minute: 0,
        dose: '1 таблетка',
        enabled: true,
        courseId: 'cold',
        unit: 'таблетка',
      ),
  ];

  Future<ProviderContainer> pumpCard(
    WidgetTester tester,
    String id, {
    _Instructions? pilot,
    bool enableNote = false,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final container = ProviderContainer(
      overrides: [
        if (pilot != null) ...[
          accountProvider.overrideWith(_Pilot.new),
          accountApiProvider.overrideWithValue(pilot),
        ],
        // A bundled picture stands in for the catalog photo of «pills».
        drugPhotoProvider.overrideWith(
          (ref, gtin) async => gtin == '04600000009999'
              ? const DrugPhoto(
                  asset: 'assets/illustrations/empty-first-aid-kit-liquid-glass-v2.png',
                  isDemo: true,
                )
              : null,
        ),
      ],
    );
    addTearDown(container.dispose);
    final state = await container.read(appControllerProvider.future);
    await container
        .read(appControllerProvider.notifier)
        .restoreSnapshot(
          state.copyWith(
            medicines: [
              ...state.medicines,
              for (final item in [
                syrup,
                thermometer,
                expired,
                openedExpired,
                pills,
              ])
                Medicine.fromJson({
                  ...item.toJson(),
                  if (enableNote) 'showNote': true,
                  'pharmacyId': state.selectedPharmacyId,
                }),
            ],
            reminders: [...state.reminders, ...doses],
            courses: [...state.courses, course],
          ),
        );
    appRouter.go(AppRoutes.medicine(id));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AptechkaApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('level stock: «Вскрыть» and the level bar', (tester) async {
    final container = await pumpCard(tester, 'syrup');
    expect(find.text('Нурофен для детей'), findsOneWidget);
    expect(find.text('Жаропонижающее для детей с 3 месяцев'), findsOneWidget);
    expect(find.text('Полный'), findsOneWidget);
    expect(find.text('Вскрыть'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Меньше половины'));
    await tester.pumpAndSettle();
    final item = container
        .read(appControllerProvider)
        .requireValue
        .medicines
        .firstWhere((m) => m.id == 'syrup');
    expect(item.stockLevel, StockLevel.lessThanHalf);
    expect(item.stockUpdatedAt, isNotNull);
  });

  testWidgets('«Отметить вскрытие» without a term asks for it, then shows it', (
    tester,
  ) async {
    final container = await pumpCard(tester, 'syrup');
    await tester.tap(find.text('Вскрыть'));
    await tester.pumpAndSettle();
    expect(find.text('Когда открыли флакон?'), findsOneWidget);
    expect(find.text('Не выбрано'), findsOneWidget);
    await tester.tap(find.text('Отметить вскрытие').last);
    await tester.pumpAndSettle();
    expect(find.text('Нужен срок после вскрытия'), findsOneWidget);
    expect(find.text('Неизвестно'), findsOneWidget);
    expect(find.text('Вскрыть'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Указать срок из инструкции'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('После вскрытия'), findsOneWidget);
    expect(find.text('Не указан'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Характеристики'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Указать срок из инструкции'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('28 дней'));
    await tester.pumpAndSettle();
    final item = container
        .read(appControllerProvider)
        .requireValue
        .medicines
        .firstWhere((m) => m.id == 'syrup');
    expect(item.openedAt, today);
    expect(item.afterOpeningDays, 28);
    expect(find.text('Нужен срок после вскрытия'), findsNothing);
    expect(find.text('Осталось 28 из 28 дней'), findsOneWidget);
  });

  testWidgets('term after opening is over', (tester) async {
    await pumpCard(tester, 'opened-expired');
    expect(find.text('Срок после вскрытия истёк'), findsNWidgets(2));
    expect(find.text('Убрать из аптечки'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('После вскрытия'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('28 дней'), findsOneWidget);
  });

  testWidgets('«Лечение» row opens the course (1720:26244)', (tester) async {
    await pumpCard(tester, 'pills');
    // The banner stays about the stock; the course is a row.
    expect(find.text('Осталось 2 таблетки'), findsOneWidget);
    final row = find.text('В курсе «Простуда»');
    await tester.scrollUntilVisible(
      row,
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Лечение'), findsWidgets);
    expect(
      find.text('3 раза в день · запаса хватит на 1 день'),
      findsOneWidget,
    );
    // Out from under the tab bar.
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(
      appRouter.routerDelegate.currentConfiguration.last.matchedLocation,
      AppRoutes.course('cold'),
    );
  });

  testWidgets('photo opens full screen', (tester) async {
    await pumpCard(tester, 'pills');
    await tester.tap(find.bySemanticsLabel(RegExp('Открыть фото')));
    await tester.pumpAndSettle();
    expect(find.text('РЛС Аврора · тестовый доступ'), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    expect(find.text('Амброксол, 30 мг'), findsOneWidget);
  });

  testWidgets('Description is private and moves to the photo after a tap', (
    tester,
  ) async {
    final api = _Instructions();
    final container = await pumpCard(tester, 'pills', pilot: api);
    expect(api.calls, 0);
    final button = find.text('Получить краткую инструкцию');
    await tester.scrollUntilVisible(
      button,
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(api.calls, 1);
    expect(find.text('Источник · инструкция ГРЛС'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byType(PackageHero),
      -160,
      scrollable: find.byType(Scrollable).last,
    );
    expect(
      find.descendant(
        of: find.byType(PackageHero),
        matching: find.text('Короткое описание'),
      ),
      findsOneWidget,
    );
    expect(
      container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .firstWhere((m) => m.id == 'pills')
          .description,
      isNull,
    );
  });

  test('Hidden notes survive saving and can be restored', () {
    final hidden = Medicine.fromJson(
      thermometer.copyWith(showNote: false).toJson(),
    );
    expect(hidden.noteVisible, isFalse);
    expect(hidden.copyWith(showNote: true).notes, thermometer.notes);
    expect(thermometer.noteVisible, isTrue);
    expect(syrup.noteVisible, isFalse);
  });

  testWidgets('An empty note is hidden by default', (tester) async {
    await pumpCard(tester, 'syrup');
    await tester.scrollUntilVisible(
      find.text('Характеристики'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Добавить заметку'), findsNothing);
    expect(find.text('Заметка'), findsNothing);
  });

  testWidgets('An enabled note can be filled from the card', (tester) async {
    final container = await pumpCard(tester, 'syrup', enableNote: true);
    await tester.scrollUntilVisible(
      find.text('Характеристики'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Заметка'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить заметку'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'По 5 мл после еды');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    final item = container
        .read(appControllerProvider)
        .requireValue
        .medicines
        .firstWhere((m) => m.id == 'syrup');
    expect(item.notes, 'По 5 мл после еды');
    expect(find.text('Инструкции нет в справочнике'), findsNothing);
    expect(find.text('По 5 мл после еды'), findsOneWidget);
  });

  testWidgets('«Сколько осталось?»: pieces with the package size', (
    tester,
  ) async {
    final container = await pumpCard(tester, 'pills');
    await tester.tap(find.text('2 таблетки'));
    await tester.pumpAndSettle();
    expect(find.text('Сколько осталось?'), findsOneWidget);
    // One sheet for the list and the card (880:14866).
    expect(find.text('Амброксол, 30 мг · верхняя полка'), findsOneWidget);
    expect(find.textContaining('Сейчас 2 из 20'), findsOneWidget);
    // «+ · value · −»: «−» is the main button on the right.
    final plus = tester.getCenter(find.bySemanticsLabel('Больше').last);
    final minus = tester.getCenter(find.bySemanticsLabel('Меньше').last);
    expect(plus.dx, lessThan(minus.dx));
    await tester.tap(find.bySemanticsLabel('Больше').last);
    await tester.pump();
    expect(find.textContaining('Было 2 из 20'), findsOneWidget);
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(
      container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .firstWhere((m) => m.id == 'pills')
          .quantity,
      3,
    );
  });

  testWidgets('«Сколько осталось?»: by level', (tester) async {
    final container = await pumpCard(tester, 'syrup');
    await tester.tap(find.text('Полный'));
    await tester.pumpAndSettle();
    expect(
      find.text('Нурофен для детей. Достаточно оценить на глаз'),
      findsOneWidget,
    );
    await tester.tap(find.text('Меньше половины'));
    await tester.pump();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(
      container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .firstWhere((m) => m.id == 'syrup')
          .stockLevel,
      StockLevel.lessThanHalf,
    );
  });

  testWidgets('«Перенести …» from the card is the list sheet', (tester) async {
    await pumpCard(tester, 'pills');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Перенести'));
    await tester.pumpAndSettle();
    expect(find.text('Перенести Амброксол'), findsOneWidget);
    expect(find.text('Куда переложили упаковку?'), findsOneWidget);
    expect(find.text('Сейчас здесь'), findsOneWidget);
  });

  testWidgets('«Убрать» without a suggested reason waits for one', (
    tester,
  ) async {
    final container = await pumpCard(tester, 'pills');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Убрать'));
    await tester.pumpAndSettle();
    final button = find.text('Убрать из аптечки');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Убрать Амброксол?'), findsOneWidget);
    await tester.tap(find.text('Добавлено по ошибке'));
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .any((m) => m.id == 'pills'),
      isFalse,
    );
    expect(find.text('Амброксол убран из аптечки'), findsOneWidget);
    // Let the toast time out.
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('device: stock off, note and no expiry', (tester) async {
    await pumpCard(tester, 'device');
    expect(find.text('Остаток не учитываем'), findsOneWidget);
    expect(find.text('Без срока годности'), findsOneWidget);
    expect(find.text('Вскрыть'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Заметка'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Батарейка LR41.'), findsOneWidget);
  });

  testWidgets('expired: banner asks the reason, removes with undo', (
    tester,
  ) async {
    final container = await pumpCard(tester, 'expired');
    expect(find.text('Срок истёк — не используйте'), findsOneWidget);
    expect(find.text('10 дней назад'), findsOneWidget);
    await tester.tap(find.text('Убрать из аптечки'));
    await tester.pumpAndSettle();
    expect(find.text('Убрать Отофизин?'), findsOneWidget);
    expect(find.text('Срок истёк, выбросили'), findsOneWidget);
    await tester.tap(find.text('Убрать из аптечки').last);
    await tester.pumpAndSettle();
    expect(find.text('Отофизин убран из аптечки'), findsOneWidget);
    expect(
      container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .any((m) => m.id == 'expired'),
      isFalse,
    );
    expect(find.text('Отменить'), findsOneWidget);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(
      container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .any((m) => m.id == 'expired'),
      isTrue,
    );
  });

  testWidgets('narrow screen and large type do not overflow', (tester) async {
    for (final id in [
      'syrup',
      'device',
      'expired',
      'opened-expired',
      'pills',
      'ibuprofen-demo',
    ]) {
      await pumpCard(tester, id, size: const Size(320, 640), textScale: 1.3);
      await tester.scrollUntilVisible(
        find.text('Характеристики'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(tester.takeException(), isNull, reason: id);
    }
  });

  testWidgets('«Другая дата» opens the «Дата вскрытия» wheels (1717:25211)', (
    tester,
  ) async {
    final container = await pumpCard(tester, 'syrup');
    await tester.tap(find.text('Вскрыть'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Другая дата'));
    await tester.pumpAndSettle();
    expect(find.text('Дата вскрытия'), findsOneWidget);
    expect(
      find.text('Нурофен для детей. Не помните точно — укажите примерно'),
      findsOneWidget,
    );
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отметить вскрытие').last);
    await tester.pumpAndSettle();
    final opened = container
        .read(appControllerProvider)
        .requireValue
        .medicines
        .firstWhere((m) => m.id == 'syrup')
        .openedAt!;
    expect(opened, today.subtract(const Duration(days: 1)));
  });

  testWidgets('expired: «Убрать» once — in the banner (875:12806)', (
    tester,
  ) async {
    await pumpCard(tester, 'expired');
    expect(find.text('Убрать из аптечки'), findsOneWidget);
    expect(find.text('Убрать'), findsNothing);
    expect(find.text('Перенести'), findsOneWidget);
  });

  testWidgets('«Закончилось» → «Добавить упаковку» opens the form', (
    tester,
  ) async {
    final container = await pumpCard(tester, 'pills');
    await container
        .read(appControllerProvider.notifier)
        .setQuantity('pills', 0);
    await tester.pumpAndSettle();
    expect(find.text('Закончилось'), findsOneWidget);
    expect(find.text('Купили новый — добавьте упаковку'), findsOneWidget);
    await tester.tap(find.text('Добавить упаковку'));
    await tester.pumpAndSettle();
    expect(find.byType(AddMedicineScreen), findsOneWidget);
    expect(find.textContaining('Амброксол'), findsWidgets);
  });

  testWidgets('«Только просмотр»: the owner removes it (1718:26200)', (
    tester,
  ) async {
    final container = await pumpCard(tester, 'expired');
    final state = container.read(appControllerProvider).requireValue;
    await container
        .read(appControllerProvider.notifier)
        .restoreSnapshot(
          state.copyWith(
            pharmacies: [
              for (final kit in state.pharmacies)
                kit.id == state.selectedPharmacyId
                    ? Pharmacy(
                        id: kit.id,
                        name: kit.name,
                        ownerLabel: 'Сергей',
                        isShared: true,
                        canEdit: false,
                      )
                    : kit,
            ],
          ),
        );
    await tester.pumpAndSettle();
    expect(
      find.text('Убрать его может Сергей — у вас только просмотр'),
      findsOneWidget,
    );
    expect(find.text('Убрать из аптечки'), findsNothing);
    expect(find.text('Перенести'), findsNothing);
    expect(find.byTooltip('Изменить'), findsNothing);
  });

  testWidgets('«Добавлено …» scrolls above the tab bar', (tester) async {
    await pumpCard(tester, 'pills');
    // The thermometer has an add date; the list ends with it.
    appRouter.go(AppRoutes.medicine('device'));
    await tester.pumpAndSettle();
    final meta = find.textContaining('Добавлено');
    await tester.drag(find.byType(ListView).last, const Offset(0, -2000));
    await tester.pumpAndSettle();
    final tabBar = find.byType(AppNavigationBar);
    expect(
      tester.getBottomLeft(meta).dy,
      lessThanOrEqualTo(tester.getTopLeft(tabBar).dy),
    );
  });
}
