import 'package:aptechka/core/theme/app_theme.dart';
import 'package:aptechka/core/ui/expiry_summary.dart';
import 'package:aptechka/features/onboarding/presentation/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // iPhone sizes: SE, 15, 15 Pro Max.
  for (final size in const [Size(375, 667), Size(390, 844), Size(430, 932)]) {
    testWidgets('«Сроки и вскрытие» card stays small on $size (685:980)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light,
            home: const OnboardingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Далее'));
      await tester.pumpAndSettle();
      expect(find.text('Сроки и вскрытие\nпод контролем'), findsOneWidget);
      // Two lines «Сроки годности» and «2 истекли · 12 скоро», not the
      // whole 446 pt hero (the bug of the first APK).
      expect(tester.getSize(find.byType(ExpirySummary)).height, lessThan(60));
      await tester.tap(find.text('Далее'));
      await tester.pumpAndSettle();
      expect(find.text('Добавить лекарство'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
