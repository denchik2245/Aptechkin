import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/kit_state.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/medicines/domain/medicine_purpose.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 9, 10);

  AppState state(List<Medicine> medicines) => AppState(
    pharmacies: const [
      Pharmacy(
        id: 'home',
        name: 'Дом',
        ownerLabel: 'Вы',
        isShared: false,
        canEdit: true,
      ),
      Pharmacy(
        id: 'dacha',
        name: 'Дача',
        ownerLabel: 'Вы',
        isShared: false,
        canEdit: true,
      ),
    ],
    selectedPharmacyId: 'home',
    medicines: medicines,
    reminders: const [],
    intakeRecords: const [],
  );

  final far = DateTime(2028, 9);
  final past = DateTime(2026, 8, 31);

  // «Дом» of 1677:24971: Отофизин expired (ear), Називин opened with 3 days
  // left (runny nose), Амброксол 2 left (cough), Ибупрофен and Парацетамол
  // (fever), Смекта (stomach); Траумель on «Дача» (wounds), nothing for
  // allergy.
  Medicine named(
    String name,
    MedicinePurpose purpose, {
    String kit = 'home',
    String place = 'Полка',
    int quantity = 4,
    String unit = 'флакон',
    DateTime? expiry,
    DateTime? openedAt,
    int? afterOpening,
  }) => Medicine(
    id: name,
    pharmacyId: kit,
    name: name,
    form: 'Таблетки',
    dosage: '',
    quantity: quantity,
    unit: unit,
    location: place,
    expiryDate: expiry,
    openedAt: openedAt,
    afterOpeningDays: afterOpening,
    purposes: [purpose],
  );

  final figma = state([
    named('Отофизин', MedicinePurpose.ear, expiry: past),
    named(
      'Називин',
      MedicinePurpose.runnyNose,
      expiry: far,
      openedAt: DateTime(2026, 8, 14),
      afterOpening: 30,
    ),
    named(
      'Амброксол',
      MedicinePurpose.cough,
      expiry: far,
      quantity: 2,
      unit: 'таблеток',
    ),
    named('Ибупрофен', MedicinePurpose.fever, expiry: far, quantity: 10),
    named('Парацетамол', MedicinePurpose.headache, expiry: far, quantity: 8),
    named(
      'Смекта',
      MedicinePurpose.stomach,
      expiry: far,
      quantity: 10,
      unit: 'пакетиков',
    ),
    named(
      'Траумель С',
      MedicinePurpose.wounds,
      kit: 'dacha',
      place: 'Ящик в прихожей',
      expiry: far,
    ),
  ]);

  test('three groups as in «Что есть от…» (1677:24971)', () {
    final groups = kitCategories(figma, 'home', now);
    String row(KitCategoryState r) => '${r.category.label}: ${r.reason}';
    expect(groups.attention.map(row), [
      'Боль в ухе: Отофизин — срок истёк',
      'Насморк: Називин — вскрыт, ещё 3 дня',
      'Кашель: Амброксол — 2 таблетки',
    ]);
    expect(groups.present.map(row), [
      'Температура и боль: Ибупрофен, Парацетамол',
      'Живот: Смекта · 10 пакетиков',
    ]);
    expect(groups.missing.map(row), [
      'Ушибы и раны: Есть на «Даче»',
      'Простуда: Нет ни в одной аптечке',
      'Мышцы и суставы: Нет ни в одной аптечке',
      'Аллергия: Нет ни в одной аптечке',
      'Горло: Нет ни в одной аптечке',
    ]);
    expect(groups.attention.first.tone, CategoryTone.fail);
    expect(groups.attention[1].tone, CategoryTone.warning);
    expect(kitStateSummary(groups), '3 категории требуют внимания');
  });

  test('category banners follow the Figma texts', () {
    String text(KitCategory category) {
      final row = kitCategory(figma, 'home', category, now);
      final banner = categoryBanner(figma, 'home', row, now)!;
      return '${banner.title} · ${banner.text}';
    }

    expect(
      text(KitCategory.ear),
      'Срок истёк · Отофизин истёк 10 дней назад — его лучше убрать. '
      'В других аптечках годных нет',
    );
    expect(
      text(KitCategory.runnyNose),
      'Скоро истечёт · Називин вскрыт — использовать ещё 3 дня. '
      'В других аптечках годных нет',
    );
    expect(
      text(KitCategory.cough),
      'Осталось мало · Амброксол — 2 таблетки. В других аптечках годных нет',
    );
    expect(
      text(KitCategory.wounds),
      'В «Доме» нет · Есть на «Даче» — ящик в прихожей. Можно перенести, '
      'если нужно держать под рукой',
    );
    expect(
      categoryBanner(
        figma,
        'home',
        kitCategory(figma, 'home', KitCategory.fever, now),
        now,
      ),
      isNull,
    );
    expect(
      kitCategory(figma, 'home', KitCategory.allergy, now).isEmpty,
      isTrue,
    );
  });

  test('used up is fail, a package in order makes the category «Есть»', () {
    final used = state([
      named('Нурофен', MedicinePurpose.fever, quantity: 0, expiry: far),
    ]);
    final row = kitCategory(used, 'home', KitCategory.fever, now);
    expect(row.tone, CategoryTone.fail);
    expect(row.reason, 'Нурофен — закончился');
    final mixed = state([
      named('Нурофен', MedicinePurpose.fever, quantity: 0, expiry: far),
      named('Ибупрофен', MedicinePurpose.fever, quantity: 10, expiry: far),
    ]);
    expect(
      kitCategory(mixed, 'home', KitCategory.fever, now).tone,
      CategoryTone.ok,
    );
  });
}
