import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import '../utils/spring_math.dart';

const sectionStiffness = 210.0;
const sectionTolerance = Tolerance(distance: .055, velocity: 1);

/// A finite landing for both swipes and the section rail. In normalized
/// time the velocity is (1-u)^2 * (s + 4*(3-s)*u). For 0 <= s <= 3
/// it never reverses, and velocity and acceleration both reach zero.
class _SectionLanding extends Simulation {
  _SectionLanding(
    this.start,
    this.end,
    double velocity,
    double pages, {
    bool dock = false,
  }) {
    final distance = pages.abs();
    // A dock press has much less finger travel than a page swipe.
    // Give that amplified movement more time, including the final snap.
    final first = math.sqrt(math.min(distance, 1.0));
    final extra = (distance - 1).clamp(0.0, 3.0);
    duration = dock
        ? .24 + .20 * first + .08 * extra
        : .14 + .16 * first + .045 * extra;
    if (start == end) {
      duration = 0;
      slope = 0;
      return;
    }
    final speed = velocity / (end - start);
    // Shorten fast flings before limiting their initial speed. Allow a
    // short reversal when the user changes destination mid-flight.
    if (speed > 0) {
      duration = math.min(duration, math.max(dock ? .22 : .11, 2.2 / speed));
    }
    slope = (speed * duration).clamp(-1.0, 3.0);
  }

  final double start, end;
  late final double slope;
  late double duration;

  @override
  double x(double time) {
    if (isDone(time)) return end;
    final u = time / duration;
    final r = 1 - u;
    return end - (end - start) * r * r * r * (1 + (3 - slope) * u);
  }

  @override
  double dx(double time) {
    if (isDone(time)) return 0;
    final u = time / duration;
    return (end - start) /
        duration *
        (1 - u) *
        (1 - u) *
        (slope + 4 * (3 - slope) * u);
  }

  @override
  bool isDone(double time) => time >= duration;
}

/// Preserve Flutter's directional page choice and native edge bounce.
class SectionPagePhysics extends BouncingScrollPhysics {
  const SectionPagePhysics({super.parent});

  @override
  SectionPagePhysics applyTo(ScrollPhysics? ancestor) =>
      SectionPagePhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final width = position.viewportDimension;
    if (width <= 0 ||
        position.outOfRange ||
        (position.pixels <= position.minScrollExtent && velocity <= 0) ||
        (position.pixels >= position.maxScrollExtent && velocity >= 0)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final page = position.pixels / width;
    final bias = velocity.abs() > toleranceFor(position).velocity
        ? .5 * velocity.sign
        : 0.0;
    final target = ((page + bias).round() * width).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final gap = target - position.pixels;
    if (gap.abs() < .000001) return null;
    return _SectionLanding(position.pixels, target, velocity, gap / width);
  }
}

/// Плавное доведение карусели до страницы С СОХРАНЕНИЕМ СКОРОСТИ.
///
/// `PageController.animateToPage` при повторном вызове стартует анимацию
/// заново — с нулевой скоростью. Если быстро тапать по двум пунктам, каждый
/// тап обнуляет уже набранную скорость: карусель «заедает» — сначала почти
/// не двигается, потом снова разгоняется (то самое «едет по чуть-чуть»).
///
/// Здесь положение ведёт пружина: новый тап лишь МЕНЯЕТ ЦЕЛЬ, а движение
/// продолжается с текущей скоростью. Частые тапы по двум пунктам выглядят
/// как один мягкий доворот без рывков и заеданий.
///
/// Жёсткость и демпфирование настраиваются ([stiffness], [dampingRatio]):
/// карусель категорий хочет упруго и быстро, главная таблетка разделов —
/// мягче и медленнее.
class PageSpring {
  PageSpring({
    required TickerProvider vsync,
    required this.controller,
    double stiffness = 300,
    double dampingRatio = 0.92,
    this.pixelTolerance,
    this.onSettled,
  }) : _stiffness = stiffness,
       _damping = 2 * math.sqrt(stiffness) * dampingRatio {
    _ticker = vsync.createTicker(_tick);
  }

  final PageController controller;
  final Tolerance? pixelTolerance;
  final VoidCallback? onSettled;
  late final Ticker _ticker;

  /// Жёсткость (больше — быстрее разгон и короче «хвост») и демпфирование
  /// (1.0 — без отскока, меньше — с мягкой отдачей на финише).
  final double _stiffness;
  final double _damping;

  double _pos = 0; // текущая (дробная) страница, которую ведёт пружина
  double _vel = 0; // скорость, страниц в секунду
  double _target = 0;
  double _max = double.infinity;
  Duration _last = Duration.zero;

  /// Остаток, который уже не видно, доводим одним кадром. Порог МАЛЕНЬКИЙ:
  /// раньше 0.006 страницы (~2.5 px) докидывались одним кадром — на финише
  /// тап-перехода это читалось как «чуть дёрнуло». Теперь остаток <1 px.
  static const double _settlePos = 0.0015;
  static const double _settleVel = 0.03;

  _SpringScroll? _scroll;
  _SectionLanding? _landing;
  double _landingTime = 0;
  bool _tracking = false;
  bool get isRunning => _ticker.isActive || _scroll != null;

  void to(double page, {double? maxPage, bool tracking = false}) {
    if (!controller.hasClients) return;
    if (maxPage != null) _max = maxPage;
    final next = page.clamp(0.0, _max);
    if (!tracking && _landing != null && next == _target) return;
    _target = next;
    if (_tracking && !tracking && pixelTolerance == null) {
      // Preserve the release velocity without overshooting a nearby tab.
      final limit = (_target - _pos).abs() * math.sqrt(_stiffness);
      _vel = _vel.clamp(-limit, limit);
    }
    if (_tracking && !tracking && _vel * (_target - _pos) < 0) {
      // A slow release short of the midpoint must not coast past it.
      _vel = 0;
    }
    if (tracking && !_tracking) _vel = 0;
    _tracking = tracking;
    if (!_ticker.isActive) {
      final current = controller.page;
      if (current != null && current.isFinite) _pos = current;
      _vel = 0;
      _last = Duration.zero;
      _ticker.start();
    }
    _landingTime = 0;
    _landing = !tracking && pixelTolerance != null
        ? _SectionLanding(_pos, _target, _vel, _target - _pos, dock: true)
        : null;
  }

  void _detach() {
    _scroll = null;
    _tracking = false;
    _landing = null;
    if (_ticker.isActive) _ticker.stop();
    _vel = 0;
  }

  void stop() {
    _scroll?.delegate.goIdle();
    _detach();
  }

  void _tick(Duration elapsed) {
    if (!controller.hasClients || !controller.position.hasContentDimensions) {
      stop();
      onSettled?.call();
      return;
    }
    // A single activity owns the entire gesture, including retargets.
    // Flutter disposes it when a real swipe takes over.
    if (_scroll == null) {
      final position = controller.position as ScrollPositionWithSingleContext;
      _scroll = _SpringScroll(position, _detach);
      position.beginActivity(_scroll);
    }

    // Длинный кадр (просадка, возврат из фона) интегрируем МЕЛКИМИ шагами,
    // а не обрезаем до 32 мс: иначе анимация отстаёт от реального времени
    // и после редкого кадра ещё секунду «доползает» до цели. Суммарный
    // отрезок ограничен 1 с, чтобы после долгой паузы не проскочить цель.
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 1.0);
    _last = elapsed;
    final landing = _landing;
    if (landing != null) {
      // A missed frame must not advance several tenths of a page at once.
      // Keep ordinary 30–120 Hz timing and honour long lifecycle pauses.
      _landingTime += dt >= .25 ? dt : math.min(dt, 1 / 30);
      _pos = landing.x(_landingTime);
      _vel = landing.dx(_landingTime);
    } else if (_tracking || _damping == 2 * math.sqrt(_stiffness)) {
      var omega = math.sqrt(_stiffness);
      if (_tracking) {
        // A distant press must not throw several pages across the screen
        // in a few frames. Local tracking stays responsive. On reversal
        // discard momentum pointing away from the latest finger position.
        final gap = _target - _pos;
        // Short travel responds quickly. Across a whole page reduce the
        // peak speed so the content does not race past the moving finger.
        omega = 32 / math.sqrt(1 + 8 * gap * gap);
        final maxSpeed = omega * gap.abs();
        _vel = _vel * gap <= 0 ? 0 : _vel.clamp(-maxSpeed, maxSpeed);
      }
      final step = criticallyDampedStep(
        value: _pos,
        velocity: _vel,
        target: _target,
        omega: omega,
        dt: _tracking ? math.min(dt, .025) : dt,
      );
      _pos = step.value;
      _vel = step.velocity;
    } else {
      const h = 0.004;
      var left = dt;
      while (left > 0) {
        final step = left < h ? left : h;
        final a = _stiffness * (_target - _pos) - _damping * _vel;
        _vel += a * step;
        _pos += _vel * step;
        left -= step;
      }
    }
    if (_pos < 0) {
      _pos = 0;
      if (_vel < 0) _vel = 0;
    } else if (_pos > _max) {
      _pos = _max;
      if (_vel > 0) _vel = 0;
    }
    final pos = controller.position;
    final extent = pos.viewportDimension * controller.viewportFraction;
    final tolerance = pixelTolerance;
    final arrived = landing != null
        ? landing.isDone(_landingTime)
        : tolerance != null
        ? (_target - _pos).abs() * extent < tolerance.distance &&
              _vel.abs() * extent < tolerance.velocity
        : (_target - _pos).abs() < _settlePos && _vel.abs() < _settleVel;
    if (arrived) _pos = _target;
    final delta = (_pos - (controller.page ?? _pos)) * extent;
    if (delta.abs() > 0.00001) {
      _scroll!.delegate.setPixels(
        (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent),
      );
    }
    if (arrived && _scroll != null) {
      // Keep ownership during a pause under the finger, without ticking.
      if (_tracking) {
        _ticker.stop();
      } else {
        stop();
        onSettled?.call();
      }
    }
  }

  void dispose() {
    _scroll?.onEnd = null;
    _ticker.dispose();
  }
}

class _SpringScroll extends ScrollActivity {
  _SpringScroll(super.delegate, this.onEnd);
  VoidCallback? onEnd;

  @override
  bool get shouldIgnorePointer => false;
  @override
  bool get isScrolling => true;
  @override
  double get velocity => 0;

  @override
  void dispose() {
    onEnd?.call();
    super.dispose();
  }
}
