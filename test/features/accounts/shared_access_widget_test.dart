import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/application/shared_kits_controller.dart';
import 'package:aptechka/features/accounts/data/session_store.dart';
import 'package:aptechka/features/accounts/domain/shared_kit_sync.dart';
import 'package:aptechka/features/accounts/presentation/shared_access_screen.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/demo_state.dart';
import '../../support/fake_account_server.dart';

const kitId = 'aaaaaaaa-0000-4000-8000-000000000001';

void main() {
  late FakeAccountServer server;
  late List<String> sentLinks;

  setUp(() {
    SharedPreferences.setMockInitialValues(demoPreferences());
    sentLinks = [];
    server = FakeAccountServer()
      ..name = 'Анна'
      ..cloudEnabled = true
      ..cloudOffered = true
      ..consentSigned = true;
  });

  Future<ProviderContainer> openApp(
    WidgetTester tester,
    String location, {
    bool signedIn = true,
    Size size = const Size(390, 1000),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final sessions = MemorySessionStore();
    if (signedIn) {
      server.sessionValid = true;
      await sessions.write(
        const StoredSession(token: 'token-1', csrf: 'csrf-1'),
      );
    }
    final container = ProviderContainer(
      overrides: [
        accountApiProvider.overrideWithValue(
          apiFor(server, sessions: sessions),
        ),
        shareLinkProvider.overrideWithValue((text) async {
          sentLinks.add(text);
          return true;
        }),
      ],
    );
    addTearDown(container.dispose);
    await container.read(appControllerProvider.future);
    appRouter.go(location);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AptechkaApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  /// Closes the app inside the test, so the polling timers stop.
  Future<void> close(WidgetTester tester, ProviderContainer container) async {
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> wait(WidgetTester tester, int seconds) async {
    await tester.pump(Duration(seconds: seconds));
    await tester.pumpAndSettle();
  }

  AppState app(ProviderContainer container) =>
      container.read(appControllerProvider).requireValue;

  /// «Аптечка мамы» of Olga with the demo «Дом» inside.
  Map<String, Object?> olgasKit({String role = 'edit'}) {
    final state = rekeyKit(demoAppState(), 'home', kitId);
    final named = state.updateKit(
      state.kitById(kitId)!.copyWith(name: 'У бабушки'),
    );
    // Packages of another person have their own ids.
    final document = sharedKitPart(
      named.copyWith(
        medicines: [
          for (final item in named.medicines)
            item.copyWith(id: 'olga-${item.id}'),
        ],
      ),
      kitId,
    )!;
    return sharedKit(
      id: kitId,
      role: role,
      owner: 'olga',
      ownerName: 'Ольга',
      data: document,
      members: [
        {'id': 'a1', 'name': 'Анна', 'role': role},
      ],
      changes: [
        {
          'at':
              DateTime.now()
                  .subtract(const Duration(minutes: 1))
                  .millisecondsSinceEpoch ~/
              1000,
          'by': {'id': 'olga', 'name': 'Ольга'},
          'kind': 'stock',
          'medicineId': 'olga-ibuprofen-demo',
          'medicine': 'Ибупрофен',
          'detail': '{"from":16,"to":14,"unit":"таблеток"}',
        },
      ],
    );
  }

  void invitation({String role = 'edit', String status = 'pending'}) {
    server
      ..invitation = {
        'kitId': kitId,
        if (status == 'pending') ...{
          'kitName': 'У бабушки',
          'ownerName': 'Ольга',
        },
        'role': role,
        'status': status,
      }
      ..invitedKit = olgasKit(role: role);
  }

  testWidgets('the owner shares «Дом» by a link; edits go to the shared kit', (
    tester,
  ) async {
    final container = await openApp(tester, AppRoutes.kitAccess('home'));
    expect(find.text('Аптечка «Дом»'), findsOneWidget);
    await tapText(tester, 'Пригласить');
    expect(find.text('Пригласить в «Дом»'), findsOneWidget);
    await tapText(tester, 'Отправить приглашение');

    expect(sentLinks, ['http://127.0.0.1:5180/invite/#/invite/token-invite']);
    expect(find.text('Приглашение по ссылке'), findsOneWidget);
    final kit = app(container).pharmacies.firstWhere((k) => k.name == 'Дом');
    expect(kit.id, isNot('home'));
    expect(kit.accessLabel, 'Общая · вы владелец');
    expect(server.kits.keys, [kit.id]);
    expect(app(container).medicinesIn(kit.id), hasLength(5));
    expect(app(container).reminders, hasLength(1));

    await container
        .read(appControllerProvider.notifier)
        .setQuantity('ibuprofen-demo', 3);
    await wait(tester, 3);
    expect(server.kitSaves, 1);
    // Nothing more to say: no endless saving.
    await wait(tester, 35);
    expect(server.kitSaves, 1);

    await tapText(tester, 'Приглашение по ссылке');
    await tapText(tester, 'Отозвать приглашение');
    expect(find.text('Приглашение по ссылке'), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, container);
  });

  testWidgets('the owner changes the rights and closes the access', (
    tester,
  ) async {
    final container = await openApp(tester, AppRoutes.kitAccess('home'));
    await tapText(tester, 'Пригласить');
    await tapText(tester, 'Отправить приглашение');
    final members = server.kits.values.single['members']! as List;
    members.add(<String, Object?>{
      'id': 'olga',
      'name': 'Ольга',
      'role': 'edit',
      'added': 4,
    });
    await wait(tester, 31);
    expect(find.text('Может изменять · добавлено 4 лекарства'), findsOneWidget);
    await tapText(tester, 'Ольга');
    await tapText(tester, 'Только просмотр');
    expect((members.single as Map)['role'], 'view');
    await tapText(tester, 'Закрыть доступ');
    expect(members, isEmpty);
    expect(find.text('Ольга'), findsNothing);
    await wait(tester, 5);
    await close(tester, container);
  });

  testWidgets('an invitation is accepted and the kit opens', (tester) async {
    invitation();
    final container = await openApp(
      tester,
      AppRoutes.invitation('token-invite'),
    );
    expect(
      find.text('Ольга приглашает вас в аптечку «У бабушки»'),
      findsOneWidget,
    );
    await tapText(tester, 'Принять');
    expect(
      appRouter.routeInformationProvider.value.uri.path,
      AppRoutes.inventory,
    );
    expect(app(container).selectedPharmacyId, kitId);
    expect(find.textContaining('Последнее изменение — Ольга'), findsOneWidget);
    expect(find.text('Ольга: −2 таблетки сегодня'), findsOneWidget);
    // The person's own kits are untouched.
    expect(app(container).medicinesIn('home'), hasLength(5));
    await wait(tester, 5);
    await close(tester, container);
  });

  testWidgets('without an account: sign in, sign the consent, come back', (
    tester,
  ) async {
    invitation();
    server
      ..cloudEnabled = false
      ..consentSigned = false;
    final container = await openApp(
      tester,
      AppRoutes.invitation('token-invite'),
      signedIn: false,
      size: const Size(390, 1400),
    );
    await tapText(tester, 'Войти и принять');
    await tester.enterText(
      find.byType(TextFormField).last,
      'anna@example.test',
    );
    await tapText(tester, 'Получить код');
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tapText(tester, 'Войти');
    await tapText(tester, 'Подписать кодом из письма');
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tapText(tester, 'Подписать');
    expect(
      appRouter.routeInformationProvider.value.uri.path,
      AppRoutes.invitation('token-invite'),
    );
    expect(find.text('Принять'), findsOneWidget);
    await wait(tester, 61);
    await close(tester, container);
  });

  testWidgets('declined and old links say so', (tester) async {
    invitation();
    final container = await openApp(
      tester,
      AppRoutes.invitation('token-invite'),
    );
    await tapText(tester, 'Отказаться');
    expect(server.invitation!['status'], 'declined');
    await wait(tester, 5);
    invitation(status: 'expired');
    appRouter.go(AppRoutes.invitation('other'));
    await tester.pumpAndSettle();
    expect(find.text('Ссылка устарела'), findsOneWidget);
    await close(tester, container);
  });

  testWidgets('view only: no edits; a closed access takes the kit away', (
    tester,
  ) async {
    server.kits[kitId] = olgasKit(role: 'view');
    final container = await openApp(tester, AppRoutes.kits);
    await container.read(appControllerProvider.notifier).selectPharmacy(kitId);
    appRouter.go(AppRoutes.inventory);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Только просмотр — изменять может Ольга'),
      findsOneWidget,
    );
    await container
        .read(appControllerProvider.notifier)
        .setQuantity('olga-ibuprofen-demo', 1);
    await wait(tester, 3);
    expect(server.kitSaves, 0);

    server.kits.clear();
    await wait(tester, 31);
    expect(find.text('Доступ к аптечке закрыт'), findsOneWidget);
    expect(app(container).kitById(kitId), isNull);
    await tapText(tester, 'Понятно');
    expect(find.text('Доступ к аптечке закрыт'), findsNothing);
    expect(container.read(sharedKitsProvider).closed, isEmpty);
    await close(tester, container);
  });

  testWidgets('offline: the line, the toast, then the change is sent', (
    tester,
  ) async {
    server.kits[kitId] = olgasKit();
    final container = await openApp(tester, AppRoutes.kits);
    await container.read(appControllerProvider.notifier).selectPharmacy(kitId);
    appRouter.go(AppRoutes.inventory);
    await tester.pumpAndSettle();
    server.online = false;
    await container
        .read(appControllerProvider.notifier)
        .setQuantity('olga-ibuprofen-demo', 10);
    await wait(tester, 3);
    expect(
      find.textContaining('Нет сети · показываем данные на'),
      findsOneWidget,
    );
    expect(
      find.text('Сохранено. Отправим участникам, когда появится связь'),
      findsOneWidget,
    );
    // Meanwhile Olga wrote off 4 more.
    final kit = server.kits[kitId]!;
    final data = kit['data']! as Map;
    for (final item in data['medicines']! as List) {
      if ((item as Map)['id'] == 'olga-ibuprofen-demo') item['quantity'] = 10;
    }
    kit['revision'] = 2;
    server.online = true;
    await wait(tester, 31);
    expect(find.textContaining('Нет сети'), findsNothing);
    expect(
      app(container).medicines
          .firstWhere((item) => item.id == 'olga-ibuprofen-demo')
          .quantity,
      6, // 14 − 4 here − 4 there
    );
    expect(server.kitSaves, 1);
    await close(tester, container);
  });

  testWidgets('leaving waits for «Отменить», then reaches the server', (
    tester,
  ) async {
    server.kits[kitId] = olgasKit();
    final container = await openApp(tester, AppRoutes.kits);
    await container.read(appControllerProvider.notifier).selectPharmacy(kitId);
    Future<void> leave() async {
      appRouter.go(AppRoutes.inventory);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Меню аптечки'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Выйти из аптечки');
      await tapText(tester, 'Выйти');
    }

    await leave();
    expect(app(container).kitById(kitId), isNull);
    await tapText(tester, 'Отменить');
    await wait(tester, 45);
    expect(server.kits, isNotEmpty);
    expect(app(container).kitById(kitId), isNotNull);

    await container.read(appControllerProvider.notifier).selectPharmacy(kitId);
    await leave();
    // The timers run on the fake clock, DateTime.now() on the real one.
    final state = container.read(sharedKitsProvider);
    expect(state.leaving.keys, [kitId]);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 10)),
    );
    await wait(tester, 45);
    expect(server.kits, isEmpty);
    expect(app(container).kitById(kitId), isNull);
    // Left by the person: no «Доступ закрыт».
    expect(container.read(sharedKitsProvider).closed, isEmpty);
    await close(tester, container);
  });

  for (final (size, scale) in [
    (const Size(320, 640), 1.3),
    (const Size(390, 844), 1.0),
  ]) {
    testWidgets('the screens fit $size at text scale $scale', (tester) async {
      invitation();
      final container = await openApp(
        tester,
        AppRoutes.invitation('token-invite'),
        size: size,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      await tapText(tester, 'Принять');
      appRouter.push(AppRoutes.kitAccess(kitId));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Ибупрофен: −2 таблетки'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      // Only the owner invites.
      expect(find.text('Пригласить'), findsNothing);
      expect(tester.takeException(), isNull);
      await wait(tester, 5);
      await close(tester, container);
    });
  }
}
