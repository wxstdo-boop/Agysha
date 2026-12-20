import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/press_scale.dart';

/// Регресс N10: пока открыт выбор статуса, профиль выключает TickerMode
/// списку карточек. Наклон PressScale раньше замирал вместе с тикером и
/// потом резко доскакивал в ноль, когда TickerMode включался обратно.
/// Тикеры отдачи привязаны к собственному TickerProvider и не зависят от
/// TickerMode — и нажатие, и плавный возврат идут даже при enabled: false.
void main() {
  Widget card() => const PressScale(
    softTilt: true,
    maxTiltAngle: 0.46,
    child: SizedBox(
      width: 220,
      height: 120,
      child: ColoredBox(color: Color(0xFF3366AA)),
    ),
  );

  double tiltOf(WidgetTester tester) {
    final transform = tester.widget<Transform>(
      find.byKey(const ValueKey('press_scale_transform')),
    );
    final m = transform.transform;
    return math.max(m.entry(1, 2).abs(), m.entry(0, 2).abs());
  }

  testWidgets('выключенный TickerMode не замораживает наклон и возврат', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: TickerMode(enabled: false, child: card()),
          ),
        ),
      ),
    );
    await tester.pump();

    final rect = tester.getRect(find.byType(PressScale));
    final gesture = await tester.startGesture(
      Offset(rect.left + rect.width * 0.78, rect.top + rect.height * 0.72),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final pressed = tiltOf(tester);
    expect(pressed, greaterThan(0.03), reason: 'наклон идёт без TickerMode');

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 16));
    final released = tiltOf(tester);
    await tester.pump(const Duration(milliseconds: 120));
    final mid = tiltOf(tester);
    expect(released, greaterThan(pressed * 0.5));
    expect(mid, lessThan(released), reason: 'возврат продолжается плавно');
    expect(mid, greaterThan(0.005), reason: 'возврат не сбрасывается кадром');

    await tester.pumpAndSettle();
    expect(tiltOf(tester), lessThan(0.005));
  });
}
