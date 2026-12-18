import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import '../utils/spring_math.dart';

const sectionStiffness = 210.0;
const sectionTolerance = Tolerance(distance: .055, velocity: 1);

/// The home pages fill the viewport. Keep Flutter's directional page choice
/// but limit release speed to what a critical spring can absorb without
/// passing the target and coming back. Preserve native bounce at the edges.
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
    final limit = gap.abs() * math.sqrt(sectionStiffness);
    return ScrollSpringSimulation(
      SpringDescription.withDampingRatio(mass: 1, stiffness: sectionStiffness),
      position.pixels,
      target,
      velocity.clamp(-limit, limit),
      tolerance: sectionTolerance,
    );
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
  bool _tracking = false;
  bool get isRunning => _ticker.isActive || _scroll != null;

  void to(double page, {double? maxPage, bool tracking = false}) {
    if (!controller.hasClients) return;
    if (maxPage != null) _max = maxPage;
    _target = page.clamp(0.0, _max);
    if (_tracking && !tracking) {
      // Preserve the release velocity without overshooting a nearby tab.
      final limit = (_target - _pos).abs() * math.sqrt(_stiffness);
      _vel = _vel.clamp(-limit, limit);
    }
    _tracking = tracking;
    if (!_ticker.isActive) {
      final current = controller.page;
      if (current != null && current.isFinite) _pos = current;
      _vel = 0;
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _detach() {
    _scroll = null;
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
    if (_tracking || _damping == 2 * math.sqrt(_stiffness)) {
      // Short tracking time constant under the finger. Use the same
      // continuous solution as swipe physics once the target is committed.
      final step = criticallyDampedStep(
        value: _pos,
        velocity: _vel,
        target: _target,
        omega: _tracking ? 40 : math.sqrt(_stiffness),
        dt: dt,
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
    final arrived = tolerance != null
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
