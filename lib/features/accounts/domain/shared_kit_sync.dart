import 'dart:convert';

import 'package:aptechka/features/accounts/domain/cloud_sync.dart';
import 'package:aptechka/features/accounts/domain/shared_kit.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';

/// A shared kit's own document: `{"format", "pharmacy", "medicines"}`. Who
/// owns it and what one may do comes from the server, not from here;
/// courses and reminders never do.
typedef SharedKitDocument = Map<String, Object?>;

const _kitFields = ['id', 'name', 'icon', 'checkedAt', 'createdAt', 'places'];

/// The first kit of every phone is `home`; the server takes only UUIDs, so
/// such a kit is given one ([rekeyKit]) before it is shared.
bool canShareId(String id) =>
    RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$')
        .hasMatch(id);

/// [state] with the kit [from] called [to]; packages keep their ids, so
/// courses and reminders stay attached.
AppState rekeyKit(AppState state, String from, String to) => state.copyWith(
  pharmacies: [
    for (final kit in state.pharmacies)
      kit.id == from ? Pharmacy.fromJson({...kit.toJson(), 'id': to}) : kit,
  ],
  medicines: [
    for (final item in state.medicines)
      item.pharmacyId == from ? item.copyWith(pharmacyId: to) : item,
  ],
  selectedPharmacyId: state.selectedPharmacyId == from
      ? to
      : state.selectedPharmacyId,
  settings: state.settings.defaultPharmacyId == from
      ? state.settings.copyWith(defaultPharmacyId: to)
      : state.settings,
);

/// The kit [kitId] of [state] as its document; `null` — no such kit.
SharedKitDocument? sharedKitPart(AppState state, String kitId) {
  final kit = state.kitById(kitId);
  if (kit == null) return null;
  return _document(
    kit,
    state.medicines.where((item) => item.pharmacyId == kitId),
  );
}

SharedKitDocument _document(Pharmacy kit, Iterable<Medicine> medicines) {
  final json = kit.toJson();
  final sorted = medicines.toList()..sort((a, b) => a.id.compareTo(b.id));
  return plainJson({
    'format': cloudDocumentFormat,
    'pharmacy': {for (final field in _kitFields) field: json[field]},
    'medicines': [for (final item in sorted) item.toJson()],
  });
}

/// [document] as this version of the app writes it, so two copies compare
/// by [sameSharedKit] whichever version saved them.
SharedKitDocument normalSharedKit(SharedKitDocument document) => _document(
  Pharmacy.fromJson(Map<String, Object?>.from(document['pharmacy']! as Map)),
  jsonItems(document['medicines']).map(Medicine.fromJson),
);

bool sameSharedKit(SharedKitDocument a, SharedKitDocument b) =>
    jsonEncode(a) == jsonEncode(b);

/// Three-way merge after both this phone and another person changed the
/// kit since [base]. New and deleted packages as in [mergeCloud]; of one
/// package changed on both sides every field takes the side that changed
/// it (both — [remote]), and the remainder counts both write-offs.
SharedKitDocument mergeSharedKit(
  SharedKitDocument base,
  SharedKitDocument local,
  SharedKitDocument remote,
) {
  Map<String, Object?> kit(SharedKitDocument document) =>
      Map<String, Object?>.from(document['pharmacy']! as Map);
  final kits = (kit(base), kit(local), kit(remote));
  final pharmacy = _mergeFields(kits.$1, kits.$2, kits.$3);
  pharmacy['checkedAt'] = _later(kits.$2['checkedAt'], kits.$3['checkedAt']);
  List<String> places(Map<String, Object?> value) =>
      (value['places'] as List? ?? const []).cast<String>();
  if (_same(places(kits.$3), places(kits.$1))) {
    // Only this phone changed or reordered the places.
    pharmacy['places'] = places(kits.$2);
  } else {
    pharmacy['places'] = mergeById<String>(
      places(kits.$1),
      places(kits.$2),
      places(kits.$3),
      (place) => place,
      (a, b) => a == b,
    );
  }
  return normalSharedKit({
    'pharmacy': pharmacy,
    'medicines': mergeById<Map<String, Object?>>(
      jsonItems(base['medicines']),
      jsonItems(local['medicines']),
      jsonItems(remote['medicines']),
      (item) => item['id']! as String,
      _same,
      resolve: (base, mine, theirs) {
        final merged = _mergeFields(base, mine, theirs);
        final (was, left, right) = (
          base['quantity'],
          mine['quantity'],
          theirs['quantity'],
        );
        if (was is int && left is int && right is int && left != was) {
          final both = right + left - was;
          merged['quantity'] = both < 0 ? 0 : both;
        }
        for (final date in const ['updatedAt', 'stockUpdatedAt']) {
          merged[date] = _later(mine[date], theirs[date]);
        }
        // The photo and its date change together.
        final photo = _same(mine['photoId'], base['photoId']) ? theirs : mine;
        final source = _same(theirs['photoId'], base['photoId'])
            ? photo
            : theirs;
        merged['photoId'] = source['photoId'];
        merged['photoAt'] = source['photoAt'];
        return merged;
      },
    ),
  });
}

bool _same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

Object? _later(Object? a, Object? b) {
  final first = DateTime.tryParse(a as String? ?? '');
  final second = DateTime.tryParse(b as String? ?? '');
  if (first == null) return b;
  return second == null || first.isAfter(second) ? a : b;
}

Map<String, Object?> _mergeFields(
  Map<String, Object?> base,
  Map<String, Object?> mine,
  Map<String, Object?> theirs,
) => {
  for (final key in {...theirs.keys, ...mine.keys})
    key: _same(theirs[key], base[key]) ? mine[key] : theirs[key],
};

/// [state] with the shared kit as in [document], seen by [accountId] with
/// the rights of [kit]. The kit keeps its place in the list, a new one goes
/// last. Packages another person removed leave with their reminders, as if
/// removed here.
AppState withSharedKit(
  AppState state,
  SharedKitSnapshot kit,
  SharedKitDocument document,
) {
  final own = kit.role == KitRole.owner;
  final pharmacy = Pharmacy.fromJson({
    ...Map<String, Object?>.from(document['pharmacy']! as Map),
    'ownerLabel': own ? 'Вы' : personName(kit.owner),
    'ownerAccountId': kit.owner.id,
    'isShared': true,
    'canEdit': kit.role.canEdit,
  });
  final medicines = jsonItems(document['medicines'])
      .map(Medicine.fromJson)
      .toList();
  final ids = {for (final item in medicines) item.id};
  final removed = {
    for (final item in state.medicines)
      if (item.pharmacyId == kit.id && !ids.contains(item.id)) item.id,
  };
  var next = removed.isEmpty
      ? state
      : state.removePackages(removed, DateTime.now());
  final known = next.kitById(kit.id) != null;
  // The empty «Дом» of the first launch gives way to a kit of the account
  // with the same name, as in [withCloudPart].
  final empty = known || !own
      ? null
      : next.pharmacies
            .where(
              (item) =>
                  !item.isShared &&
                  item.ownerAccountId == null &&
                  item.name.trim().toLowerCase() ==
                      pharmacy.name.trim().toLowerCase() &&
                  next.medicinesIn(item.id).isEmpty,
            )
            .firstOrNull;
  next = next.copyWith(
    pharmacies: [
      for (final item in next.pharmacies)
        if (item.id == kit.id || item.id == empty?.id) pharmacy else item,
      if (!known && empty == null) pharmacy,
    ],
    medicines: [
      for (final item in next.medicines)
        if (item.pharmacyId != kit.id && !ids.contains(item.id)) item,
      ...medicines,
    ],
  );
  final selected = next.selectedPharmacyId;
  return next.kitById(selected) == null
      ? next.copyWith(selectedPharmacyId: kit.id)
      : next;
}

/// A shared kit that becomes the phone's own again: the account was
/// deleted or the consent revoked.
AppState releaseSharedKit(AppState state, String kitId) => state.copyWith(
  pharmacies: [
    for (final kit in state.pharmacies)
      kit.id == kitId
          ? Pharmacy.fromJson({
              ...kit.toJson(),
              'ownerLabel': 'Вы',
              'ownerAccountId': null,
              'isShared': false,
              'canEdit': true,
            })
          : kit,
  ],
);

/// «Восстановить из файла»: the kits shared in [current] stay as they are
/// now — an old file must not undo what the other people did. A shared kit
/// that is only in the file comes back as a private one if it was the
/// person's own, and is left out if it was someone else's.
AppState restoredBeside(AppState current, AppState backup) {
  final live = current.pharmacies.where((kit) => kit.inSharedCloud).toList();
  final liveIds = {for (final kit in live) kit.id};
  var result = backup;
  for (final kit in backup.pharmacies.where((kit) => kit.inSharedCloud)) {
    if (liveIds.contains(kit.id) || !kit.isOwn) continue;
    result = releaseSharedKit(result, kit.id);
  }
  final kept = [
    for (final kit in result.pharmacies)
      if (!kit.inSharedCloud) kit,
  ];
  final keptIds = {for (final kit in kept) kit.id};
  final liveMedicines = [
    for (final item in current.medicines)
      if (liveIds.contains(item.pharmacyId)) item,
  ];
  final medicineIds = {for (final item in liveMedicines) item.id};
  final pharmacies = [...kept, ...live];
  result = result.copyWith(
    pharmacies: pharmacies,
    medicines: [
      for (final item in result.medicines)
        if (keptIds.contains(item.pharmacyId) && !medicineIds.contains(item.id))
          item,
      ...liveMedicines,
    ],
  );
  return result.kitById(result.selectedPharmacyId) != null
      ? result
      : result.copyWith(selectedPharmacyId: pharmacies.firstOrNull?.id ?? '');
}

/// The name of a person in a shared kit.
String personName(KitPerson person) => person.name ?? 'Бывший участник';
