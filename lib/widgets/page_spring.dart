import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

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
    this.onSettled,
  }) : _stiffness = stiffness,
       _damping = 2 * math.sqrt(stiffness) * dampingRatio {
    _ticker = vsync.createTicker(_tick);
  }

  final PageController controller;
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
    final stiffness = _tracking ? 420.0 : _stiffness;
    final damping = _tracking ? 2 * math.sqrt(stiffness) * 1.05 : _damping;
    // Длинный кадр (просадка, возврат из фона) интегрируем МЕЛКИМИ шагами,
    // а не обрезаем до 32 мс: иначе анимация отстаёт от реального времени
    // и после редкого кадра ещё секунду «доползает» до цели. Суммарный
    // отрезок ограничен 1 с, чтобы после долгой паузы не проскочить цель.
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 1.0);
    _last = elapsed;
    const h = 0.004;
    var left = dt;
    while (left > 0) {
      final step = left < h ? left : h;
      final a = stiffness * (_target - _pos) - damping * _vel;
      _vel += a * step;
      _pos += _vel * step;
      left -= step;
    }
    if (_pos < 0) {
      _pos = 0;
      if (_vel < 0) _vel = 0;
    } else if (_pos > _max) {
      _pos = _max;
      if (_vel > 0) _vel = 0;
    }
    final arrived =
        (_target - _pos).abs() < _settlePos && _vel.abs() < _settleVel;
    if (arrived) _pos = _target;
    final pos = controller.position;
    final extent = pos.viewportDimension * controller.viewportFraction;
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
