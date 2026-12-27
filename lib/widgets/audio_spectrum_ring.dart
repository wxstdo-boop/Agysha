import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';

/// Тонкий орбитальный обод вокруг аватара, пока играет музыка.
///
/// Не эквалайзер: одна серебряная дуга, встречная нить и фиолетовая
/// искра. Появление и уход едут одной кривой, без рывка на первом кадре.
class AudioSpectrumRing extends StatefulWidget {
  final double radius;
  final bool playing;
  final Widget child;

  const AudioSpectrumRing({
    super.key,
    required this.radius,
    required this.playing,
    required this.child,
  });

  @override
  State<AudioSpectrumRing> createState() => _AudioSpectrumRingState();
}

class _AudioSpectrumRingState extends State<AudioSpectrumRing>
    with TickerProviderStateMixin, MotionAwareRepeat {
  late final AnimationController _phase;
  late final AnimationController _fade;
  late final Listenable _repaint;

  @override
  void initState() {
    super.initState();
    // Обратная связь проигрывания, не фон. Свой vsync, чтобы заморозка
    // декора не бросала кольцо на середине вспышки.
    _phase = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 9000),
    );
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
      value: widget.playing && !motionPaused ? 1 : 0,
    );
    _repaint = Listenable.merge([_phase, _fade]);
    _fade.addStatusListener(_onFade);
    watchMotion();
    _sync();
  }

  @override
  void didUpdateWidget(covariant AudioSpectrumRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _sync();
  }

  @override
  void onMotionChanged() => _sync();

  void _sync() {
    if (motionPaused) {
      _phase.stop();
      _fade.value = 0;
      return;
    }
    if (widget.playing) {
      if (!_phase.isAnimating) _phase.repeat();
      if (!_fade.isForwardOrCompleted) _fade.forward();
    } else if (_fade.isForwardOrCompleted) {
      _fade.reverse();
    }
  }

  void _onFade(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) _phase.stop();
  }

  @override
  void dispose() {
    _fade.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final metal = Color.lerp(
      const Color(0xFFD7DCE4),
      cs.onSurface,
      dark ? 0.16 : 0.30,
    )!;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Positioned(
          left: -16,
          top: -16,
          right: -16,
          bottom: -16,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _OrbitRingPainter(
                phase: _phase,
                visibility: _fade,
                repaint: _repaint,
                metal: metal,
                spark: const Color(0xFF8B5CFF),
                radius: widget.radius,
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _OrbitRingPainter extends CustomPainter {
  final Animation<double> phase;
  final Animation<double> visibility;
  final Color metal;
  final Color spark;
  final double radius;

  _OrbitRingPainter({
    required this.phase,
    required this.visibility,
    required Listenable repaint,
    required this.metal,
    required this.spark,
    required this.radius,
  }) : super(repaint: repaint);

  static const double _tau = math.pi * 2;

  @override
  void paint(Canvas canvas, Size size) {
    if (visibility.value <= 0.001) return;
    final t = Curves.easeInOutCubic.transform(visibility.value);
    final spin = phase.value * _tau;
    final c = Offset(size.width / 2, size.height / 2);
    final r = radius + 5;

    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..color = spark.withValues(alpha: 0.10 * t)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.4);
    canvas.drawCircle(c, r, halo);

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..color = metal.withValues(alpha: 0.62 * t);
    canvas.drawCircle(c, r, ring);

    final hair = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = Colors.white.withValues(alpha: 0.30 * t);
    canvas.drawCircle(c, r - 2.6, hair);

    void arc(double start, double sweep, double width, Color color, double a) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width
        ..color = color.withValues(alpha: a * t);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        start,
        sweep,
        false,
        paint,
      );
    }

    arc(spin, 1.35, 2.5, spark, 0.95);
    arc(spin + 0.22, 0.48, 1.15, metal, 0.70);
    arc(-spin * 0.62 + 0.8, 0.62, 1.2, metal, 0.36);

    final head = Offset(
      c.dx + r * math.cos(spin + 1.35),
      c.dy + r * math.sin(spin + 1.35),
    );
    canvas.drawCircle(
      head,
      2.1,
      Paint()..color = spark.withValues(alpha: 0.35 * t),
    );
    canvas.drawCircle(
      head,
      1.35,
      Paint()..color = Colors.white.withValues(alpha: 0.88 * t),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitRingPainter old) =>
      old.phase != phase ||
      old.visibility != visibility ||
      old.radius != radius ||
      old.metal != metal ||
      old.spark != spark;
}
