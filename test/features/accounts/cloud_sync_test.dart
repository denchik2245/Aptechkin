import 'package:aptechka/features/accounts/domain/cloud_sync.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:aptechka/features/reminders/domain/medication_reminder.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/demo_state.dart';

const account = 'acc-1';

/// The demo state with an intake mark, «Дом» saved to the account.
AppState savedHome() {
  final demo = demoAppState();
  return adoptKits(
    demo.copyWith(
      intakeRecords: [
        IntakeRecord(
          reminderId: 'reminder-loratadine',
          occurredAt: DateTime(2026, 9, 10, 9),
          status: IntakeStatus.taken,
        ),
      ],
      treatmentShoppingIds: ['loratadine-demo', 'mother-demo'],
    ),
    {'home'},
    account,
  );
}

/// A phone after the first launch: an empty «Дом» of its own.
AppState freshPhone() => const AppState(
  pharmacies: [
    Pharmacy(
      id: 'phone-home',
      name: 'Дом',
      ownerLabel: 'Вы',
      isShared: false,
      canEdit: true,
    ),
  ],
  selectedPharmacyId: 'phone-home',
  medicines: [],
  reminders: [],
  intakeRecords: [],
);

List<String> ids(CloudDocument document, String collection) => [
  for (final item in document[collection]! as List)
    ((item as Map)['id'] ?? item['reminderId']) as String,
];

void main() {
  test('the account part: its kits, their packages, reminders and history', () {
    expect(ids(cloudPart(demoAppState(), account), 'pharmacies'), isEmpty);
    final document = cloudPart(savedHome(), account);
    expect(ids(document, 'pharmacies'), ['home']);
    expect(ids(document, 'medicines'), hasLength(5));
    expect(ids(document, 'medicines'), isNot(contains('mother-demo')));
    expect(ids(document, 'reminders'), ['reminder-loratadine']);
    expect(ids(document, 'intakeRecords'), ['reminder-loratadine']);
    // Shopping marks only for the account's packages.
    expect(document['treatmentShoppingIds'], ['loratadine-demo']);
  });

  test('a second phone gets the kits without a second empty «Дом»', () {
    final document = cloudPart(savedHome(), account);
    final phone = withCloudPart(freshPhone(), document, account);
    expect(phone.pharmacies.map((kit) => kit.id), ['home']);
    expect(phone.selectedPharmacyId, 'home');
    expect(phone.medicines, hasLength(5));
    expect(phone.intakeRecords, hasLength(1));
    expect(sameCloud(cloudPart(phone, account), document), isTrue);
  });

  test('the phone keeps its own kits next to the account ones', () {
    final document = cloudPart(savedHome(), account);
    final local = demoAppState().copyWith(
      pharmacies: [
        const Pharmacy(
          id: 'car',
          name: 'Машина',
          ownerLabel: 'Вы',
          isShared: false,
          canEdit: true,
        ),
      ],
      medicines: [],
      reminders: [],
    );
    final merged = withCloudPart(local, document, account);
    expect(merged.pharmacies.map((kit) => kit.id), ['home', 'car']);
    expect(
      kitsOnlyOnPhone(merged, account).map((kit) => kit.id),
      ['car'],
    );
  });

  test('signing out takes the account kits off the phone; deleting keeps them', () {
    final state = savedHome();
    final out = withoutCloudPart(state, account);
    expect(out.pharmacies.map((kit) => kit.id), ['mother']);
    expect(out.medicines.map((item) => item.id), ['mother-demo']);
    expect(out.reminders, isEmpty);
    expect(out.intakeRecords, isEmpty);
    expect(out.treatmentShoppingIds, ['mother-demo']);

    final released = releaseKits(state, account);
    expect(released.pharmacies.first.ownerAccountId, isNull);
    expect(cloudPart(released, account)['pharmacies'], isEmpty);
  });

  test('merge: changes from both devices meet, deletions stay deleted', () {
    final state = savedHome();
    final base = cloudPart(state, account);
    // This phone: fewer ibuprofen tablets, a new package.
    final local = cloudPart(
      state.copyWith(
        medicines: [
          for (final item in state.medicines)
            item.id == 'ibuprofen-demo' ? item.copyWith(quantity: 3) : item,
          state.medicines.first.copyWith(id: 'new-on-phone'),
        ],
      ),
      account,
    );
    // The other device: saline removed, drops changed.
    final remote = cloudPart(
      state.copyWith(
        medicines: [
          for (final item in state.medicines)
            if (item.id != 'saline-demo')
              item.id == 'drops-demo' ? item.copyWith(quantity: 1) : item,
        ],
      ),
      account,
    );
    final merged = mergeCloud(base, local, remote);
    final medicines = {
      for (final item in merged['medicines']! as List)
        (item as Map)['id']: item['quantity'],
    };
    expect(medicines.containsKey('saline-demo'), isFalse);
    expect(medicines['ibuprofen-demo'], 3);
    expect(medicines['drops-demo'], 1);
    expect(medicines.containsKey('new-on-phone'), isTrue);
    // Merging again changes nothing.
    expect(sameCloud(mergeCloud(merged, merged, merged), merged), isTrue);
  });

  test('merge: the same package changed on both devices — the saved one wins', () {
    final state = savedHome();
    final base = cloudPart(state, account);
    AppState withIbuprofen(int quantity) => state.copyWith(
      medicines: [
        for (final item in state.medicines)
          item.id == 'ibuprofen-demo' ? item.copyWith(quantity: quantity) : item,
      ],
    );
    final merged = mergeCloud(
      base,
      cloudPart(withIbuprofen(1), account),
      cloudPart(withIbuprofen(7), account),
    );
    final ibuprofen = (merged['medicines']! as List).cast<Map>().firstWhere(
      (item) => item['id'] == 'ibuprofen-demo',
    );
    expect(ibuprofen['quantity'], 7);
  });
}
