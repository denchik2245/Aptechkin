import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/inventory/domain/package_detail.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';

import 'medication_reminder.dart';

/// Wording and defaults of the course form and «Схема приёма».

/// «7 дней», «21 день».
String daysLabel(int days) => russianCount(days, 'день', 'дня', 'дней');

/// «Повтор» of a reminder, in minutes; 0 turns it off.
const repeatChoices = [0, 5, 10, 15, 30];

String repeatLabel(int minutes) => minutes <= 0
    ? 'Без повтора'
    : 'Через ${russianCount(minutes, 'минуту', 'минуты', 'минут')}';

/// The unit a dose starts with: drops for drops, otherwise the unit of the
/// package in the singular («пакетиков» → «пакетик»).
String defaultDoseUnit(Medicine medicine) =>
    medicine.form.toLowerCase().contains('капл')
    ? 'капля'
    : unitSingular(medicine.unit);

/// «Единица»: the usual units, the one of the package and the current one.
List<String> doseUnits(Medicine medicine, String current) => {
  'таблетка',
  'капсула',
  'капля',
  'мл',
  'доза',
  'пакетик',
  'флакон',
  unitSingular(medicine.unit),
  current,
}.where((unit) => unit.isNotEmpty).toList();

/// The stock can be compared with the doses: the package is counted in the
/// same units, not by level («Больше половины»).
bool stockCountsDoses(
  Iterable<MedicationReminder> reminders,
  Medicine medicine,
) =>
    medicine.tracksStock &&
    medicine.stockLevel == null &&
    reminders.every((r) => intakeDeductsStock(r, medicine));

/// Minutes of the day for «+ Время»: the first usual time not taken yet.
int nextIntakeMinutes(Iterable<int> taken) {
  final used = taken.toSet();
  return const [
    8,
    13,
    21,
    18,
    10,
    15,
    23,
    6,
    12,
    16,
    20,
    22,
    7,
  ].map((hour) => hour * 60).firstWhere((minutes) => !used.contains(minutes));
}
