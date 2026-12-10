import 'dart:convert';

import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:aptechka/features/reminders/domain/treatment_course.dart';

/// The kits kept in the account: one JSON document (`GET /api/cloud`) with
/// the account's kits, their packages, the courses and reminders of those
/// packages, the intake history and the shopping marks. Device settings
/// stay on the device.
///
/// Kits belong to the account when `Pharmacy.ownerAccountId` is its id;
/// other kits stay only on this phone. A shared kit is a document of its
/// own (`shared_kit_sync.dart`): here are only the person's courses,
/// reminders and shopping marks for its packages.
typedef CloudDocument = Map<String, Object?>;

/// Version of [CloudDocument]; a newer app may add fields.
const cloudDocumentFormat = 1;

const _collections = [
  'pharmacies',
  'medicines',
  'reminders',
  'courses',
  'intakeRecords',
];

String _id(Map<String, Object?> item) => item['id']! as String;

/// Intake records have no id: one record per reminder, moment and day.
String _intakeKey(Map<String, Object?> item) =>
    '${item['reminderId']}|${item['occurredAt']}|${item['scheduledDate']}';

String Function(Map<String, Object?>) _keyOf(String collection) =>
    collection == 'intakeRecords' ? _intakeKey : _id;

/// The account's part of [state], with lists in a stable order (kits in the
/// user's order, the rest by id), so two documents compare by [sameCloud].
CloudDocument cloudPart(AppState state, String accountId) {
  final part = _CloudSelection(state, accountId);
  List<Map<String, Object?>> sorted(
    String collection,
    Iterable<Map<String, Object?>> items,
  ) {
    final key = _keyOf(collection);
    return items.toList()..sort((a, b) => key(a).compareTo(key(b)));
  }

  return plainJson({
    'format': cloudDocumentFormat,
    'pharmacies': [for (final kit in part.kits) kit.toJson()],
    'medicines': sorted('medicines', part.medicines.map((m) => m.toJson())),
    'reminders': sorted('reminders', part.reminders.map((r) => r.toJson())),
    'courses': sorted('courses', part.courses.map((c) => c.toJson())),
    'intakeRecords': sorted(
      'intakeRecords',
      part.intakeRecords.map((r) => r.toJson()),
    ),
    'treatmentShoppingIds': [
      ...state.treatmentShoppingIds.where(part.tracks),
    ]..sort(),
  });
}

/// An empty document: nothing saved in the account yet.
CloudDocument emptyCloudDocument() => {
  'format': cloudDocumentFormat,
  for (final collection in _collections) collection: const <Object?>[],
  'treatmentShoppingIds': const <Object?>[],
};

bool sameCloud(CloudDocument? a, CloudDocument? b) =>
    jsonEncode(a ?? emptyCloudDocument()) ==
    jsonEncode(b ?? emptyCloudDocument());

/// [local] with its account part replaced by [document]. Kits keep their
/// place among the phone's own kits; an empty kit of the phone named like
/// a kit of the account («Дом» of the first launch) is dropped, so signing
/// in on a second phone does not leave two «Дом».
AppState withCloudPart(
  AppState local,
  CloudDocument document,
  String accountId,
) {
  final old = _CloudSelection(local, accountId);
  List<T> parse<T>(String collection, T Function(Map<String, Object?>) from) =>
      [
        for (final item in (document[collection] as List? ?? const []))
          from(Map<String, Object?>.from(item as Map)),
      ];
  final kits = parse('pharmacies', Pharmacy.fromJson)
      .map(
        (kit) => kit.ownerAccountId == accountId ? kit : kit.withOwner(accountId),
      )
      .toList();
  final medicines = parse('medicines', Medicine.fromJson);
  final reminders = parse('reminders', MedicationReminder.fromJson);
  final courses = parse('courses', TreatmentCourse.fromJson);
  final intake = parse('intakeRecords', IntakeRecord.fromJson);
  final cloudNames = {for (final kit in kits) _name(kit.name)};
  final cloudIds = {for (final kit in kits) kit.id};
  final emptyKits = {
    for (final kit in local.pharmacies)
      if (!old.kitIds.contains(kit.id) &&
          !cloudIds.contains(kit.id) &&
          cloudNames.contains(_name(kit.name)) &&
          !local.medicines.any((item) => item.pharmacyId == kit.id))
        kit.id,
  };

  // The account's kits take the place of the first one the phone had.
  final pharmacies = <Pharmacy>[];
  var placed = false;
  for (final kit in local.pharmacies) {
    if (emptyKits.contains(kit.id)) continue;
    if (!old.kitIds.contains(kit.id) && !cloudIds.contains(kit.id)) {
      pharmacies.add(kit);
      continue;
    }
    if (!placed) {
      pharmacies.addAll(kits);
      placed = true;
    }
  }
  if (!placed) pharmacies.insertAll(0, kits);

  final keptReminders = [
    for (final item in local.reminders)
      if (!old.reminderIds.contains(item.id)) item,
  ];
  final remoteReminderIds = {for (final item in reminders) item.id};
  final remoteCourseIds = {for (final item in courses) item.id};
  final usedCourses = {for (final item in keptReminders) ?item.courseId};
  final medicineIds = {for (final item in medicines) item.id};
  final selected = pharmacies.any((kit) => kit.id == local.selectedPharmacyId)
      ? local.selectedPharmacyId
      : pharmacies.firstOrNull?.id ?? local.selectedPharmacyId;
  return local.copyWith(
    pharmacies: pharmacies,
    selectedPharmacyId: selected,
    medicines: [
      for (final item in local.medicines)
        if (!old.medicineIds.contains(item.id) &&
            !emptyKits.contains(item.pharmacyId) &&
            !medicineIds.contains(item.id))
          item,
      ...medicines,
    ],
    reminders: [
      for (final item in keptReminders)
        if (!remoteReminderIds.contains(item.id)) item,
      ...reminders,
    ],
    courses: [
      for (final item in local.courses)
        if (!remoteCourseIds.contains(item.id) &&
            (!old.courseIds.contains(item.id) || usedCourses.contains(item.id)))
          item,
      ...courses,
    ],
    intakeRecords: [
      for (final item in local.intakeRecords)
        if (!old.reminderIds.contains(item.reminderId) &&
            !remoteReminderIds.contains(item.reminderId))
          item,
      ...intake,
    ],
    treatmentShoppingIds: {
      for (final id in local.treatmentShoppingIds)
        if (!old.tracks(id)) id,
      for (final id in (document['treatmentShoppingIds'] as List? ?? const []))
        id as String,
    }.toList(),
  );
}

/// Three-way merge of the account's document after both this phone and
/// another device changed it since [base] (the last version this phone
/// saved or loaded). An item changed on one side takes that side; changed
/// on both — [remote] wins; deleted on either side — deleted; new on
/// either side — kept. Kits keep the order of [remote], new ones of this
/// phone go after them.
CloudDocument mergeCloud(
  CloudDocument? base,
  CloudDocument local,
  CloudDocument remote,
) {
  final result = <String, Object?>{'format': cloudDocumentFormat};
  for (final collection in _collections) {
    final key = _keyOf(collection);
    final merged = mergeById<Map<String, Object?>>(
      jsonItems(base?[collection]),
      jsonItems(local[collection]),
      jsonItems(remote[collection]),
      key,
      (a, b) => jsonEncode(a) == jsonEncode(b),
    );
    if (collection != 'pharmacies') {
      merged.sort((a, b) => key(a).compareTo(key(b)));
    }
    result[collection] = merged;
  }
  result['treatmentShoppingIds'] = mergeById<String>(
    _strings(base?['treatmentShoppingIds']),
    _strings(local['treatmentShoppingIds']),
    _strings(remote['treatmentShoppingIds']),
    (id) => id,
    (a, b) => a == b,
  )..sort();
  return plainJson(result);
}

/// Marks [kitIds] as the account's kits («Сохранить N аптечки»).
AppState adoptKits(AppState state, Set<String> kitIds, String accountId) =>
    state.copyWith(
      pharmacies: [
        for (final kit in state.pharmacies)
          kitIds.contains(kit.id) ? kit.withOwner(accountId) : kit,
      ],
    );

/// The phone's kits not yet in the account, for «Аптечки на этом телефоне».
List<Pharmacy> kitsOnlyOnPhone(AppState state, String accountId) => [
  for (final kit in state.pharmacies)
    if (kit.ownerAccountId != accountId && kit.canEdit && !kit.isShared) kit,
];

/// After signing out: the account's kits leave the phone (they come back
/// after signing in), the phone's own kits stay.
AppState withoutCloudPart(AppState state, String accountId) =>
    withCloudPart(state, emptyCloudDocument(), accountId);

/// After deleting the account: its kits stay on the phone as the phone's
/// own, the cloud copy is gone.
AppState releaseKits(AppState state, String accountId) => state.copyWith(
  pharmacies: [
    for (final kit in state.pharmacies)
      kit.ownerAccountId == accountId
          ? Pharmacy.fromJson({...kit.toJson(), 'ownerAccountId': null})
          : kit,
  ],
);

/// What of [state] belongs to the account [accountId].
class _CloudSelection {
  _CloudSelection(AppState state, String accountId) {
    kits = [
      for (final kit in state.pharmacies)
        if (kit.ownerAccountId == accountId && !kit.inSharedCloud) kit,
    ];
    kitIds = {for (final kit in kits) kit.id};
    medicines = [
      for (final item in state.medicines)
        if (kitIds.contains(item.pharmacyId)) item,
    ];
    medicineIds = {for (final item in medicines) item.id};
    final sharedIds = {
      for (final kit in state.pharmacies)
        if (kit.inSharedCloud) kit.id,
    };
    _elsewhere = {
      for (final item in state.medicines)
        if (!kitIds.contains(item.pharmacyId) &&
            !sharedIds.contains(item.pharmacyId))
          item.id,
    };
    reminders = [
      for (final item in state.reminders)
        if (tracks(item.medicineId)) item,
    ];
    reminderIds = {for (final item in reminders) item.id};
    courseIds = {for (final item in reminders) ?item.courseId};
    courses = [
      for (final item in state.courses)
        if (courseIds.contains(item.id)) item,
    ];
    intakeRecords = [
      for (final item in state.intakeRecords)
        if (reminderIds.contains(item.reminderId)) item,
    ];
  }

  /// Packages of the kits that stay only on this phone.
  late final Set<String> _elsewhere;

  /// The account keeps the courses and marks of the package [medicineId]:
  /// it is in the account's kit, in a shared one, or in a shared kit this
  /// phone has not loaded yet (the marks arrive first on a new phone).
  bool tracks(String medicineId) => !_elsewhere.contains(medicineId);

  late final List<Pharmacy> kits;
  late final Set<String> kitIds;
  late final List<Medicine> medicines;
  late final Set<String> medicineIds;
  late final List<MedicationReminder> reminders;
  late final Set<String> reminderIds;
  late final Set<String> courseIds;
  late final List<TreatmentCourse> courses;
  late final List<IntakeRecord> intakeRecords;
}

/// Three-way merge of two lists by [key], see [mergeCloud]; [resolve] joins
/// an item changed on both sides.
List<T> mergeById<T>(
  List<T> base,
  List<T> local,
  List<T> remote,
  String Function(T) key,
  bool Function(T, T) same, {
  T Function(T base, T mine, T theirs)? resolve,
}) {
  final b = {for (final item in base) key(item): item};
  final l = {for (final item in local) key(item): item};
  final r = {for (final item in remote) key(item): item};
  final result = <T>[];
  for (final k in {...r.keys, ...l.keys}) {
    final inBase = b[k];
    final mine = l[k];
    final theirs = r[k];
    if (inBase == null) {
      // New on one side (or on both with the same key: the saved one).
      result.add(theirs ?? mine!);
    } else if (mine == null || theirs == null) {
      // Deleted on one side: stays deleted.
      continue;
    } else if (same(mine, inBase)) {
      result.add(theirs);
    } else if (same(theirs, inBase)) {
      result.add(mine);
    } else {
      // Changed on both sides: the version saved first wins.
      result.add(resolve?.call(inBase, mine, theirs) ?? theirs);
    }
  }
  return result;
}

List<Map<String, Object?>> jsonItems(Object? value) => [
  for (final item in (value as List? ?? const []))
    Map<String, Object?>.from(item as Map),
];

List<String> _strings(Object? value) => [
  for (final item in (value as List? ?? const [])) item as String,
];

/// JSON-only values (as the server returns them), so documents compare.
CloudDocument plainJson(Map<String, Object?> value) =>
    Map<String, Object?>.from(jsonDecode(jsonEncode(value)) as Map);

String _name(String value) => value.trim().toLowerCase();
