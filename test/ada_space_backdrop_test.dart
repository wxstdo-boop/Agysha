import 'package:agysha/widgets/ada_space_backdrop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('нижние звёзды соединены в звонке и при снижении движения', (
    tester,
  ) async {
    const size = Size(400, 800);

    Offset pt(double x, double y) => Offset(x * size.width, y * size.height);

    for (final (dark, animate) in [(true, false), (false, true)]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: animate),
            child: AdaSpaceBackdrop(animate: animate),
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
      final lines = calls
          .where((call) => call.memberName == #drawLine)
          .map((call) => call.positionalArguments);
      bool connects(Offset a, Offset b) => lines.any(
        (line) =>
            ((line[0] as Offset) - a).distance < .01 &&
            ((line[1] as Offset) - b).distance < .01,
      );

      // Нижний край не распадается на висящие отдельные яркие точки.
      expect(connects(pt(.08, .89), pt(.31, .93)), isTrue);
      expect(connects(pt(.31, .93), pt(.40, .97)), isTrue);
      expect(connects(pt(.67, .92), pt(.75, .96)), isTrue);
      expect(connects(pt(.91, .88), pt(.96, .82)), isTrue);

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
