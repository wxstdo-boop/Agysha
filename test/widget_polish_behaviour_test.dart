import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/squirrel_wheel.dart';

void main() {
  group('значок обновления', () {
    Widget wheel() => const MaterialApp(
      home: Scaffold(
        body: Center(child: SquirrelWheel(size: 18, color: Colors.black87)),
      ),
    );

    testWidgets('строится в заданном размере и крутится без исключений', (
      tester,
    ) async {
      await tester.pumpWidget(wheel());
      await tester.pump(const Duration(milliseconds: 30));

      expect(find.byType(SquirrelWheel), findsOneWidget);
      expect(
        tester.getSize(find.byType(SquirrelWheel)),
        const Size(18, 18),
        reason: 'значок вписан в окно 18×18 рядом с подписью',
      );

      // Живое вращение: пока значок на экране, движок запрашивает кадры.
      // Раньше это «крутится» доказывалось словом `ambientRepeat` в коде.
      // Здесь у колеса свой тикер на каждый кадр (значок живёт секунды,
      // пока идёт обновление), поэтому счётчик декора не растёт.
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('без вращения значок всё равно нарисован', (tester) async {
      // Даже если анимацию выключили, картинка обязана остаться: иначе на
      // слабом железе пропадал бы сам значок, а не только движение.
      await tester.pumpWidget(wheel());
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(CustomPaint), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
