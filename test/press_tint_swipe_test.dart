import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/swipe_to_delete.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Фон отдачи карточки гаснет ПЛАВНО, когда строку уводят свайпом.
///
/// Раньше прогресс нажатия обнулялся кадром при входе в свайп, а подложка
/// [PressTintBehind] читала только его: под пальцем фон пропадал мгновенно —
/// владелец видел «резко погасший фон» и при свайпе, и когда удаление
/// доводилось само.
void main() {
  testWidgets('обычная кнопка не перестраивается на хвосте подсветки', (tester) async {
    var paints = 0;
    await tester.pumpWidget(MaterialApp(home: Center(
      child: PressScale(
        enableTilt: false,
        duration: const Duration(milliseconds: 100),
        releaseDuration: const Duration(milliseconds: 110),
        pressOverlay: (_, progress) {
          paints++;
          return const SizedBox.expand();
        },
        child: const SizedBox.square(dimension: 80),
      ),
    )));
    final touch = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await touch.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final atRest = paints;
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(paints, atRest);
  });


  testWidgets('подложка отдачи тает вместе со свайпом, а не кадром', (
    tester,
  ) async {
    final swiping = ValueNotifier<bool>(false);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ValueListenableBuilder<bool>(
              valueListenable: swiping,
              builder: (context, isSwiping, _) => SwipeToDeleteScope(
                isSwiping: isSwiping,
                child: SizedBox(
                  width: 300,
                  height: 80,
                  child: PressScale(
                    pressedScale: 0.98,
                    duration: const Duration(milliseconds: 120),
                    releaseDuration: const Duration(milliseconds: 200),
                    child: PressTintBehind(
                      radius: BorderRadius.circular(16),
                      strength: 0.2,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Тон нажатия — скруглённая заливка `DecoratedBox`: клип вокруг него
    // стоил отдельного offscreen на каждую карточку.
    double tintAlpha() {
      final alphas = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((b) => (b.decoration as BoxDecoration).color?.a ?? 0)
          .toList();
      if (alphas.isEmpty) return 0;
      var max = 0.0;
      for (final a in alphas) {
        if (a > max) max = a;
      }
      return max;
    }

    // Палец на карточке: подложка набирается до полной силы.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PressTintBehind)),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final pressed = tintAlpha();
    expect(pressed, greaterThan(0.05), reason: 'под пальцем подложка видна');

    // Палец уводит строку — строка входит в свайп.
    swiping.value = true;
    await tester.pump();

    final samples = <double>[];
    for (var i = 0; i < 26; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      samples.add(tintAlpha());
    }

    expect(
      samples.first,
      greaterThan(0.02),
      reason: 'в первом кадре свайпа подложка ещё видна, а не пропала',
    );
    var intermediate = 0;
    for (final a in samples) {
      if (a > 0.005 && a < pressed * 0.9) intermediate++;
    }
    expect(
      intermediate,
      greaterThanOrEqualTo(3),
      reason: 'подложка должна гаснуть несколькими промежуточными кадрами',
    );
    for (var i = 1; i < samples.length; i++) {
      expect(
        samples[i],
        lessThanOrEqualTo(samples[i - 1] + 0.0001),
        reason: 'гашение идёт монотонно, без возврата вспышки',
      );
    }
    expect(
      samples.last,
      lessThan(0.005),
      reason: 'к концу свайпа подложка погашена',
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('нажатие после свайпа возвращает подложку снова', (tester) async {
    final swiping = ValueNotifier<bool>(true);
    addTearDown(swiping.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ValueListenableBuilder<bool>(
              valueListenable: swiping,
              builder: (context, isSwiping, _) => SwipeToDeleteScope(
                isSwiping: isSwiping,
                child: SizedBox(
                  width: 300,
                  height: 80,
                  child: PressScale(
                    pressedScale: 0.98,
                    duration: const Duration(milliseconds: 120),
                    child: PressTintBehind(
                      radius: BorderRadius.circular(16),
                      strength: 0.2,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Свайп закончился — отдача живёт нормально.
    swiping.value = false;
    await tester.pump();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PressTintBehind)),
    );
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final alphas = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((b) => (b.decoration as BoxDecoration).color?.a ?? 0)
        .toList();
    final max = alphas.fold<double>(0, (a, b) => a > b ? a : b);
    expect(max, greaterThan(0.05));
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
