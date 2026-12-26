import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/design_tokens.dart';
import '../utils/motion_prefs.dart';

/// Мягкая подсветка непосредственно под пальцем. Это не блик
/// клавиши: её PressScale и тактильный отклик работают отдельно.
class AdaTapRipple extends StatefulWidget {
  const AdaTapRipple({super.key, required this.child});

  final Widget child;

  @override
  State<AdaTapRipple> createState() => _AdaTapRippleState();
}

class _AdaTapRippleState extends State<AdaTapRipple>
    with SingleTickerProviderStateMixin {
  static const Duration _life = Duration(milliseconds: 360);
  static const int _maxDrops = 3;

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
    _ticker = createTicker(_tick);
  }

  void _tick(Duration elapsed) {
    _t = elapsed.inMicroseconds / 1000000.0;
    final life = _life.inMilliseconds / 1000.0;
    _drops.removeWhere((d) => _t - d.born > life);
    _now.value = _t;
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
    _drops.removeWhere((d) => (d.pos - event.localPosition).distance < 23);
    _drops.add(
      _Drop(pointer: event.pointer, pos: event.localPosition, born: _t),
    );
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
    _reduceMotion =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    // Listener — предок элементов управления, а не конкурирующий слой
    // Stack. Касание доходит и до него, и до кнопки, в том числе в звонке.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _spawn,
      onPointerMove: (event) {
        // Once the touch turns into a scroll, retire its full-screen effect.
        _drops.removeWhere(
          (drop) =>
              drop.pointer == event.pointer &&
              (event.localPosition - drop.pos).distanceSquared > 100,
        );
      },
      child: ClipRect(
        child: Stack(
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(painter: _AdaRipplePainter(_drops, _now)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Drop {
  final int pointer;
  final Offset pos;
  final double born;

  const _Drop({required this.pointer, required this.pos, required this.born});
}

class _AdaRipplePainter extends CustomPainter {
  final List<_Drop> drops;
  final ValueListenable<double> now;

  _AdaRipplePainter(this.drops, this.now) : super(repaint: now);

  static final double _life = _AdaTapRippleState._life.inMilliseconds / 1000.0;
  static const Color _red = BrandColors.blood;
  static const Color _glint = Color(0xFFEE8797);

  @override
  void paint(Canvas canvas, Size size) {
    final t = now.value;
    for (final d in drops) {
      final age = t - d.born;
      if (age < 0 || age > _life) continue;
      final p = (age / _life).clamp(0.0, 1.0);
      _paintDrop(canvas, d.pos, p);
    }
  }

  // Скруглённая стеклянная капля, не идеальный круг: широкое основание
  // и мягкий изгиб вверх. Единичный контур масштабируется вместе с бликом.
  static final _dropShape = Path()
    ..moveTo(-0.19, -1.02)
    ..cubicTo(0.26, -1.12, 0.77, -0.75, 0.93, -0.33)
    ..cubicTo(1.13, 0.18, 0.88, 0.75, 0.41, 0.94)
    ..cubicTo(-0.04, 1.12, -0.66, 0.94, -0.9, 0.52)
    ..cubicTo(-1.16, 0.06, -0.95, -0.47, -0.66, -0.76)
    ..cubicTo(-0.5, -0.93, -0.34, -0.99, -0.19, -1.02)
    ..close();
  static const _unit = Rect.fromLTRB(-1, -1, 1, 1);

  void _paintDrop(Canvas canvas, Offset pos, double p) {
    const crest = 0.15;
    final glow = p < crest
        ? Curves.easeOutCubic.transform(p / crest)
        : 1 - Curves.easeOutQuad.transform((p - crest) / (1 - crest));
    if (glow <= 0) return;
    final radius = 8.5 + 14 * Curves.easeOutCubic.transform(p);
    canvas
      ..save()
      ..translate(pos.dx, pos.dy)
      ..rotate(-0.22 + 0.28 * Curves.easeOut.transform(p))
      ..scale(radius, radius)
      ..drawPath(
        _dropShape,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0.10, 0.09),
            radius: 0.94,
            colors: [
              _glint.withValues(alpha: 0.071 * glow),
              _red.withValues(alpha: 0.057 * glow),
              _red.withValues(alpha: 0),
            ],
            stops: const [0, 0.56, 1],
          ).createShader(_unit),
      )
      // Маленький отражённый блик в верхней части даёт ощущение объёма.
      // Его растушёвка доходит до нуля задолго до контура.
      ..drawPath(
        _dropShape,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.29, -0.36),
            radius: 0.45,
            colors: [
              const Color(0xFFFFB8C2).withValues(alpha: 0.076 * glow),
              _glint.withValues(alpha: 0.024 * glow),
              _glint.withValues(alpha: 0),
            ],
            stops: const [0, 0.54, 1],
          ).createShader(_unit),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _AdaRipplePainter old) => false;
}
