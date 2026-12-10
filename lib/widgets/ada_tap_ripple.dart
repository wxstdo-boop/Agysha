import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/design_tokens.dart';
import '../utils/motion_prefs.dart';

/// Отклик на касание внутри Ады: из-под пальца расходится мягкая
/// полупрозрачная КРАСНАЯ капля — заливка с плавным разлётом и тонкое
/// кольцо по её кромке.
///
/// Это не «HUD-эффект» темы IT-шника (пиксели, скобки, глитч): здесь нет
/// ни одной прямой линии и ни одного квадрата — только круги, поэтому
/// касание читается как капля под пальцем, а не как сбой экрана.
///
/// Слой ничего не перехватывает: [Listener] с translucent получает событие
/// и пропускает его дальше по дереву, а весь рисунок лежит в
/// [IgnorePointer]. Тикер крутится только пока на экране есть капли.
class AdaTapRipple extends StatefulWidget {
  const AdaTapRipple({super.key});

  @override
  State<AdaTapRipple> createState() => _AdaTapRippleState();
}

class _AdaTapRippleState extends State<AdaTapRipple>
    with SingleTickerProviderStateMixin {
  static const Duration _life = Duration(milliseconds: 760);
  static const int _maxDrops = 10;

  final List<_Drop> _drops = <_Drop>[];
  final ValueNotifier<double> _now = ValueNotifier<double>(0);
  late final Ticker _ticker;

  /// Время идёт от тикера, а не от стенны́х часов: так шкала капель
  /// совпадает с кадрами и на устройстве, и в тестах (иначе тикер жил бы
  /// по реальным секундам и не гас в прогоне с поддельными часами).
  double _t = 0;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _reduceMotion = MotionPrefs.shouldReduceMotion;
    _ticker = createTicker(_tick);
  }

  void _tick(Duration elapsed) {
    _t = elapsed.inMicroseconds / 1000000.0;
    _now.value = _t;
    final life = _life.inMilliseconds / 1000.0;
    _drops.removeWhere((d) => _t - d.born > life);
    if (_drops.isEmpty && _ticker.isActive) _ticker.stop();
  }

  void _spawn(PointerDownEvent event) {
    if (_reduceMotion) return;
    if (!_ticker.isActive) {
      // Отсчёт с нуля: старые капли (если остались
      // от прошлого запуска) уже погасли — их отсчёт был бы отрицательным.
      _drops.clear();
      _t = 0;
      _ticker.start();
    }
    _drops.add(_Drop(pos: event.localPosition, born: _t));
    if (_drops.length > _maxDrops) _drops.removeAt(0);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // SizedBox.expand обязателен: в Stack слой не Positioned, и CustomPaint
    // без ребёнка получил бы нулевой размер — Listener слушал бы одну точку.
    return SizedBox.expand(
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _spawn,
        child: IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(painter: _AdaRipplePainter(_drops, _now)),
          ),
        ),
      ),
    );
  }
}

class _Drop {
  final Offset pos;
  final double born;

  const _Drop({required this.pos, required this.born});
}

class _AdaRipplePainter extends CustomPainter {
  final List<_Drop> drops;
  final ValueListenable<double> now;

  _AdaRipplePainter(this.drops, this.now) : super(repaint: now);

  static const double _life = 0.76;
  static const Color _red = BrandColors.blood;

  @override
  void paint(Canvas canvas, Size size) {
    final t = now.value;
    for (final d in drops) {
      final age = t - d.born;
      if (age < 0 || age > _life) continue;
      final p = (age / _life).clamp(0.0, 1.0);
      _paintDrop(canvas, d.pos, p);
      _paintRing(canvas, d.pos, p);
    }
  }

  /// Капля: заливка быстро разливается и медленно тает, край мягкий —
  /// поэтому она читается как цветное пятно под пальцем, а не как кружок.
  void _paintDrop(Canvas canvas, Offset pos, double p) {
    final grow = Curves.easeOutCubic.transform(p);
    final radius = 5 + 34 * grow;
    final fade = math.pow(1 - p, 1.6).toDouble();
    if (radius <= 1 || fade <= 0) return;
    final rect = Rect.fromCircle(center: pos, radius: radius);
    canvas.drawCircle(
      pos,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _red.withValues(alpha: 0.14 * fade),
            _red.withValues(alpha: 0.065 * fade),
            _red.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(rect),
    );
  }

  /// Кольцо идёт следом за каплей и гаснет чуть раньше: получается
  /// «двойная волна», но без жёсткой обводки — тонкая и полупрозрачная.
  void _paintRing(Canvas canvas, Offset pos, double p) {
    final grow = Curves.easeOut.transform(p);
    final radius = 8 + 40 * grow;
    final fade = (1 - p) * (1 - p);
    canvas.drawCircle(
      pos,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 + 0.8 * (1 - p)
        ..color = _red.withValues(alpha: 0.11 * fade),
    );
  }

  @override
  bool shouldRepaint(covariant _AdaRipplePainter old) => false;
}
