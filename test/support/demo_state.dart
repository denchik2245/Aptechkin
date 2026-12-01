import 'dart:convert';

import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';

/// The demo data the app used to seed on first launch. The app now starts
/// with an empty «Дом»; widget tests still run against this fixture.
Map<String, Object> demoPreferences([Map<String, Object> extra = const {}]) => {
  'aptechka_state_v1': jsonEncode(demoAppState().toJson()),
  ...extra,
};

AppState demoAppState() {
  final today = DateTime.now();
  final pharmacies = [
    Pharmacy(
      id: 'home',
      name: 'Дом',
      ownerLabel: 'Вы',
      isShared: false,
      canEdit: true,
      checkedAt: today.subtract(const Duration(days: 14)),
    ),
    Pharmacy(
      id: 'mother',
      name: 'Аптечка мамы',
      ownerLabel: 'Ольга',
      isShared: true,
      canEdit: true,
      checkedAt: today.subtract(const Duration(days: 1)),
    ),
  ];
  final medicines = [
    Medicine(
      id: 'ibuprofen-demo',
      pharmacyId: 'home',
      name: 'Ибупрофен',
      activeIngredient: 'Ибупрофен',
      form: 'Таблетки',
      dosage: '200 мг',
      quantity: 14,
      unit: 'таблеток',
      expiryDate: today.add(const Duration(days: 240)),
      location: 'Верхняя полка',
      gtin: '04600000000001',
      notes: 'Информация о применении — только по официальной инструкции.',
    ),
    Medicine(
      id: 'ibuprofen-old-demo',
      pharmacyId: 'home',
      name: 'Ибупрофен',
      activeIngredient: 'Ибупрофен',
      form: 'Таблетки',
      dosage: '200 мг',
      quantity: 6,
      unit: 'таблеток',
      expiryDate: today.subtract(const Duration(days: 12)),
      location: 'Дорожная аптечка',
    ),
    Medicine(
      id: 'loratadine-demo',
      pharmacyId: 'home',
      name: 'Лоратадин',
      activeIngredient: 'Лоратадин',
      form: 'Таблетки',
      dosage: '10 мг',
      quantity: 8,
      unit: 'таблеток',
      expiryDate: DateTime(today.year + 1, today.month, today.day),
      location: 'Верхняя полка',
      gtin: '04600000000002',
    ),
    Medicine(
      id: 'saline-demo',
      pharmacyId: 'home',
      name: 'Натрия хлорид',
      activeIngredient: 'Натрия хлорид',
      form: 'Раствор',
      dosage: '0,9%',
      quantity: 2,
      unit: 'флакона',
      expiryDate: today.subtract(const Duration(days: 5)),
      location: 'Нижний ящик',
      gtin: '04600000000003',
    ),
    Medicine(
      id: 'drops-demo',
      pharmacyId: 'home',
      name: 'Капли для носа',
      form: 'Капли',
      dosage: '0,1%',
      quantity: 1,
      unit: 'флаконов',
      expiryDate: today.add(const Duration(days: 300)),
      openedAt: today.subtract(const Duration(days: 20)),
      afterOpeningDays: 30,
      location: 'Шкаф в прихожей',
      notes: 'Демонстрационные данные. Срок после вскрытия внесён для показа сценария.',
    ),
    Medicine(
      id: 'mother-demo',
      pharmacyId: 'mother',
      name: 'Лоратадин',
      form: 'Таблетки',
      dosage: '10 мг',
      quantity: 4,
      unit: 'таблеток',
      expiryDate: today.add(const Duration(days: 180)),
      location: 'Кухонный шкаф',
    ),
  ];

  return AppState(
    pharmacies: pharmacies,
    selectedPharmacyId: 'home',
    medicines: medicines,
    reminders: const [
      MedicationReminder(
        id: 'reminder-loratadine',
        medicineId: 'loratadine-demo',
        hour: 9,
        minute: 0,
        dose: '1 таблетка',
        enabled: true,
      ),
    ],
    intakeRecords: const [],
  );
}
