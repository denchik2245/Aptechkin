import 'package:aptechka/core/theme/app_theme.dart';
import 'package:aptechka/core/ui/stock_control.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('update date ends at the right edge of the scale', (
    tester,
  ) async {
    const date = 'обновлено 20 декабря';
    for (final width in [360.0, 288.0]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SizedBox(
              width: width,
              child: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(width == 288 ? 1.3 : 1),
                ),
                child: StockLevelBar(
                  labels: const ['Мало', 'Половина', 'Полный'],
                  level: 1,
                  caption: date,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      final bar = find
          .descendant(
            of: find.byType(StockLevelBar),
            matching: find.byType(AnimatedContainer),
          )
          .last;
      expect(
        tester.getTopRight(find.text(date)).dx,
        tester.getTopRight(bar).dx,
      );
      expect(tester.widget<Text>(find.text(date)).textAlign, TextAlign.end);
      expect(tester.takeException(), isNull);
    }
  });
}
