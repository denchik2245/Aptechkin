import 'package:aptechka/core/theme/app_theme.dart';
import 'package:aptechka/core/widgets/frame_meter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows frames per second after motion', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const FrameMeter(child: SizedBox.expand()),
      ),
    );
    expect(find.textContaining('двиньте экран'), findsOneWidget);

    // 0.6 s of 60 Hz frames, then a pause: a short swipe.
    for (var i = 0; i < 36; i++) {
      tester.binding.scheduleFrame();
      await tester.pump(const Duration(microseconds: 16667));
    }
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.textContaining('60 к/с'), findsOneWidget);
    expect(find.textContaining('пропуски 0'), findsOneWidget);
  });
}
