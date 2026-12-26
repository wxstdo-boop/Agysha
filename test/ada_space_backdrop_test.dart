import 'package:agysha/widgets/ada_space_backdrop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('в чате остаётся только чёрная дыра в обеих темах', (
    tester,
  ) async {
    const size = Size(400, 800);

    for (final (dark, animate) in [(true, false), (false, true)]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: animate),
            child: const AdaSpaceBackdrop(),
          ),
        ),
      );
      final layer = find.descendant(
        of: find.byType(AdaSpaceBackdrop),
        matching: find.byType(CustomPaint),
      );
      final painter = tester.widget<CustomPaint>(layer).painter!;
      final canvas = TestRecordingCanvas();
      painter.paint(canvas, size);

      final calls = canvas.invocations.map((record) => record.invocation);
      expect(calls.any((call) => call.memberName == #drawLine), isFalse);
      // Три кривые принадлежат диску чёрной дыры. Спиралей и их
      // эллиптических ядер больше не должно быть ни на одной теме.
      expect(calls.where((call) => call.memberName == #drawPath), hasLength(3));
      expect(calls.any((call) => call.memberName == #drawOval), isFalse);

      // Мягкие слои не вводят дорогой полноэкранный offscreen pass.
      expect(calls.any((call) => call.memberName == #saveLayer), isFalse);
      expect(canvas.getSaveCount(), 0);
    }
  });
}
