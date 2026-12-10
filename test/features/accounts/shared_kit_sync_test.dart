import 'package:aptechka/features/accounts/domain/cloud_sync.dart';
import 'package:aptechka/features/accounts/domain/shared_kit.dart';
import 'package:aptechka/features/accounts/domain/shared_kit_labels.dart';
import 'package:aptechka/features/accounts/domain/shared_kit_sync.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/demo_state.dart';
import '../../support/fake_account_server.dart';

const kitId = 'aaaaaaaa-0000-4000-8000-000000000001';

SharedKitSnapshot snapshot(
  SharedKitDocument data, {
  String role = 'owner',
  List<Map<String, Object?>> members = const [],
  List<Map<String, Object?>> changes = const [],
}) => SharedKitSnapshot.fromServer(
  sharedKit(
    id: kitId,
    role: role,
    owner: role == 'owner' ? 'a1' : 'olga',
    ownerName: 'Ольга',
    data: data,
    members: members,
    changes: changes,
  ),
);

/// «Дом» of the demo data shared by the account `a1`.
AppState sharedHome() {
  final state = rekeyKit(demoAppState(), 'home', kitId);
  return withSharedKit(
    state,
    snapshot(sharedKitPart(state, kitId)!),
    sharedKitPart(state, kitId)!,
  );
}

SharedKitDocument edited(
  AppState state,
  String medicineId,
  Medicine Function(Medicine) edit,
) => sharedKitPart(
  state.copyWith(
    medicines: [
      for (final item in state.medicines)
        item.id == medicineId ? edit(item) : item,
    ],
  ),
  kitId,
)!;

Medicine packageOf(SharedKitDocument document, String id) =>
    jsonItems(document['medicines'])
        .map(Medicine.fromJson)
        .firstWhere((item) => item.id == id);

KitChange change(
  String kind, {
  String detail = '',
  String by = 'olga',
  DateTime? at,
}) => KitChange.fromServer({
  'at': (at ?? DateTime(2026, 9, 9, 18, 40)).millisecondsSinceEpoch ~/ 1000,
  'by': {'id': by, 'name': 'Ольга'},
  'kind': kind,
  'medicineId': 'm1',
  'medicine': 'Ибупрофен',
  'detail': detail,
});

void main() {
  final now = DateTime(2026, 9, 10, 12);

  test('a kit gets its own id: packages, reminders and selection follow', () {
    final demo = demoAppState();
    expect(canShareId('home'), isFalse);
    expect(canShareId(kitId), isTrue);
    final state = rekeyKit(demo, 'home', kitId);
    expect(state.selectedPharmacyId, kitId);
    expect(state.medicinesIn(kitId), hasLength(5));
    expect(state.medicinesIn('home'), isEmpty);
    expect(state.reminders.length, demo.reminders.length);
  });

  test('the document has no courses and nothing about the owner', () {
    final document = sharedKitPart(sharedHome(), kitId)!;
    expect(document.keys, {'format', 'pharmacy', 'medicines'});
    expect((document['pharmacy']! as Map).keys, isNot(contains('canEdit')));
    expect(sameSharedKit(document, normalSharedKit(document)), isTrue);
  });

  test(
    'the account document leaves a shared kit out but keeps its reminders',
    () {
      final state = sharedHome();
      final document = cloudPart(state, 'a1');
      expect(document['pharmacies'], isEmpty);
      expect(document['medicines'], isEmpty);
      expect(document['reminders'], hasLength(1));
      // A new phone: the reminders come before the shared kit itself and must
      // not look deleted.
      const empty = AppState(
        pharmacies: [],
        selectedPharmacyId: '',
        medicines: [],
        reminders: [],
        intakeRecords: [],
      );
      final phone = withCloudPart(empty, document, 'a1');
      expect(phone.reminders, hasLength(1));
      expect(sameCloud(cloudPart(phone, 'a1'), document), isTrue);
    },
  );

  test(
    'merge: both write-offs count, other fields take the side that changed',
    () {
      final state = sharedHome();
      final base = sharedKitPart(state, kitId)!;
      final merged = mergeSharedKit(
        base,
        edited(state, 'ibuprofen-demo', (item) => item.copyWith(quantity: 12)),
        edited(
          state,
          'ibuprofen-demo',
          (item) => item.copyWith(quantity: 11, location: 'Холодильник'),
        ),
      );
      final package = packageOf(merged, 'ibuprofen-demo');
      expect(package.quantity, 9); // 14 − 2 − 3
      expect(package.location, 'Холодильник');
      expect(
        sameSharedKit(mergeSharedKit(merged, merged, merged), merged),
        isTrue,
      );
    },
  );

  test('merge: a rename survives the other side marking the kit checked', () {
    final state = sharedHome();
    final base = sharedKitPart(state, kitId)!;
    final renamed = sharedKitPart(
      state.updateKit(state.kitById(kitId)!.copyWith(name: 'Квартира')),
      kitId,
    )!;
    final touched = sharedKitPart(
      state.touchKit(kitId, DateTime(2030)).addPlace(kitId, 'Сейф'),
      kitId,
    )!;
    final kit = mergeSharedKit(base, renamed, touched)['pharmacy']! as Map;
    expect(kit['name'], 'Квартира');
    expect(kit['checkedAt'], DateTime(2030).toIso8601String());
    expect(kit['places'], contains('Сейф'));
  });

  test('a package another person removed leaves with its reminder', () {
    final state = sharedHome();
    final document = sharedKitPart(
      state.removePackages({'loratadine-demo'}, now),
      kitId,
    )!;
    final next = withSharedKit(state, snapshot(document), document);
    expect(next.medicinesIn(kitId), hasLength(4));
    expect(next.reminders, isEmpty);
    expect(next.pharmacies.first.id, kitId);
  });

  test('view only and someone else\'s name come from the server', () {
    final document = sharedKitPart(sharedHome(), kitId)!;
    final state = withSharedKit(
      demoAppState(),
      snapshot(document, role: 'view'),
      document,
    );
    final kit = state.kitById(kitId)!;
    expect(kit.accessLabel, 'Только просмотр · владелец Ольга');
    expect(kit.inSharedCloud, isTrue);
    // The person's own «Дом» is not replaced by a namesake.
    expect(state.kitById('home'), isNotNull);
  });

  test('an old file does not undo what others did in a shared kit', () {
    final backup = sharedHome();
    final current = backup.removePackages({'saline-demo'}, now);
    final restored = restoredBeside(current, backup);
    expect(restored.medicinesIn(kitId), hasLength(4));
    // Not shared any more: the own kit returns as a private one.
    const empty = AppState(
      pharmacies: [],
      selectedPharmacyId: '',
      medicines: [],
      reminders: [],
      intakeRecords: [],
    );
    final alone = restoredBeside(empty, backup);
    expect(alone.kitById(kitId)!.isShared, isFalse);
    expect(alone.medicinesIn(kitId), hasLength(5));
  });

  test('texts of changes do not guess the gender', () {
    final wroteOff = change(
      'stock',
      detail: '{"from":10,"to":8,"unit":"таблетки"}',
    );
    expect(changeTitle(wroteOff), 'Ибупрофен: −2 таблетки');
    expect(changeSubtitle(wroteOff, 'a1', now), 'Ольга · вчера в 18:40');
    expect(changeSubtitle(wroteOff, 'olga', now), 'Вы · вчера в 18:40');
    expect(
      changeTitle(change('moved', detail: 'Холодильник')),
      'Перенесено в «Холодильник»: Ибупрофен',
    );
    expect(
      changeTitle(change('stock', detail: '{"level":"half"}')),
      'Обновлён остаток: Ибупрофен',
    );
    expect(changeTime(DateTime(2026, 9, 3), now), 'неделю назад');
  });

  test('menu and invitation labels', () {
    final document = sharedKitPart(sharedHome(), kitId)!;
    final kit = sharedHome().kitById(kitId)!;
    Map<String, Object?> member(String name) => {
      'id': name,
      'name': name,
      'role': 'edit',
      'added': 4,
    };
    expect(accessSummary(kit, snapshot(document)), 'Только вы');
    expect(
      accessSummary(
        kit,
        snapshot(document, members: [member('Ольга'), member('Сергей')]),
      ),
      'Вы, Ольга и Сергей',
    );
    expect(
      personSubtitle(KitPerson.fromServer(member('Ольга'))),
      'Может изменять · добавлено 4 лекарства',
    );
    expect(
      inviteSubtitle(
        KitInvite(
          id: 'i',
          role: KitRole.edit,
          expiresAt: now.add(const Duration(days: 7)),
        ),
        now,
      ),
      'Может изменять · ждём ответа, ссылка действует ещё 7 дней',
    );
    expect(
      inviteLink(Uri.parse('https://aptechkin-app.ru/api/'), 'abc'),
      'https://aptechkin-app.ru/invite/#/invite/abc',
    );
  });
}
