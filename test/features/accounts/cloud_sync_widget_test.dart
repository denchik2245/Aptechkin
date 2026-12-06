import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/application/cloud_sync_controller.dart';
import 'package:aptechka/features/accounts/domain/cloud_sync.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/demo_state.dart';
import '../../support/fake_account_server.dart';

void main() {
  late FakeAccountServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues(demoPreferences());
    server = FakeAccountServer()
      ..name = 'Анна'
      ..cloudEnabled = true;
  });

  Future<ProviderContainer> openApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(
      overrides: [accountApiProvider.overrideWithValue(apiFor(server))],
    );
    addTearDown(container.dispose);
    await container.read(appControllerProvider.future);
    appRouter.go(AppRoutes.settings);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AptechkaApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    await tapText(tester, 'Войти в аккаунт');
    await tapText(tester, 'Войти по почте');
    await tester.enterText(find.byType(TextFormField).last, 'anna@example.test');
    await tapText(tester, 'Получить код');
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tapText(tester, 'Войти');
  }

  /// Past the sync delay and the toast.
  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  List<String> cloudKits() => [
    for (final kit in (server.data?['pharmacies'] as List? ?? const []))
      (kit as Map)['name'] as String,
  ];

  testWidgets('the operator saves «Дом», edits reach the cloud, sign-out '
      'takes the kits off the phone and sign-in brings them back', (
    tester,
  ) async {
    final container = await openApp(tester);
    await signIn(tester);

    // «Сохранить аптечки в аккаунт»: the shared kit of mother is not offered.
    expect(find.text('Сохранить аптечки с этого телефона?'), findsOneWidget);
    expect(find.text('Вы вошли как Анна. Отметьте, что сохранить в облаке.'),
        findsOneWidget);
    expect(find.text('Аптечка мамы'), findsNothing);
    expect(find.text('5 лекарств'), findsOneWidget);
    await tapText(tester, 'Сохранить 1 аптечку');
    expect(find.text('Аптечки сохранены в облаке'), findsOneWidget);
    expect(cloudKits(), ['Дом']);
    expect(find.textContaining('Всё сохранено в облаке · сегодня в'),
        findsOneWidget);
    await wait(tester);

    // An edit goes out a moment later.
    await container
        .read(appControllerProvider.notifier)
        .setQuantity('ibuprofen-demo', 3);
    await wait(tester);
    expect(server.saves, 2);
    final ibuprofen = (server.data!['medicines']! as List).cast<Map>().firstWhere(
      (item) => item['id'] == 'ibuprofen-demo',
    );
    expect(ibuprofen['quantity'], 3);

    // The account screen: «Всё сохранено».
    await tapText(tester, 'Анна');
    expect(find.text('Всё сохранено'), findsOneWidget);
    await tapText(tester, 'Выйти из аккаунта');
    expect(find.textContaining('Всё сохранено в облаке. Аптечки уберём'),
        findsOneWidget);
    await tapText(tester, 'Выйти');
    await wait(tester);
    final out = container.read(appControllerProvider).requireValue;
    expect(out.pharmacies.map((kit) => kit.name), ['Аптечка мамы']);
    expect(out.medicines.map((item) => item.id), ['mother-demo']);
    expect(cloudKits(), ['Дом']);

    // Signing in again: «Дом» comes back with the edit.
    await signIn(tester);
    expect(find.text('Все аптечки этого телефона уже в облаке.'), findsOneWidget);
    await tapText(tester, 'Готово');
    await wait(tester);
    final back = container.read(appControllerProvider).requireValue;
    expect(back.pharmacies.map((kit) => kit.name), ['Дом', 'Аптечка мамы']);
    expect(
      back.medicines.firstWhere((item) => item.id == 'ibuprofen-demo').quantity,
      3,
    );
  });

  testWidgets('another device saved meanwhile: both changes are kept', (
    tester,
  ) async {
    final container = await openApp(tester);
    await signIn(tester);
    await tapText(tester, 'Сохранить 1 аптечку');
    await wait(tester);

    // The other device removes saline and saves.
    final account = container.read(accountProvider).requireValue.account!;
    final app = container.read(appControllerProvider).requireValue;
    server
      ..data = cloudPart(
        app.copyWith(
          medicines: [
            for (final item in app.medicines)
              if (item.id != 'saline-demo') item,
          ],
        ),
        account.id,
      )
      ..revision += 1;

    // This phone changes ibuprofen: its save meets a newer copy, merges it.
    await container
        .read(appControllerProvider.notifier)
        .setQuantity('ibuprofen-demo', 2);
    await wait(tester);
    final merged = container.read(appControllerProvider).requireValue;
    expect(merged.medicines.any((item) => item.id == 'saline-demo'), isFalse);
    expect(
      merged.medicines.firstWhere((item) => item.id == 'ibuprofen-demo').quantity,
      2,
    );
    final cloud = {
      for (final item in (server.data!['medicines']! as List).cast<Map>())
        item['id']: item['quantity'],
    };
    expect(cloud.containsKey('saline-demo'), isFalse);
    expect(cloud['ibuprofen-demo'], 2);
    expect(container.read(cloudSyncProvider).pending, isFalse);
  });

  testWidgets('no connection: «Не удалось сохранить», retry saves', (
    tester,
  ) async {
    final container = await openApp(tester);
    await signIn(tester);
    await tapText(tester, 'Сохранить 1 аптечку');
    await wait(tester);

    server.online = false;
    await container
        .read(appControllerProvider.notifier)
        .setQuantity('ibuprofen-demo', 1);
    await wait(tester);
    expect(find.text('Не сохранено в облаке · нет интернета'), findsOneWidget);
    await tapText(tester, 'Анна');
    expect(find.text('Не удалось сохранить в облаке'), findsOneWidget);

    server.online = true;
    await tapText(tester, 'Повторить сейчас');
    await wait(tester);
    expect(find.text('Всё сохранено'), findsOneWidget);
    expect(server.saves, 2);
  });

  testWidgets('an account without the cloud keeps the kits on the phone', (
    tester,
  ) async {
    server.cloudEnabled = false;
    final container = await openApp(tester);
    await signIn(tester);
    await wait(tester);
    expect(find.text('Сохранить аптечки с этого телефона?'), findsNothing);
    expect(find.text('Сохранено только на этом телефоне'), findsOneWidget);
    await tapText(tester, 'Анна');
    await tapText(tester, 'Выйти из аккаунта');
    await tapText(tester, 'Выйти');
    await wait(tester);
    expect(
      container.read(appControllerProvider).requireValue.pharmacies,
      hasLength(2),
    );
  });
}
