import 'package:aptechka/core/theme/app_theme.dart';
import 'package:aptechka/features/onboarding/presentation/home_screen_tip_screen.dart';
import 'package:aptechka/features/onboarding/presentation/notifications_prompt_screen.dart';
import 'package:aptechka/features/onboarding/presentation/onboarding_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/demo_state.dart';

void main() {
  Future<void> pump(WidgetTester tester, {required bool safari}) async {
    SharedPreferences.setMockInitialValues(demoPreferences());
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: NotificationsPromptScreen(safariTab: safari),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('prompt shows an intake reminder and a kit summary (685:1080)', (
    tester,
  ) async {
    await pump(tester, safari: false);
    expect(find.text('Не пропустите\nважное'), findsOneWidget);
    expect(find.text('13:00 · 1 таблетка · после еды'), findsOneWidget);
    expect(find.text('Проверьте аптечку «Дом»'), findsOneWidget);
    expect(find.text('Включить уведомления'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Each push is a short card: a card stretched to the hero height
    // covered the picture and the first push (a white sheet on Android).
    for (final push in tester.widgetList(find.byType(PushPreview))) {
      expect(tester.getSize(find.byWidget(push)).height, lessThan(200));
    }
  });

  testWidgets('Safari tab on iPhone explains the home screen (1356:16667)', (
    tester,
  ) async {
    await pump(tester, safari: true);
    expect(find.text('Уведомления\nна iPhone'), findsOneWidget);
    expect(find.text('Как добавить на экран «Домой»'), findsOneWidget);
    expect(find.text('Нажмите «Поделиться» в Safari'), findsOneWidget);
    expect(find.text('Понятно'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.3)]) {
    testWidgets('first open in Safari: home screen steps, $width × $scale', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const HomeScreenTipScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Как обычное\nприложение'), findsOneWidget);
      expect(find.text('Выберите «На экран „Домой“»'), findsOneWidget);
      expect(find.text('Откройте Аптечкин с экрана «Домой»'), findsOneWidget);
      expect(find.text('Продолжить в Safari'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
