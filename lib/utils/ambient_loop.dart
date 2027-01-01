import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/scheduler.dart';

import 'perf_prefs.dart';

/// Сколько раз декоративные циклы проснулись за всё время работы.
///
/// Нужен тестам и разбору «жива ли ещё анимация»: между тиками тикер спит,
/// никакого активного кадра в движке нет, поэтому снаружи цикл иначе не
/// увидеть. В рабочей сборке это одно сложение на тик.
int debugThrottledTicks = 0;

/// Шаг общих часов декора: ~64 Гц, то есть ровно один кадр на 60-герцовом
/// экране и один кадр на два vsync на 120-герцовом.
const Duration _decorStep = Duration(microseconds: 15600);

/// Общие часы декора: ОДИН таймер на все спящие тикеры.
///
/// Почему не свой таймер у каждого: они просыпались бы вразнобой, и кадры
/// приходили бы то через 8 мс, то через 16. Замер (`JankProbe`) считает
/// бюджет кадра по фактическому темпу — рваный темп загоняет его в 8.3 мс
/// (частота экрана), и кадр в 10 мс, который на ровных 60 Гц был бы нормой,
/// объявляется тормозом. Общие часы дают ровный шаг: все спящие просыпаются
/// одним залпом, движок делает ровно один кадр.
///
/// Второй довод — сам GPU: когда кадры идут редко и неравномерно, он
/// сбрасывает частоту, и каждый следующий кадр растеризуется ДОЛЬШЕ
/// (замер: ср 7.7 мс на ровных кадрах против 10.0 мс на рваных).
class _DecorClock {
  static final Set<_SleepyTicker> _sleepers = <_SleepyTicker>{};
  static Ticker? _vsync;
  static Duration _lastWake = Duration.zero;

  /// Выключен целиком тумблером «Фон и декор» в панели «Плавность».
  static bool _frozen = false;

  /// Последнее касание экрана. Часы декора — единственный источник кадров в
  /// простое: пока человек не трогает экран, каждый кадр — это полная сборка
  /// сцены, и на слабом GPU она стоит 10+ мс. Гасим часы через [_idleAfter]
  /// бездействия: приложение перестаёт просить кадры вовсе, GPU отдыхает, а
  /// батарея не греется. Касание возвращает движение мгновенно ([poke]).
  static DateTime? _lastInput;
  static const Duration _idleAfter = Duration(seconds: 3);

  static bool get _idle {
    final at = _lastInput;
    if (at == null) return false;
    return DateTime.now().difference(at) > _idleAfter;
  }

  /// Касание экрана: декор снова живой.
  static void poke() {
    _lastInput = DateTime.now();
    _arm();
  }

  static void setFrozen(bool value) {
    if (_frozen == value) return;
    _frozen = value;
    if (value) {
      _stop();
    } else {
      // После паузы часы могли считать себя «простаивающими»: без сброса
      // _lastInput _arm() молча выходил, и декор оставался мёртвым до
      // следующего касания. Включение тумблера само по себе — сигнал
      // «движение снова нужно».
      _lastInput = DateTime.now();
      _arm();
    }
  }

  static bool get frozen => _frozen;

  static void _arm() {
    // Без спящих часов не за чем идти: `poke` приходит на каждое касание, и
    // без этой проверки тикер оставался жить после того, как дерево снесли
    // («an animation is still running after the widget tree was disposed»).
    if (_frozen || _idle || _sleepers.isEmpty) return;
    _vsync ??= Ticker(_onFrame)..start();
  }

  static void _stop() {
    _vsync?.stop();
    _vsync?.dispose();
    _vsync = null;
    _lastWake = Duration.zero;
  }

  static void sleep(_SleepyTicker ticker) {
    _sleepers.add(ticker);
    _lastInput ??= DateTime.now();
    _arm();
  }

  static void forget(_SleepyTicker ticker) {
    _sleepers.remove(ticker);
    if (_sleepers.isEmpty) _stop();
  }

  /// Часы идут по кадрам экрана, а не по таймеру.
  ///
  /// Раньше здесь стоял `Timer.periodic(15600 мкс)`. Таймер не знает, где
  /// проходит vsync: его пробуждения ложились то за 1 мс до кадра, то через
  /// 7 мс после. Кадр, запрошенный в неудачной фазе, показывался на тик
  /// позже, и движение дёргалось — при ЛЮБОЙ частоте экрана, потому что шаг
  /// таймера (15.6 мс) никогда не совпадает с шагом экрана (16.67 мс на
  /// 60 Гц, 8.33 мс на 120 Гц). Отсюда и «статтерит даже на 60 Гц».
  ///
  /// Теперь пробуждение происходит на границе кадра и только тогда, когда
  /// с прошлого прошло не меньше [_decorStep]: на 120 Гц — каждый второй
  /// кадр (ровные 60 fps), на 60 Гц — каждый кадр (ровные 60 fps).
  /// Промежуточные кадры экрана остаются пустыми: движку нечего
  /// перерисовывать, полноэкранного растра они не стоят.
  static void _onFrame(Duration elapsed) {
    if (_frozen || _idle) {
      _stop();
      return;
    }
    // A list scrolling over a full-screen animated backdrop: every backdrop
    // repaint steals a frame from the scroll, so pause decor completely until
    // the motion ends (see markScrollMotion).
    final elapsedSinceScroll =
        SchedulerBinding.instance.currentSystemFrameTimeStamp -
        _lastScrollMotion;
    if (!elapsedSinceScroll.isNegative &&
        elapsedSinceScroll.inMilliseconds < 90) {
      return;
    }
    // Decorative layers yield to page gestures, never the gesture itself.
    final elapsedSinceMotion =
        SchedulerBinding.instance.currentSystemFrameTimeStamp - _lastMotion;
    final paging =
        !elapsedSinceMotion.isNegative &&
        elapsedSinceMotion.inMilliseconds < 90;
    final step = paging ? _decorStep * (PerfPrefs.active ? 3 : 2) : _decorStep;
    if (elapsed - _lastWake < step) return;
    _lastWake = elapsed;
    // Unmuting only schedules a future tick. No callbacks run until
    // this pass finishes, so the set needs no per-frame copy.
    for (final t in _sleepers) {
      if (t.muted) t.muted = false;
    }
  }
}

/// Тикер, который «спит» между шагами общих часов.
///
/// Зачем: активный `Ticker` просит кадр на КАЖДОМ vsync экрана — даже когда
/// перерисовывать нечего. На 120-герцовом телефоне это 120 кадров в секунду
/// в простое, и каждый такой кадр стоит свода всех слоёв сцены при бюджете
/// 8.3 мс (замер: растр ср 7.7 · p90 10.7 мс): половина кадров впустую.
///
/// Здесь после отрисовки тикер глушится (`muted`), а будит его [_DecorClock].
/// Значение анимации по-прежнему берётся из симуляции по абсолютному
/// `elapsed`, поэтому ни длительность, ни кривая, ни вид не меняются.
class _SleepyTicker extends Ticker {
  _SleepyTicker(super.onTick);

  /// Погасить до следующего шага часов. Вызывается из своего же тика.
  void sleep() {
    if (!isActive) return;
    muted = true;
    _DecorClock.sleep(this);
  }

  /// `muted` снимается на КАЖДОМ старте.
  ///
  /// Спящий тикер лежит погашенным (`muted = true`), а `Ticker.start()` на
  /// погашенном тикере кадр не просит (`shouldScheduleTick` требует
  /// `!muted`). Без сброса `stop()` → `repeat()` оставлял петлю мёртвой
  /// навсегда: будит её только [_DecorClock], а тот знает лишь о тикерах,
  /// которые сами позвали [sleep]. Так «зависала» скважина медальона после
  /// отмены окна выхода (там фон замораживается на время окна) и любой декор
  /// после сворачивания/разворачивания вкладки.
  @override
  TickerFuture start() {
    muted = false;
    return super.start();
  }

  @override
  void stop({bool canceled = false}) {
    _DecorClock.forget(this);
    super.stop(canceled: canceled);
    muted = false;
  }

  @override
  void dispose() {
    _DecorClock.forget(this);
    super.dispose();
  }
}

Ticker _throttledTicker(
  TickerProvider inner,
  TickerCallback onTick, {
  int minMicros = 0,
}) {
  late final _SleepyTicker ticker;
  int? last;
  ticker = _SleepyTicker((Duration elapsed) {
    final now = elapsed.inMicroseconds;
    // The shared clock may already have skipped frames. Count elapsed
    // time instead of dividing the reduced frequency a second time.
    if (last != null && now > last! && now - last! < minMicros) {
      ticker.sleep();
      return;
    }
    last = now;
    onTick(elapsed);
    debugThrottledTicks++;
    ticker.sleep();
  });
  // Тикер делаем свой, а не из [inner]: только у своего есть [Ticker.dispose],
  // где тикер снимается с общих часов. Взамен `TickerMode` его больше не
  // глушит — поэтому видимость спрашивает [MotionAwareRepeat]: он читает
  // `TickerMode` в `didChangeDependencies` и гасит зарегистрированные
  // контроллеры, пока виджета не видно.
  return ticker;
}

/// Провайдер тикеров для ВЕЧНЫХ декоративных циклов (дыхание свечения,
/// пульсация активного таймера).
///
/// Идёт ровным шагом [_decorStep] (~60 fps) — как и [FpsCapVsync]. Раньше
/// декор шёл раз в 3–6 кадров экрана (~20 fps): экономия была мнимой, потому
/// что кадры всё равно запрашивались каждый vsync, а на 120 Гц это 120
/// кадров в секунду растра при бюджете 8.3 мс. Теперь кадров ровно 60 в
/// секунду, бюджет 16.6 мс, и движение читается даже плавнее прежнего.
///
/// Реже 60 fps намеренно НЕ опускаем: замер (`JankProbe`) считает бюджет по
/// фактическому темпу кадров, и темп ниже ~50 fps откатывает его к 8.3 мс —
/// тогда нормальный кадр в 10 мс выглядит тормозом, а GPU между редкими
/// кадрами сбрасывает частоту и растеризует каждый дороже.
///
/// Частота эффекта при этом не меняется: `AnimationController` берёт значение
/// из симуляции по абсолютному `elapsed` (`animation_controller.dart:939`), а
/// не суммирует приращения кадра.
class AmbientVsync implements TickerProvider {
  AmbientVsync(this._inner);

  final TickerProvider _inner;

  @override
  Ticker createTicker(TickerCallback onTick) {
    assert(
      _inner is! AmbientVsync,
      'AmbientVsync нельзя оборачивать AmbientVsync — фильтр кадра отработает дважды.',
    );
    return _throttledTicker(_inner, onTick);
  }
}

/// Vsync для декоративных циклов, которым мало ~20 fps, но не нужны все
/// 120 Гц экрана: тик идёт не чаще [fps] раз в секунду.
///
/// Зачем: на 120-герцовом телефоне бюджет кадра — 8.3 мс, а растр кадра с
/// анимацией на Mali упирается в 8–11 мс. Полная частота означала «каждый
/// второй-третий кадр не успел» и вечный джанк при неподвижном экране
/// (замер: ПИН-экран, 3950 тормознувших кадров из 9089). На 60 fps бюджет
/// вдвое больше, и те же 8–11 мс укладываются; глаз разницы между 60 и 120
/// на медленном повороте медальона не видит.
///
/// Значение анимации по-прежнему берётся из симуляции по абсолютному
/// `elapsed`, поэтому пропущенные тики не сбивают ни длительность, ни кривую
/// (см. [AmbientVsync]).
class FpsCapVsync implements TickerProvider {
  FpsCapVsync(this._inner, {this.fps = 60});

  final TickerProvider _inner;
  final int fps;

  @override
  Ticker createTicker(TickerCallback onTick) {
    assert(
      _inner is! FpsCapVsync && _inner is! AmbientVsync,
      'FpsCapVsync нельзя оборачивать другим фильтром кадров.',
    );
    final safeFps = fps.clamp(1, 240).toDouble();
    // Allow vsync jitter (e.g. two 16 ms ticks for 30 Hz).
    return _throttledTicker(
      _inner,
      onTick,
      minMicros: (936000 / safeFps).round(),
    );
  }
}

Duration _lastMotion = const Duration(seconds: -1);
Duration _lastScrollMotion = const Duration(seconds: -1);

/// A short renewable window also expires after cancelled page gestures.
void markPageMotion() {
  _lastMotion = SchedulerBinding.instance.currentSystemFrameTimeStamp;
}

/// Листание списка поверх живого фона: декор полностью молчит, пока
/// прокрутка идёт, и просыпается через 90 мс после её конца. Обычный
/// [markPageMotion] лишь разрежает фон (20–30 Гц), а для сетки значков
/// даже такой шаг — лишняя перерисовка всего фона в кадре скролла.
void markScrollMotion() {
  _lastScrollMotion = SchedulerBinding.instance.currentSystemFrameTimeStamp;
}

/// Касание экрана — сигнал декора, что он снова нужен.
///
/// Зовётся из корневого `Listener` (main.dart) на любом нажатии: часы декора
/// гаснут после трёх секунд бездействия, и без этого «разбудить» их было бы
/// некому — фон остался бы замороженным до перезапуска.
void pokeDecorClock() => _DecorClock.poke();

/// Полный стоп декора: тумблер в панели «Плавность».
void setDecorFrozen(bool value) {
  _DecorClock.setFrozen(value);
  _decorFrozenNotifier.value = value;
}

final _decorFrozenNotifier = ValueNotifier<bool>(false);

/// Explicit user freeze for bounded animations that must not use the idle
/// clock: snapping halfway through an entrance or settle is visible.
ValueListenable<bool> get decorFrozenChanges => _decorFrozenNotifier;

bool get decorFrozen => _DecorClock.frozen;
