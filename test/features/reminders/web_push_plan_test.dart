import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:aptechka/features/reminders/domain/notification_plan.dart';
import 'package:aptechka/features/reminders/domain/treatment_course.dart';
import 'package:aptechka/features/reminders/domain/web_push_plan.dart';
import 'package:aptechka/features/settings/domain/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 10, 29);

  AppState state({List<IntakeRecord> records = const []}) => AppState(
    pharmacies: const [
      Pharmacy(
        id: 'home',
        name: 'Дом',
        ownerLabel: 'Вы',
        isShared: false,
        canEdit: true,
      ),
    ],
    selectedPharmacyId: 'home',
    medicines: const [
      Medicine(
        id: 'los',
        name: 'Лозартан',
        form: 'Таблетки',
        dosage: '50 мг',
        quantity: 20,
        unit: 'таблетка',
        location: 'Полка',
      ),
    ],
    reminders: const [
      MedicationReminder(
        id: 'los-9',
        medicineId: 'los',
        hour: 9,
        minute: 0,
        dose: '1 таблетка',
        amount: 1,
        unit: 'таблетка',
        enabled: true,
        courseId: 'mom',
      ),
    ],
    intakeRecords: records,
    courses: [
      TreatmentCourse(
        id: 'mom',
        name: 'Давление',
        person: 'Мама',
        startsAt: DateTime(2026, 10, 1),
        durationDays: null,
        repeatMinutes: 10,
      ),
    ],
    settings: const AppSettings(digestEnabled: false),
  );

  test('an intake and its repeats share a tag and the time of the intake', () {
    // 09:05: the first push has passed, two repeats are left.
    final plan = planNotifications(state(), DateTime(2026, 10, 29, 9, 5));
    final items = webPushItems(plan);
    final todays = items.take(2).toList();
    expect(todays.map((i) => i['at']), [
      DateTime(2026, 10, 29, 9, 10).millisecondsSinceEpoch ~/ 1000,
      DateTime(2026, 10, 29, 9, 20).millisecondsSinceEpoch ~/ 1000,
    ]);
    expect(todays[0]['tag'], todays[1]['tag']);
    expect(todays.map((i) => i['time']), ['09:00', '09:00']);
    expect(todays[0]['intakes'], ['los-9|2026-10-29']);
    expect(todays[0]['kind'], 'intake');
    expect(todays[0]['count'], 1);
    // The next day is another chain.
    expect(items[2]['tag'], isNot(todays[0]['tag']));
  });

  test('names of medicines and people stay on the device', () {
    final plan = planNotifications(state(), DateTime(2026, 10, 29, 8));
    final item = webPushItems(plan).first;
    expect(item.containsKey('title'), isFalse);
    expect(item.containsKey('body'), isFalse);
    expect(item['time'], '09:00');
    expect(item.toString(), isNot(contains('Лозартан')));
    expect(item.toString(), isNot(contains('Мама')));
  });

  test('stock and digest pushes', () {
    final at = DateTime(2026, 10, 30, 19, 30);
    final items = webPushItems([
      PlannedNotification(
        id: 7,
        kind: NotificationKind.digest,
        at: at,
        title: 'Проверьте аптечки',
        body: 'В «Доме» 1 истёк',
      ),
      PlannedNotification(
        id: 8,
        kind: NotificationKind.stock,
        at: at,
        title: 'Мама · Лозартана хватит на 2 дня',
        body: 'Купите до 1 ноября, чтобы не прервать приём',
      ),
    ]);
    expect(items.map((i) => i['tag']), ['digest', 's8']);
    expect(items.map((i) => i['time']), ['19:30', '19:30']);
    expect(items.map((i) => i['count']), [1, 1]);
  });

  test('intake refs survive the round trip', () {
    final ref = IntakeRef('a|b', DateTime(2026, 3, 5, 14));
    expect(webPushIntakeRef(ref), 'a|b|2026-03-05');
    expect(parseWebPushIntakeRef('a|b|2026-03-05'), ref);
    expect(parseWebPushIntakeRef('broken'), isNull);
  });

  test('shown pushes of marked intakes are taken off', () {
    final shown = [
      (tag: 'i1', intakes: ['los-9|2026-10-29']),
      (tag: 'digest', intakes: <String>[]),
    ];
    expect(settledWebPushTags(state(), shown), isEmpty);
    final marked = state(
      records: [
        IntakeRecord(
          reminderId: 'los-9',
          occurredAt: DateTime(2026, 10, 29, 9, 3),
          scheduledDate: today,
          status: IntakeStatus.taken,
        ),
      ],
    );
    expect(settledWebPushTags(marked, shown), ['i1']);
  });
}
