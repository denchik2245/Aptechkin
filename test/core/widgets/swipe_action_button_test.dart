import 'package:aptechka/core/theme/app_theme.dart';
import 'package:aptechka/core/ui/swipe_reveal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // «Перенести» was cut to «Перенест» on an iPhone: the caption is wider
  // than the 64 pt button, so it shrinks instead.
  for (final scale in [1.0, 1.3]) {
    testWidgets('«Перенести» fits the 64 pt swipe button, text × $scale', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Center(
                child: SwipeActionButton(
                  icon: 'swipe-move',
                  label: 'Перенести',
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final text = tester.getRect(find.text('Перенести'));
      final button = tester.getRect(find.byType(SwipeActionButton));
      expect(text.left, greaterThanOrEqualTo(button.left));
      expect(text.right, lessThanOrEqualTo(button.right));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text('Перенести'),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
