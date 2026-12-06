import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/platform/legal_links.dart';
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
    server = FakeAccountServer()
      ..name = 'Анна'
      ..cloudOffered = true;
  });

  Future<ProviderContainer> openApp(
    WidgetTester tester, {
    Size size = const Size(390, 1000),
  }) async {
    tester.view.physicalSize = size;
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

  /// The settings pages are lazy lists: scroll until [text] is built.
  Future<void> reveal(WidgetTester tester, String text) async {
    if (find.text(text).evaluate().isNotEmpty) return;
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await reveal(tester, text);
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    await tapText(tester, 'Войти в аккаунт');
    await reveal(tester, 'Пользовательское соглашение');
    expect(find.text('Пользовательское соглашение'), findsOneWidget);
    expect(find.text('Политику конфиденциальности'), findsOneWidget);
    await tapText(tester, 'Войти по почте');
    await tester.enterText(find.byType(TextFormField).last, 'anna@example.test');
    await tapText(tester, 'Получить код');
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tapText(tester, 'Войти');
  }

  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  testWidgets('after sign-in the consent is signed with a code, then the '
      'kits are saved; revoking deletes the cloud copy and keeps the kits', (
    tester,
  ) async {
    final container = await openApp(tester);
    await signIn(tester);

    expect(find.text('Согласие на хранение в облаке'), findsOneWidget);
    expect(find.text('Редакция от 6 декабря 2026'), findsOneWidget);
    expect(server.calls, isNot(contains('cloud')));

    await tapText(tester, 'Подписать кодом из письма');
    expect(find.text('Тестовый адрес — код 123456'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, '12');
    await tapText(tester, 'Подписать');
    expect(find.text('Введите 6 цифр из письма'), findsOneWidget);
    expect(server.consentSigned, isFalse);

    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tapText(tester, 'Подписать');
    expect(server.consentSigned, isTrue);
    expect(find.text('Сохранить аптечки с этого телефона?'), findsOneWidget);

    await tapText(tester, 'Сохранить 1 аптечку');
    await wait(tester);
    expect(server.data, isNotNull);

    final kitsBefore = container
        .read(appControllerProvider)
        .requireValue
        .pharmacies
        .length;
    await tapText(tester, 'Анна');
    await tapText(tester, 'Отозвать согласие');
    expect(find.text('Отозвать согласие?'), findsOneWidget);
    await tapText(tester, 'Отозвать');
    await wait(tester);

    expect(server.consentSigned, isFalse);
    expect(server.data, isNull);
    expect(find.text('Аптечки только на этом телефоне'), findsOneWidget);
    final app = container.read(appControllerProvider).requireValue;
    expect(app.pharmacies, hasLength(kitsBefore));
    expect(app.pharmacies.every((kit) => kit.ownerAccountId == null), isTrue);

    // «Подписать» on the banner brings the consent back.
    await tapText(tester, 'Подписать');
    expect(find.text('Согласие на хранение в облаке'), findsOneWidget);
  });

  testWidgets('«Не сейчас» keeps the kits on the phone without the cloud', (
    tester,
  ) async {
    await openApp(tester);
    await signIn(tester);
    await tapText(tester, 'Не сейчас');
    expect(server.consentSigned, isFalse);
    expect(server.calls, isNot(contains('cloud/save')));
    await wait(tester);
  });

  testWidgets('the consent screen fits a narrow phone with large text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openApp(tester, size: const Size(320, 640));
    await signIn(tester);
    await reveal(tester, 'Подписать кодом из письма');
    expect(find.text('Подписать кодом из письма'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await wait(tester);
  });

  test('legal pages are next to the web build or at the API site', () {
    expect(
      legalUri(
        LegalDocument.privacy,
        site: legalSite(web: true, page: Uri.parse('https://a.ru/settings')),
      ),
      Uri.parse('https://a.ru/legal/privacy.html'),
    );
    expect(
      legalSite(web: false, api: 'https://aptechkin.ru/api/'),
      Uri.parse('https://aptechkin.ru/'),
    );
    expect(
      legalSite(
        web: false,
        site: 'https://site.ru',
        api: 'https://api.site.ru/api/',
      ),
      Uri.parse('https://site.ru/'),
    );
    expect(legalSite(web: false, site: '', api: ''), isNull);
  });
}
