import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/demo_state.dart';

void main() {
  testWidgets('opens pharmacy, groups packages and shows package details', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(demoPreferences());
    appRouter.go('/');

    await tester.pumpWidget(const ProviderScope(child: AptechkaApp()));
    await tester.pumpAndSettle();

    expect(find.text('Мои аптечки'), findsOneWidget);
    await tester.tap(find.text('Дом'));
    await tester.pumpAndSettle();
    expect(find.text('Дом'), findsOneWidget);
    expect(find.byTooltip('Добавить лекарство'), findsOneWidget);

    // Figma «medicine card»: one card per physical package. The list
    // builds only the cards near the screen, so the second Ибупрофен
    // (14 таблеток) is scrolled to.
    expect(find.text('Ибупрофен'), findsWidgets);
    expect(find.text('Требуют внимания'), findsOneWidget);
    expect(find.text('6 таблеток'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('14 таблеток'),
      find.byType(ListView).first,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('14 таблеток'));
    await tester.pumpAndSettle();
    expect(find.text('Где лежит'), findsOneWidget);
    expect(find.text('Верхняя полка'), findsOneWidget);
  });

  testWidgets('shows only packages from the selected pharmacy', (tester) async {
    SharedPreferences.setMockInitialValues(demoPreferences());
    appRouter.go('/');

    await tester.pumpWidget(const ProviderScope(child: AptechkaApp()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Аптечка мамы'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Аптечка мамы'));
    await tester.pumpAndSettle();

    expect(find.text('Лоратадин'), findsOneWidget);
    expect(find.text('Ибупрофен'), findsNothing);
  });
}
