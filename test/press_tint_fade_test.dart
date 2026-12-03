import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/widgets/press_scale.dart';

void main() {
  /// Тон нажатия — скруглённая заливка (`DecoratedBox`), а не `ColoredBox`:
  /// клип вокруг него стоил отдельного offscreen на каждую карточку.
  double alphaOf(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(PressTintBehind),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final decoration = box.decoration as BoxDecoration;
    return decoration.color?.a ?? 0;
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
    await tester.pump(const Duration(milliseconds: 210));
    final atHalf = alphaOf(tester);
    await tester.pump(const Duration(milliseconds: 210));
    final atPeak = alphaOf(tester);

    expect(atStart, lessThan(0.004), reason: 'первый кадр не вспыхивает');
    expect(atHalf, greaterThan(atStart));
    expect(atHalf, lessThan(atPeak));
    expect(atPeak, closeTo(0.10, 0.02));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('подложка не наследует темп карточки и гаснет долго', (
    tester,
  ) async {
    // Быстрая карточка (120/160 мс): раньше подложка шла её кривой и
    // вспыхивала кадром. Теперь у подложки свой канал у ВСЕХ карточек.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PressScale(
              pressedScale: 0.98,
              duration: const Duration(milliseconds: 120),
              releaseDuration: const Duration(milliseconds: 160),
              child: PressTintBehind(
                radius: BorderRadius.circular(16),
                strength: 0.20,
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
    final rising = <double>[];
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      rising.add(alphaOf(tester));
    }
    final peak = rising.last;
    expect(peak, greaterThan(0.05), reason: 'под пальцем подложка видна');
    var growing = 0;
    for (var i = 1; i < rising.length; i++) {
      if (rising[i] > rising[i - 1] + 0.001) growing++;
    }
    expect(
      growing,
      greaterThanOrEqualTo(6),
      reason: 'подложка проявляется постепенно, а не за пару кадров',
    );
    expect(
      rising[4],
      lessThan(peak * 0.7),
      reason: 'в начале нажатия фон только начинает проявляться',
    );

    await gesture.up();
    final falling = <double>[];
    // 60 кадров (≈960 мс): гашение длится 760 мс, поэтому 45 кадров
    // (720 мс) его уже не накрывали и тест ловил ещё видимый след.
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      falling.add(alphaOf(tester));
    }
    var fading = 0;
    for (var i = 1; i < falling.length; i++) {
      expect(
        falling[i],
        lessThanOrEqualTo(falling[i - 1] + 0.0001),
        reason: 'гашение идёт монотонно',
      );
      if (falling[i] < falling[i - 1] - 0.001) fading++;
    }
    expect(
      fading,
      greaterThanOrEqualTo(10),
      reason: 'подложка растворяется долго и мягко',
    );
    expect(falling.last, lessThan(0.002), reason: 'к концу подложки нет');
  });
}
