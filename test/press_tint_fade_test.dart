import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/widgets/press_scale.dart';

void main() {
  double alphaOf(WidgetTester tester) {
    final box = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(PressTintBehind),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    return box.color.a;
  }

  testWidgets('подложка нажатия набегает плавно, а не вспышкой', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PressScale(
              pressedScale: 0.98,
              child: PressTintBehind(
                radius: BorderRadius.circular(16),
                strength: 0.10,
                child: const SizedBox(width: 240, height: 90),
              ),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PressScale)),
    );
    await tester.pump();
    final atStart = alphaOf(tester);
    await tester.pump(const Duration(milliseconds: 120));
    final atHalf = alphaOf(tester);
    await tester.pump(const Duration(milliseconds: 120));
    final atPeak = alphaOf(tester);

    expect(atStart, lessThan(0.004), reason: 'первый кадр не вспыхивает');
    expect(atHalf, greaterThan(atStart));
    expect(atHalf, lessThan(atPeak));
    expect(atPeak, closeTo(0.10, 0.02));

    await gesture.up();
    await tester.pumpAndSettle();
  });
}
