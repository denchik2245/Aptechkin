import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:aptechka/features/reminders/domain/notification_plan.dart';
import 'package:aptechka/features/reminders/domain/treatment_course.dart';
import 'package:aptechka/features/settings/domain/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Thursday, 29 October 2026, 13:05.
  final now = DateTime(2026, 10, 29, 13, 5);
  final today = DateTime(2026, 10, 29);

  Medicine drug(
    String id,
    String name,
    String dosage, {
    int quantity = 20,
    DateTime? expiry,
  }) => Medicine(
    id: id,
    name: name,
    form: 'Таблетки',
    dosage: dosage,
    quantity: quantity,
    unit: 'таблетка',
    location: 'Полка',
    expiryDate: expiry,
  );

  MedicationReminder reminder(
    String id,
    String medicineId,
    int hour, {
    String? courseId,
    String condition = '',
  }) => MedicationReminder(
    id: id,
    medicineId: medicineId,
    hour: hour,
    minute: 0,
    dose: '1 таблетка',
    amount: 1,
    unit: 'таблетка',
    enabled: true,
    courseId: courseId,
    condition: condition,
  );

  TreatmentCourse mom({
    int repeatMinutes = 10,
    bool notifications = true,
    bool stockAlert = false,
  }) => TreatmentCourse(
    id: 'mom',
    name: 'Давление',
    person: 'Мама',
    startsAt: DateTime(2026, 10, 1),
    durationDays: null,
    repeatMinutes: repeatMinutes,
    notifications: notifications,
    stockAlert: stockAlert,
  );

  AppState state({
    List<IntakeRecord> records = const [],
    List<TreatmentCourse>? courses,
    AppSettings settings = const AppSettings(digestEnabled: false),
    int losartan = 20,
    List<Medicine> extra = const [],
  }) => AppState(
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
    medicines: [
      drug('ibu', 'Ибупрофен', '200 мг'),
      drug('vit', 'Витамин D3', ''),
      drug('los', 'Лозартан', '50 мг', quantity: losartan),
      ...extra,
    ],
    reminders: [
      reminder('ibu-8', 'ibu', 8, condition: 'после еды'),
      reminder('vit-8', 'vit', 8),
      reminder('ibu-13', 'ibu', 13),
      reminder('ibu-21', 'ibu', 21),
      reminder('los-9', 'los', 9, courseId: 'mom'),
    ],
    intakeRecords: records,
    courses: courses ?? [mom()],
    settings: settings,
  );

  group('intake pushes', () {
    test('one intake: name, dose and three buttons (1038:20366)', () {
      final plan = planIntakeNotifications(state(), now);
      final first = plan.first;
      expect(first.at, DateTime(2026, 10, 29, 21));
      expect(first.title, 'Я · Ибупрофен, 200 мг');
      expect(first.body, '21:00 · 1 таблетка');
      expect(first.actions, [
        IntakeAction.taken,
        IntakeAction.defer,
        IntakeAction.skip,
      ]);
      expect(first.intakes, [IntakeRef('ibu-21', today)]);
      // 13:00 has passed and has no course, so no repeats.
      expect(plan.where((p) => p.at.day == 29), hasLength(1));
    });

    test('several drugs at one time make one push (1891:30083)', () {
      final plan = planIntakeNotifications(state(), now);
      final morning = plan.firstWhere(
        (p) => p.at == DateTime(2026, 10, 30, 8),
      );
      expect(morning.title, 'Я · Ибупрофен и Витамин D3');
      expect(
        morning.body,
        '08:00 · Ибупрофен, 200 мг — 1 таблетка после еды, '
        'Витамин D3 — 1 таблетка',
      );
      expect(morning.actions, [
        IntakeAction.taken,
        IntakeAction.defer,
        IntakeAction.separately,
      ]);
      expect(morning.intakes, hasLength(2));
    });

    test('a course push repeats twice and leaves when the repeat comes', () {
      final plan = planIntakeNotifications(
        state(),
        DateTime(2026, 10, 29, 9, 5),
      ).where((p) => p.title.startsWith('Мама')).toList();
      final todays = plan.where((p) => p.at.day == 29).toList();
      expect(todays.map((p) => p.at), [
        DateTime(2026, 10, 29, 9, 10),
        DateTime(2026, 10, 29, 9, 20),
      ]);
      expect(todays.first.timeoutMinutes, 10);
      expect(todays.first.followUpIds, [todays.last.id]);
      expect(todays.last.timeoutMinutes, isNull);
      expect(todays.last.followUpIds, isEmpty);
      // Tomorrow: the push itself and two repeats.
      expect(plan.where((p) => p.at.day == 30), hasLength(3));
    });

    test('marked intakes are not planned, deferred ones once', () {
      final plan = planIntakeNotifications(
        state(
          records: [
            IntakeRecord(
              reminderId: 'ibu-21',
              occurredAt: now,
              scheduledDate: today,
              status: IntakeStatus.taken,
            ),
            IntakeRecord(
              reminderId: 'los-9',
              occurredAt: DateTime(2026, 10, 29, 9, 2),
              scheduledDate: today,
              status: IntakeStatus.deferred,
              deferredUntil: DateTime(2026, 10, 29, 9, 17),
            ),
          ],
        ),
        DateTime(2026, 10, 29, 9, 5),
      );
      final todays = plan.where((p) => p.at.day == 29).toList();
      expect(todays.map((p) => p.at), [
        DateTime(2026, 10, 29, 9, 17),
        DateTime(2026, 10, 29, 13),
      ]);
      expect(todays.first.body, startsWith('09:17 · '));
      expect(todays.first.followUpIds, isEmpty);
    });

    test('without names on the lock screen: no drug and no buttons', () {
      final plan = planIntakeNotifications(
        state(
          settings: const AppSettings(
            digestEnabled: false,
            lockScreenDetails: false,
          ),
        ),
        now,
      );
      expect(plan.first.title, 'Время приёма лекарства');
      expect(
        plan.first.body,
        '21:00 · Откройте Аптечкин, чтобы отметить приём',
      );
      expect(plan.first.actions, isEmpty);
    });

    test('switched off for the course or in the settings', () {
      final quiet = planIntakeNotifications(
        state(courses: [mom(notifications: false)]),
        now,
      );
      expect(quiet.where((p) => p.title.startsWith('Мама')), isEmpty);
      expect(
        planIntakeNotifications(
          state(
            settings: const AppSettings(
              digestEnabled: false,
              intakeSchedule: false,
            ),
          ),
          now,
        ),
        isEmpty,
      );
    });

    test('ids are stable and positive', () {
      final a = planIntakeNotifications(state(), now);
      final b = planIntakeNotifications(state(), now);
      expect(a.map((p) => p.id), b.map((p) => p.id));
      expect(a.every((p) => p.id > 0), isTrue);
      expect(a.map((p) => p.id).toSet(), hasLength(a.length));
    });
  });

  group('stock push', () {
    test('with the first intake of the course, days counted to then', () {
      final plan = planStockNotifications(
        state(courses: [mom(stockAlert: true)], losartan: 3),
        now,
      );
      expect(plan, hasLength(1));
      expect(plan.single.at, DateTime(2026, 10, 30, 9));
      expect(plan.single.title, 'Мама · Лозартана хватит на 2 дня');
      expect(
        plan.single.body,
        'Купите до 1 ноября, чтобы не прервать приём',
      );
    });

    test('nothing when the stock lasts or the warning is off', () {
      expect(
        planStockNotifications(state(courses: [mom(stockAlert: true)]), now),
        isEmpty,
      );
      expect(
        planStockNotifications(
          state(courses: [mom()], losartan: 3),
          now,
        ),
        isEmpty,
      );
    });

    test('without names on the lock screen (1038:20414)', () {
      final plan = planStockNotifications(
        state(
          courses: [mom(stockAlert: true)],
          losartan: 3,
          settings: const AppSettings(
            digestEnabled: false,
            lockScreenDetails: false,
          ),
        ),
        now,
      );
      expect(plan.single.title, 'Пора пополнить запас');
      expect(plan.single.body, 'Подробности — в Аптечкине');
    });
  });

  group('digest', () {
    test('the next digests that have something to say', () {
      final plan = planDigestNotifications(
        state(
          settings: const AppSettings(),
          extra: [
            drug('oto', 'Отофизин', '', expiry: DateTime(2026, 10, 1)),
          ],
        ),
        now,
      );
      expect(plan.map((p) => p.at), [
        DateTime(2026, 11, 1, 10),
        DateTime(2026, 11, 8, 10),
        DateTime(2026, 11, 15, 10),
      ]);
      expect(plan.first.title, 'Проверьте аптечки');
      expect(plan.first.body, 'В «Доме» 1 истёк');
    });

    test('none when nothing to check or when switched off', () {
      expect(
        planDigestNotifications(state(settings: const AppSettings()), now),
        isEmpty,
      );
      expect(
        planDigestNotifications(
          state(
            extra: [
              drug('oto', 'Отофизин', '', expiry: DateTime(2026, 10, 1)),
            ],
          ),
          now,
        ),
        isEmpty,
      );
    });
  });

  test('everything sorted by time', () {
    final plan = planNotifications(
      state(courses: [mom(stockAlert: true)], losartan: 3),
      now,
    );
    for (var i = 1; i < plan.length; i++) {
      expect(plan[i].at.isBefore(plan[i - 1].at), isFalse);
    }
    expect(plan.length, lessThanOrEqualTo(maxPlanned));
  });

  test('payload goes there and back', () {
    final planned = planIntakeNotifications(state(), now).first;
    final payload = NotificationPayload.tryParse(planned.payload)!;
    expect(payload.kind, NotificationKind.intake);
    expect(payload.id, planned.id);
    expect(payload.at, planned.at);
    expect(payload.title, planned.title);
    expect(payload.intakes, planned.intakes);
    expect(payload.actions, planned.actions);
    expect(NotificationPayload.tryParse('{oops'), isNull);
  });

  group('buttons pressed outside the app', () {
    NotificationActionRecord pressed(
      IntakeAction action,
      List<IntakeRef> intakes,
    ) {
      final record = NotificationActionRecord(action, now, intakes);
      return NotificationActionRecord.tryParse(record.encode())!;
    }

    test('«Принял оба» marks both, already marked ones stay', () {
      final marks = pendingIntakeMarks(
        state(
          records: [
            IntakeRecord(
              reminderId: 'vit-8',
              occurredAt: DateTime(2026, 10, 29, 8, 3),
              scheduledDate: today,
              status: IntakeStatus.taken,
            ),
          ],
        ),
        [
          pressed(IntakeAction.taken, [
            IntakeRef('ibu-8', today),
            IntakeRef('vit-8', today),
          ]),
        ],
        now,
      );
      expect(marks, hasLength(1));
      expect(marks.single.reminderId, 'ibu-8');
      expect(marks.single.status, IntakeStatus.taken);
      expect(marks.single.at, now);
    });

    test('«Отложить» defers for 15 minutes, «Пропустить» skips', () {
      final marks = pendingIntakeMarks(
        state(),
        [
          pressed(IntakeAction.defer, [IntakeRef('ibu-13', today)]),
          pressed(IntakeAction.skip, [IntakeRef('ibu-13', today)]),
          pressed(IntakeAction.taken, [IntakeRef('ibu-13', today)]),
        ],
        now,
      );
      expect(marks.map((m) => m.status), [
        IntakeStatus.deferred,
        IntakeStatus.skipped,
      ]);
      expect(marks.first.deferredUntil, DateTime(2026, 10, 29, 13, 20));
    });

    test('a removed reminder or a day ahead is left out', () {
      final marks = pendingIntakeMarks(
        state(),
        [
          pressed(IntakeAction.taken, [
            IntakeRef('gone', today),
            IntakeRef('ibu-8', DateTime(2026, 10, 30)),
          ]),
        ],
        now,
      );
      expect(marks, isEmpty);
    });
  });
}
