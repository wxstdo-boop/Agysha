import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';

/// Мягкий ореол вокруг аватара, пока играет музыка.
///
/// Не спиннер: широкое стекло дышит синусом, а длинный хвост света
/// едет с постоянной скоростью и растворяется, без точки и без рывка.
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
    _phase = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 14000),
    );
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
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
      const Color(0xFFE4E7EE),
      cs.onSurface,
      dark ? 0.12 : 0.22,
    )!;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Positioned(
          left: -18,
          top: -18,
          right: -18,
          bottom: -18,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _HaloPainter(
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

class _HaloPainter extends CustomPainter {
  final Animation<double> phase;
  final Animation<double> visibility;
  final Color metal;
  final Color spark;
  final double radius;

  _HaloPainter({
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
    final breath = 0.5 - 0.5 * math.cos(spin * 2);
    final c = Offset(size.width / 2, size.height / 2);
    final r = radius + 4.5 + breath * 0.7;

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..color = spark.withValues(alpha: (0.045 + 0.035 * breath) * t)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = metal.withValues(alpha: 0.22 * t),
    );

    const segments = 22;
    const tail = 2.15;
    for (var i = 0; i < segments; i++) {
      final u = i / segments;
      final fade = math.pow(1 - u, 1.7).toDouble();
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 0.8 + 1.7 * (1 - u)
        ..color = Color.lerp(metal, spark, (1 - u) * 0.85)!.withValues(
          alpha: 0.42 * fade * t,
        );
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        spin - u * tail,
        tail / segments + 0.035,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HaloPainter old) =>
      old.phase != phase ||
      old.visibility != visibility ||
      old.radius != radius ||
      old.metal != metal ||
      old.spark != spark;
}
