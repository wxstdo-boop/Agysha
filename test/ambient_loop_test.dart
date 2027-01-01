import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/utils/ambient_loop.dart';
import 'package:agysha/utils/motion_prefs.dart';
import 'package:agysha/utils/perf_prefs.dart';

/// Виджет с вечной декоративной петлёй — как настоящие «пульсы» и «дыхание»
/// в приложении.
class _Pulse extends StatefulWidget {
  const _Pulse();

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse>
    with SingleTickerProviderStateMixin, MotionAwareRepeat {
  late final AnimationController ctrl;

  @override
  void initState() {
    super.initState();
    ctrl = ambientRepeat(
      AnimationController(
        vsync: MotionPrefs.capped(this),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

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
  testWidgets(
    'декор приостанавливается при перелистывании и возвращается к 30 Гц',
    (tester) async {
      final initial = PerfPrefs.active;
      addTearDown(() => PerfPrefs.enabled.value = initial);
      PerfPrefs.enabled.value = false;
      var ticks = 0;
      final ticker = FpsCapVsync(
        const _Vsync(),
        fps: 30,
      ).createTicker((_) => ticks++);
      addTearDown(ticker.dispose);
      ticker.start();
      Future<int> sample({bool paging = false}) async {
        ticks = 0;
        for (var i = 0; i < 60; i++) {
          if (paging) markPageMotion();
          await tester.pump(const Duration(microseconds: 16667));
        }
        return ticks;
      }

      expect(await sample(), inInclusiveRange(28, 31));
      PerfPrefs.enabled.value = true;
      // One tick may already be queued from the preceding stationary frame.
      expect(await sample(paging: true), inInclusiveRange(0, 1));
      expect(await sample(paging: true), 0);
      expect(await sample(), inInclusiveRange(27, 31));
    },
  );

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

  testWidgets('петля в скрытом TickerMode не просит кадров', (tester) async {
    // Вечные циклы идут через собственный Ticker (AmbientVsync/FpsCapVsync),
    // который сам по себе на TickerMode не подписан. Без явной проверки
    // скрытая вкладка PageView продолжала бы гонять кадры — приложение не
    // уходило бы в покой, а на 120 Гц это 120 полных кадров в секунду.
    await tester.pumpWidget(const TickerMode(enabled: false, child: _Pulse()));
    final state = tester.state<_PulseState>(find.byType(_Pulse));
    expect(state.ctrl.isAnimating, isFalse, reason: 'скрыто — стоим');

    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('остановка и повторный запуск оживляют спящую петлю', (
    tester,
  ) async {
    // Регресс «зависшей скважины»: тикер декора между тиками лежит
    // ПОГАШЕННЫМ (`muted`), а `Ticker.start()` на погашенном тикере кадр не
    // просит. После stop() + repeat() (заморозка фона под окном выхода,
    // смена видимости вкладки, тумблер «убрать анимации») петля замолкала
    // навсегда: её никто уже не будил, потому что будильщик — только часы,
    // а часы знают лишь о спящих тикерах.
    await tester.pumpWidget(const _Pulse());
    final state = tester.state<_PulseState>(find.byType(_Pulse));
    await tester.pump(const Duration(milliseconds: 16));

    final before = debugThrottledTicks;
    state.ctrl.stop();
    await tester.pump(const Duration(milliseconds: 16));
    expect(debugThrottledTicks, before, reason: 'стоим — тиков нет');

    state.ctrl.repeat();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      debugThrottledTicks,
      greaterThan(before),
      reason: 'после repeat() петля обязана снова тикать',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 32));
  });

  testWidgets('пауза приложения мягко останавливает и возвращает петлю', (
    tester,
  ) async {
    await tester.pumpWidget(const _Pulse());
    final state = tester.state<_PulseState>(find.byType(_Pulse));
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.ctrl.isAnimating, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(
      state.ctrl.isAnimating,
      isFalse,
      reason: 'в фоне кадры не нужны — цикл стоит',
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    // Часы декора просыпаются на этом кадре; следующий кадр уже двигает
    // значение — поэтому после возврата нужен ещё один тик.
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      state.ctrl.isAnimating,
      isTrue,
      reason: 'возврат продолжает с текущего значения, а не с нуля',
    );
    final before = debugThrottledTicks;
    await tester.pump(const Duration(milliseconds: 100));
    expect(debugThrottledTicks, greaterThan(before));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 32));
  });

  testWidgets('петля снова идёт, когда TickerMode включили', (tester) async {
    await tester.pumpWidget(const TickerMode(enabled: false, child: _Pulse()));
    final state = tester.state<_PulseState>(find.byType(_Pulse));
    expect(state.ctrl.isAnimating, isFalse);

    await tester.pumpWidget(const TickerMode(enabled: true, child: _Pulse()));
    expect(
      identical(tester.state<_PulseState>(find.byType(_Pulse)), state),
      isTrue,
      reason: 'State переиспользуется, это не новый виджет',
    );
    expect(state.ctrl.isAnimating, isTrue, reason: 'видно — снова тикаем');

    final before = debugThrottledTicks;
    await tester.pump(const Duration(milliseconds: 100));
    expect(debugThrottledTicks, greaterThan(before));

    // Снять виджет: иначе петелька уйдёт из теста живой и flutter_test
    // ругнётся «animation is still running». (Что часы после последней
    // петли гаснут — проверено отдельным тестом выше.)
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 32));
  });

  testWidgets('листание списка полностью останавливает декор поверх фона', (
    tester,
  ) async {
    await tester.pumpWidget(const _Pulse());
    await tester.pump(const Duration(milliseconds: 32));
    final before = debugThrottledTicks;
    for (var i = 0; i < 12; i++) {
      markScrollMotion();
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      debugThrottledTicks,
      before,
      reason: 'в кадре прокрутки фон не перерисовывается вовсе',
    );

    // Отпустили: 90 мс окно истекает, и декор возвращается.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      debugThrottledTicks,
      greaterThan(before),
      reason: 'после остановки прокрутки фон снова живёт',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 32));
  });
}
