import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';
import 'press_scale.dart';

class AdaSpaceBackdrop extends StatelessWidget {
  const AdaSpaceBackdrop({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        painter: _AdaBlackHolePainter(
          Theme.of(context).brightness == Brightness.dark,
          chat: true,
        ),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

Offset _blackHoleCenter(Size size) =>
    Offset(size.width * .79, size.height * .19);
double _blackHoleRadius(Size size) => size.shortestSide * .054;

class _AdaBlackHolePainter extends CustomPainter {
  _AdaBlackHolePainter(this.dark, {this.chat = false});
  final bool chat;

  final bool dark;

  // Keep the black hole in neutral ink, even in a strongly tinted theme.
  Color get _diskInk =>
      dark ? const Color(0xFF9A9A9A) : const Color(0xFF525252);
  Color get _diskHighlight =>
      dark ? const Color(0xFFBBBBBB) : const Color(0xFF3F3F3F);
  // Shade the actual backdrop instead of laying a nearly opaque disk over
  // it. Black at low alpha can only darken; the feathered edge keeps the
  // core discreet over both the chat surface and the call gradient.
  late final Shader _holeCore = RadialGradient(
    colors: [
      Colors.black.withValues(alpha: dark ? .15 : .082),
      Colors.black.withValues(alpha: dark ? .12 : .061),
      Colors.black.withValues(alpha: 0),
    ],
    stops: const [0, .66, 1],
  ).createShader(const Rect.fromLTRB(-.78, -.78, .78, .78));
  late final Shader _holeHalo = RadialGradient(
    colors: [
      _diskInk.withValues(alpha: 0),
      _diskInk.withValues(alpha: dark ? .065 : .043),
      _diskInk.withValues(alpha: 0),
    ],
    stops: const [.42, .63, 1],
  ).createShader(const Rect.fromLTRB(-1.7, -1.7, 1.7, 1.7));
  late final Shader _holeRim = LinearGradient(
    colors: [
      _diskInk.withValues(alpha: 0),
      _diskHighlight.withValues(alpha: dark ? .31 : .28),
      _diskInk.withValues(alpha: dark ? .14 : .12),
      _diskInk.withValues(alpha: 0),
    ],
    stops: const [0, .28, .70, 1],
  ).createShader(const Rect.fromLTRB(-1.72, -1.1, 1.65, 1.1));

  // Unit-radius paths are shared across repaints. Unlike a ringed planet,
  // the far disk is lensed up over the black centre; the front is pulled
  // under the rim, so no intact ellipse or straight line bisects the core.
  static final _lensedDisk = Path()
    ..moveTo(-1.45, .05)
    ..cubicTo(-1.08, -.04, -.77, -1.05, -.13, -1.11)
    ..cubicTo(.49, -1.23, .95, -.57, 1.33, -.08);
  static final _frontDisk = Path()
    ..moveTo(-1.72, .12)
    ..cubicTo(-1.32, .03, -1.22, .39, -.78, .67)
    ..cubicTo(-.34, 1.01, .42, .94, .81, .55)
    ..cubicTo(1.13, .25, 1.31, .12, 1.65, -.04);
  static final _innerCrest = Path()
    ..moveTo(-.89, .6)
    ..cubicTo(-.57, .81, -.12, .91, .21, .76)
    ..cubicTo(.50, .68, .69, .57, .81, .45)
    ..cubicTo(.96, .29, 1.08, .23, 1.25, .16);

  void paintAt(Canvas canvas, Offset center, double radius) {
    final paint = Paint();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-.43);
    canvas.scale(radius);
    paint.shader = _holeHalo;
    canvas.drawCircle(Offset.zero, 1.7, paint);
    paint.shader = _holeCore;
    canvas.drawCircle(Offset.zero, .78, paint);

    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .039
      ..color = _diskInk.withValues(alpha: dark ? .25 : .21);
    canvas.drawCircle(Offset.zero, .80, paint);
    paint
      ..strokeWidth = .058
      ..color = _diskInk.withValues(alpha: dark ? .21 : .17);
    canvas.drawPath(_lensedDisk, paint);

    paint
      ..strokeWidth = .076
      ..shader = _holeRim;
    canvas.drawPath(_frontDisk, paint);
    paint
      ..shader = _holeRim
      ..strokeWidth = .035;
    canvas.drawPath(_innerCrest, paint);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) => paintAt(
    canvas,
    chat ? _blackHoleCenter(size) : size.center(Offset.zero),
    chat ? _blackHoleRadius(size) : size.shortestSide / 3.6,
  );

  // The press listener can observe a touch without blocking an
  // underlying control where the decorative ring overlaps on narrow layouts.
  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(covariant _AdaBlackHolePainter oldDelegate) =>
      oldDelegate.dark != dark || oldDelegate.chat != chat;
}

/// Stays separate from the controls, so pressing it never repaints the
/// whole screen. Unpainted areas of this layer route to the call as before.
class AdaCallBlackHole extends StatelessWidget {
  const AdaCallBlackHole({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final center = _blackHoleCenter(size);
          final diameter = _blackHoleRadius(size) * 3.6;
          final target = math.max(48.0, diameter);
          return Stack(
            children: [
              Positioned(
                left: center.dx - target / 2,
                top: center.dy - target / 2,
                width: target,
                height: target,
                child: PressScale(
                  key: const ValueKey('ada_call_black_hole_press'),
                  artworkPerspective: true,
                  enabled:
                      !MediaQuery.disableAnimationsOf(context) &&
                      !MotionPrefs.shouldReduceMotion,
                  pressedScale: .94,
                  maxTiltAngle: .18,
                  duration: const Duration(milliseconds: 190),
                  releaseDuration: const Duration(milliseconds: 370),
                  curve: Curves.easeInOutSine,
                  repeatGuard: Duration.zero,
                  child: Center(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size.square(diameter),
                        painter: _AdaBlackHolePainter(dark),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
