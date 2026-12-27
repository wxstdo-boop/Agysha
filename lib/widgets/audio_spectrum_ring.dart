import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';

/// Стеклянные палочки вокруг аватара, пока играет музыка.
///
/// Тот же приём, что у нити к кружку: широкое фиолетовое свечение,
/// тонкое ядро и блик. Высота дышит синусом и сходится на границе цикла,
/// поэтому нет рывка. Это не спиннер и не золотые лучи.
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
      duration: const Duration(milliseconds: 8400),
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
              painter: _GlassBarsPainter(
                phase: _phase,
                visibility: _fade,
                repaint: _repaint,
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

class _GlassBarsPainter extends CustomPainter {
  final Animation<double> phase;
  final Animation<double> visibility;
  final double radius;

  _GlassBarsPainter({
    required this.phase,
    required this.visibility,
    required Listenable repaint,
    required this.radius,
  }) : super(repaint: repaint);

  static const int _bars = 28;
  static const double _tau = math.pi * 2;

  final Paint _glow = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 3.1
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6);

  final Paint _core = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.15;

  final Paint _hair = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 0.45;

  @override
  void paint(Canvas canvas, Size size) {
    if (visibility.value <= 0.001) return;
    final play = Curves.easeInOutCubic.transform(visibility.value);
    final spin = phase.value * _tau;
    final c = Offset(size.width / 2, size.height / 2);
    final base = radius + 3.4;

    canvas.drawCircle(
      c,
      base + 1.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = const Color(0xFF8B5CFF).withValues(alpha: 0.10 * play)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    for (var i = 0; i < _bars; i++) {
      final angle = (i / _bars) * _tau - math.pi / 2;
      final w1 = (math.sin(spin * 2 + i * 0.62) + 1) * 0.5;
      final w2 = (math.sin(spin * 3 - i * 0.41) + 1) * 0.5;
      final w3 = (math.sin(spin + i * 0.2) + 1) * 0.5;
      final wave = w1 * 0.48 + w2 * 0.34 + w3 * 0.18;
      final height = (0.55 + wave * 4.1) * play;
      final cosA = math.cos(angle);
      final sinA = math.sin(angle);
      final p1 = Offset(c.dx + base * cosA, c.dy + base * sinA);
      final p2 = Offset(
        c.dx + (base + height) * cosA,
        c.dy + (base + height) * sinA,
      );
      final ink = Color.lerp(
        const Color(0xFFE7E0FF),
        const Color(0xFF7C3AED),
        0.25 + wave * 0.75,
      )!;
      _glow.color = const Color(0xFF8B5CFF).withValues(
        alpha: (0.10 + 0.16 * wave) * play,
      );
      _core.color = ink.withValues(alpha: (0.28 + 0.42 * wave) * play);
      canvas.drawLine(p1, p2, _glow);
      canvas.drawLine(p1, p2, _core);
      if (wave > 0.62) {
        _hair.color = Colors.white.withValues(alpha: 0.28 * play * wave);
        canvas.drawLine(p1, p2, _hair);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GlassBarsPainter old) =>
      old.phase != phase || old.visibility != visibility || old.radius != radius;
}
