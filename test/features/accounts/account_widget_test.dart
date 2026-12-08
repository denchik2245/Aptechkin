import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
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
    server = FakeAccountServer()..name = 'Анна';
  });

  Future<ProviderContainer> openApp(
    WidgetTester tester,
    String route, {
    Size size = const Size(390, 1000),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final container = ProviderContainer(
      overrides: [accountApiProvider.overrideWithValue(apiFor(server))],
    );
    addTearDown(container.dispose);
    await container.read(appControllerProvider.future);
    await container.read(accountProvider.future);
    appRouter.go(route);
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
    // Large text on a short screen: the list has not built the row yet.
    if (find.text(text).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text(text),
        200,
        scrollable: find.byType(Scrollable).last,
      );
    }
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextFormField).last, text);
    await tester.pumpAndSettle();
  }

  /// Lets the toast timer run out so no timer is left pending.
  Future<void> finishToast(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 9));

  Future<void> signIn(WidgetTester tester) async {
    await tapText(tester, 'Войти в аккаунт');
    await tapText(tester, 'Войти по почте');
    await enter(tester, 'anna@example.test');
    await tapText(tester, 'Получить код');
    await enter(tester, '123456');
    await tapText(tester, 'Войти');
  }

  testWidgets('sign in by e-mail: address, code, then the account card', (
    tester,
  ) async {
    await openApp(tester, AppRoutes.settings);
    await tapText(tester, 'Войти в аккаунт');
    expect(find.text('Сохраняйте аптечки в облаке'), findsOneWidget);
    expect(find.text('Лечение остаётся личным'), findsOneWidget);
    // Shared kits are not there yet, so they are not promised.
    expect(find.text('Общие аптечки с семьёй'), findsNothing);
    // No Yandex sign-in on the server yet.
    expect(find.text('Войти с Яндекс ID'), findsNothing);

    await tapText(tester, 'Войти по почте');
    await enter(tester, 'anna@');
    await tapText(tester, 'Получить код');
    expect(find.text('Проверьте адрес почты'), findsOneWidget);

    await enter(tester, 'anna@example.test');
    await tapText(tester, 'Получить код');
    expect(find.text('Тестовый адрес — код 123456'), findsOneWidget);
    expect(find.textContaining('Отправить ещё раз через'), findsOneWidget);

    await enter(tester, '111111');
    await tapText(tester, 'Войти');
    expect(
      find.text('Код не подошёл или устарел. Запросите новый'),
      findsOneWidget,
    );

    await enter(tester, '123 456');
    await tapText(tester, 'Войти');
    expect(find.text('Вы вошли в аккаунт'), findsOneWidget);
    expect(find.text('Анна'), findsOneWidget);
    expect(find.text('anna@example.test'), findsOneWidget);
    expect(find.text('Войти в аккаунт'), findsNothing);
    await finishToast(tester);
  });

  testWidgets('sign out keeps the kits on the phone', (tester) async {
    final container = await openApp(tester, AppRoutes.settings);
    final kits = container.read(appControllerProvider).requireValue.pharmacies;
    await signIn(tester);
    await finishToast(tester);

    await tapText(tester, 'Анна');
    expect(find.text('Аккаунт'), findsOneWidget);
    await tapText(tester, 'Выйти из аккаунта');
    expect(find.text('Выйти из аккаунта?'), findsOneWidget);
    await tapText(tester, 'Отмена');
    expect(container.read(accountProvider).requireValue.signedIn, isTrue);

    await tapText(tester, 'Выйти из аккаунта');
    await tapText(tester, 'Выйти');
    expect(find.text('Войти в аккаунт'), findsOneWidget);
    expect(find.text('Вы вышли из аккаунта'), findsOneWidget);
    expect(server.sessionValid, isFalse);
    expect(
      container.read(appControllerProvider).requireValue.pharmacies,
      kits,
    );
    await finishToast(tester);
  });

  testWidgets('deleting an old sign-in asks for the code from the letter', (
    tester,
  ) async {
    final container = await openApp(tester, AppRoutes.settings);
    await signIn(tester);
    await finishToast(tester);
    server.fresh = false;

    await tapText(tester, 'Анна');
    await tapText(tester, 'Удалить аккаунт');
    expect(find.text('Удалить аккаунт навсегда?'), findsOneWidget);
    expect(
      find.text(
        'Для подтверждения можем попросить код из письма на '
        'anna@example.test.',
      ),
      findsOneWidget,
    );
    await tapText(tester, 'Удалить аккаунт');
    expect(find.text('Подтвердите удаление'), findsOneWidget);

    await enter(tester, '000000');
    await tapText(tester, 'Удалить аккаунт');
    expect(
      find.text('Код не подошёл или устарел. Запросите новый'),
      findsOneWidget,
    );
    await enter(tester, '123456');
    await tapText(tester, 'Удалить аккаунт');
    expect(find.text('Аккаунт удалён'), findsOneWidget);
    expect(find.text('Войти в аккаунт'), findsOneWidget);
    expect(container.read(accountProvider).requireValue.signedIn, isFalse);
    await finishToast(tester);
  });

  testWidgets('narrow screen with large text: sign-in and account fit', (
    tester,
  ) async {
    await openApp(
      tester,
      AppRoutes.settingsSignIn,
      size: const Size(320, 640),
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
    await tapText(tester, 'Войти по почте');
    await enter(tester, 'anna@example.test');
    await tapText(tester, 'Получить код');
    await enter(tester, '123456');
    await tapText(tester, 'Войти');
    await finishToast(tester);
    await tapText(tester, 'Анна');
    await tapText(tester, 'Удалить аккаунт');
    expect(tester.takeException(), isNull);
  });
}
