import 'package:aptechka/features/inventory/domain/package_detail.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/medicines/domain/stock_level.dart';
import 'package:aptechka/features/reminders/domain/course_form.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:flutter_test/flutter_test.dart';

Medicine medicine({
  String form = 'Порошок',
  String unit = 'пакетиков',
  StockLevel? level,
}) => Medicine(
  id: 'm',
  name: 'ТераФлю',
  form: form,
  dosage: '325 мг',
  quantity: 10,
  unit: unit,
  location: '',
  stockLevel: level,
);

MedicationReminder reminder(String unit, {int amount = 1, String? dose}) =>
    MedicationReminder(
      id: 'r',
      medicineId: 'm',
      courseId: 'c',
      hour: 8,
      minute: 0,
      dose: dose ?? quantityLabel(amount, unit),
      amount: amount,
      unit: unit,
      enabled: true,
    );

void main() {
  test('a dose uses the singular unit of the package', () {
    expect(unitSingular('пакетиков'), 'пакетик');
    expect(unitSingular('таблеток'), 'таблетка');
    expect(unitSingular('мл'), 'мл');
    expect(unitSingular(''), '');
    expect(defaultDoseUnit(medicine()), 'пакетик');
    expect(
      defaultDoseUnit(medicine(form: 'Капли назальные', unit: 'флакон')),
      'капля',
    );
    // No «пакетик» and «пакетиков» side by side.
    expect(
      doseUnits(medicine(), 'пакетик').where((u) => u.startsWith('пакетик')),
      ['пакетик'],
    );
    expect(quantityLabel(2, 'капля'), '2 капли');
    expect(quantityLabel(5, 'доза'), '5 доз');
  });

  test('sachets are taken from the stock in any grammatical form', () {
    expect(intakeDeductsStock(reminder('пакетик'), medicine()), isTrue);
    expect(intakeDeductsStock(reminder('пакетиков'), medicine()), isTrue);
    expect(
      intakeDeductsStock(reminder('капля'), medicine(unit: 'капсул')),
      isFalse,
    );
    expect(stockCountsDoses([reminder('пакетик')], medicine()), isTrue);
    expect(
      stockCountsDoses([
        reminder('флакон'),
      ], medicine(unit: 'флакон', level: StockLevel.full)),
      isFalse,
    );
  });

  test('a saved «1 пакетиков» is read as «1 пакетик»', () {
    MedicationReminder load(MedicationReminder r) =>
        MedicationReminder.fromJson(r.toJson());
    expect(load(reminder('пакетиков', dose: '1 пакетиков')).dose, '1 пакетик');
    expect(load(reminder('', dose: 'по схеме')).dose, 'по схеме');
  });

  test('labels and the next free time', () {
    expect(daysLabel(21), '21 день');
    expect(repeatLabel(0), 'Без повтора');
    expect(repeatLabel(10), 'Через 10 минут');
    expect(nextIntakeMinutes([8 * 60]), 13 * 60);
    expect(nextIntakeMinutes([8 * 60, 13 * 60]), 21 * 60);
  });
}
