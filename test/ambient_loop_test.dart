import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/utils/ambient_loop.dart';

/// Тикер декора знает свою частоту и не просит кадров чаще неё.
///
/// Главная беда была не в стоимости отрисовки, а в том, что активный тикер
/// заставляет движок рисовать КАЖДЫЙ кадр экрана (120 в секунду на 120 Гц),
/// даже когда перерисовывать нечего. Тесты держат две вещи: между тиками
/// кадр не запрошен, а значение анимации всё равно едет.
class _Vsync extends TickerProvider {
  const _Vsync();
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

void main() {
  testWidgets('декор тикает на границе кадров экрана, а не по таймеру', (
    tester,
  ) async {
    // Раньше часы декора шли `Timer.periodic(15.6 мс)`. Таймер не знает, где
    // проходит vsync: пробуждение ложилось то за 1 мс до кадра, то через
    // 7 мс после, кадр уезжал на тик позже — и движение дёргалось при любой
    // частоте экрана. Теперь часы идут по кадрам, и на 60-герцовом экране
    // декор двигается КАЖДЫЙ кадр.
    final loop = AnimationController(
      vsync: AmbientVsync(const _Vsync()),
      duration: const Duration(milliseconds: 1000),
    );
    addTearDown(loop.dispose);
    loop.repeat();

    final before = debugThrottledTicks;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final ticks = debugThrottledTicks - before;
    expect(ticks, greaterThanOrEqualTo(4), reason: 'почти каждый кадр — тик');
    expect(loop.value, greaterThan(0), reason: 'цикл идёт');
  });

  testWidgets('на 120 Гц декор идёт каждый второй кадр', (tester) async {
    final loop = AnimationController(
      vsync: AmbientVsync(const _Vsync()),
      duration: const Duration(milliseconds: 1000),
    );
    addTearDown(loop.dispose);
    loop.repeat();

    final before = debugThrottledTicks;
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    final ticks = debugThrottledTicks - before;
    expect(
      ticks,
      lessThanOrEqualTo(4),
      reason: 'шаг часов 15.6 мс на 8-миллисекундных кадрах — половина кадров',
    );
    expect(ticks, greaterThanOrEqualTo(2), reason: 'но не реже');
  });

  testWidgets('тикер декора останавливается, когда петель не осталось', (
    tester,
  ) async {
    final c = AnimationController(
      vsync: FpsCapVsync(const _Vsync(), fps: 30),
      duration: const Duration(milliseconds: 1000),
    );
    c.repeat();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 32));
    }
    c.stop();
    c.dispose();
    // Часы снимают себя с кадров, когда последняя петля остановилась: иначе
    // движок продолжал бы просить кадры в простое.
    await tester.pump(const Duration(milliseconds: 32));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
