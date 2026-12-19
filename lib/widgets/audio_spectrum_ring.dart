import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';

/// Деликатный, ультра-плавный неоновый аудиоспектр вокруг аватара в профиле.
///
/// Улучшения:
/// - Тонкие микро-лучи (44 радиальные полоски, stroke 1.6 px, деликатная высота до 6.5 px).
/// - Плавный вход и выход: [AnimationController] плавного перехода разгоняет и
///   схлопывает лучи при старте/паузе музыки без резких рывков.
/// - Непрерывные гармонические синусоиды без резких изломов (без жестких .abs() пиков).
/// - Обновляется только слой спектра, без перестройки аватара или раскладки.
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
  late final AnimationController _phaseController;
  late final AnimationController _playTransition;
  late final Listenable _repaint;

  @override
  void initState() {
    super.initState();
    // This ring is playback feedback, not decorative background. Use the
    // normal vsync so idle freeze doesn't strand it mid-pulse.
    _phaseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5600),
    );
    _playTransition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
      value: widget.playing && !motionPaused ? 1 : 0,
    );
    _repaint = Listenable.merge([_phaseController, _playTransition]);
    _playTransition.addStatusListener(_onVisibilityChanged);
    watchMotion();
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant AudioSpectrumRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _syncPlayback();
  }

  @override
  void onMotionChanged() => _syncPlayback();

  void _syncPlayback() {
    if (motionPaused) {
      // Offscreen/background: don't tick and don't catch up on resume.
      _phaseController.stop();
      _playTransition.value = 0;
      return;
    }
    if (widget.playing) {
      if (!_phaseController.isAnimating) _phaseController.repeat();
      if (!_playTransition.isForwardOrCompleted) _playTransition.forward();
    } else if (_playTransition.isForwardOrCompleted) {
      // Keep the wave moving until its fade has reached zero.
      _playTransition.reverse();
    }
  }

  void _onVisibilityChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) _phaseController.stop();
  }

  @override
  void dispose() {
    _playTransition.dispose();
    _phaseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Positioned(
          // Give the outward rays their own paint bounds around the avatar.
          left: -12,
          top: -12,
          right: -12,
          bottom: -12,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _DelicateSpectrumPainter(
                phase: _phaseController,
                visibility: _playTransition,
                repaint: _repaint,
                primaryColor: colors.primary,
                secondaryColor: colors.secondary,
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

class _DelicateSpectrumPainter extends CustomPainter {
  final Animation<double> phase;
  final Animation<double> visibility;
  final Color primaryColor;
  final Color secondaryColor;
  final double radius;

  _DelicateSpectrumPainter({
    required this.phase,
    required this.visibility,
    required Listenable repaint,
    required this.primaryColor,
    required this.secondaryColor,
    required this.radius,
  }) : super(repaint: repaint);

  static const int _barCount = 44;
  static const double _tau = math.pi * 2;

  final Paint _barPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.6;

  final Paint _glowPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 3.0;

  final Paint _auraPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    if (visibility.value <= 0.001) return;
    final playFactor = Curves.easeInOutCubic.transform(visibility.value);
    final progress = this.phase.value;
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = radius + 3.0;
    final phase = progress * _tau;

    // Мягкая фоновая неоновая аура (плавно нарастает при playFactor)
    if (playFactor > 0.01) {
      final pulse = math.sin(phase * 2.0) * 1.5;
      final auraRadius = baseRadius + 1.5 + pulse;
      _auraPaint.color = primaryColor.withValues(alpha: 0.15 * playFactor);
      canvas.drawCircle(center, auraRadius, _auraPaint);
    }

    for (var i = 0; i < _barCount; i++) {
      final angle = (i / _barCount) * _tau - math.pi / 2;

      // Плавная органическая интерполяция волн: частоты — строгие целые
      // множители (2.0), что гарантирует 100% математическую непрерывность f(0) == f(1)
      // без резких рывков при смене циклов
      final w1 = (math.sin(phase * 2.0 + i * 0.45) + 1.0) * 0.5;
      final w2 = (math.cos(phase * 2.0 - i * 0.35) + 1.0) * 0.5;
      final wave = w1 * 0.62 + w2 * 0.38;

      // Деликатный размер: плавный вход и схлопывание в 0
      final dynamicHeight = wave * 4.4 * playFactor;
      final height = 0.6 * playFactor + dynamicHeight;

      final rInner = baseRadius;
      final rOuter = baseRadius + height;

      final cosA = math.cos(angle);
      final sinA = math.sin(angle);

      final p1 = Offset(center.dx + rInner * cosA, center.dy + rInner * sinA);
      final p2 = Offset(center.dx + rOuter * cosA, center.dy + rOuter * sinA);

      // Непрерывный замкнутый цветовой цикл
      final colorFraction = (i / _barCount + progress * 1.0) % 1.0;
      final barColor = Color.lerp(
        primaryColor,
        secondaryColor,
        (math.sin(colorFraction * _tau) + 1.0) * 0.5,
      )!;

      final alpha = (0.22 + 0.78 * (0.35 + wave * 0.65)) * playFactor;
      _barPaint.color = barColor.withValues(alpha: alpha.clamp(0.0, 1.0));

      if (playFactor > 0.25 && dynamicHeight > 2.0) {
        _glowPaint.color = barColor.withValues(alpha: 0.20 * playFactor);
        canvas.drawLine(p1, p2, _glowPaint);
      }

      canvas.drawLine(p1, p2, _barPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _DelicateSpectrumPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.visibility != visibility ||
        oldDelegate.radius != radius ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor;
  }
}
