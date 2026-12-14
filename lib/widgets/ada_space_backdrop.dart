import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';
import 'press_scale.dart';

/// Quiet decorative layer, isolated from the composer and message list.
/// The constellation draws itself once; steady chat needs no animation frames.
class AdaSpaceBackdrop extends StatefulWidget {
  const AdaSpaceBackdrop({
    super.key,
    this.animate = true,
    this.drawBlackHole = true,
  });

  final bool animate;
  final bool drawBlackHole;

  @override
  State<AdaSpaceBackdrop> createState() => _AdaSpaceBackdropState();
}

class _AdaSpaceBackdropState extends State<AdaSpaceBackdrop>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  AnimationController get _reveal => _controller ??= AnimationController(
    vsync: MotionPrefs.ambient(this),
    duration: const Duration(milliseconds: 2200),
  );

  void _syncMotion() {
    if (!widget.animate) return;
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _reveal.value = 1;
    } else if (!_reveal.isCompleted && !_reveal.isAnimating) {
      _reveal.forward();
    }
  }

  @override
  void initState() {
    super.initState();
    MotionPrefs.enabled.addListener(_syncMotion);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant AdaSpaceBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate != oldWidget.animate) {
      if (widget.animate) {
        _syncMotion();
      } else {
        _controller?.stop();
      }
    }
  }

  @override
  void dispose() {
    MotionPrefs.enabled.removeListener(_syncMotion);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _AdaConstellationPainter(
            Theme.of(context).colorScheme,
            Theme.of(context).brightness == Brightness.dark,
            widget.animate ? _reveal : const AlwaysStoppedAnimation(1.0),
            widget.drawBlackHole,
          ),
          isComplex: !widget.animate,
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

class _AdaConstellationPainter extends CustomPainter {
  _AdaConstellationPainter(
    this.colors,
    this.dark,
    this.reveal,
    this.drawBlackHole,
  ) : super(repaint: reveal);

  final ColorScheme colors;
  final bool dark;
  final Animation<double> reveal;
  final bool drawBlackHole;

  // Theme and local unit-space shaders stay unchanged across reveal frames.
  late final Color _tint = Color.lerp(colors.primary, colors.tertiary, .48)!;
  static const _nodes = <Offset>[
    Offset(.08, .27),
    Offset(.29, .20),
    Offset(.44, .31),
    Offset(.67, .18),
    Offset(.89, .26),
    Offset(.75, .40),
    Offset(.55, .50),
    Offset(.29, .47),
    Offset(.12, .57),
    Offset(.37, .68),
    Offset(.63, .67),
    Offset(.86, .59),
    Offset(.79, .79),
    Offset(.48, .85),
    Offset(.18, .80),
    // The branches taper into the bottom of the field rather than ending
    // above it. Keep links modest here, around the composer and call actions.
    Offset(.08, .89),
    Offset(.31, .93),
    Offset(.67, .92),
    Offset(.91, .88),
  ];
  static const _links = <(int, int)>[
    (0, 1),
    (0, 7),
    (1, 2),
    (2, 3),
    (2, 7),
    (2, 6),
    (3, 4),
    (3, 5),
    (4, 5),
    (5, 6),
    (5, 11),
    (6, 9),
    (6, 10),
    (7, 8),
    (7, 9),
    (8, 14),
    (9, 10),
    (9, 13),
    (9, 14),
    (10, 11),
    (10, 12),
    (11, 12),
    (12, 13),
    (14, 15),
    (14, 16),
    (15, 16),
    (13, 16),
    (13, 17),
    (12, 17),
    (12, 18),
    (17, 18),
  ];

  // The prominent sparkles are part of the constellation. The fainter,
  // distant dust is intentionally unlinked so the network stays legible.
  static const _anchors = <(Offset, int)>[
    (Offset(.14, .22), 0),
    (Offset(.50, .22), 2),
    (Offset(.92, .37), 4),
    (Offset(.22, .58), 8),
    (Offset(.69, .56), 10),
    (Offset(.05, .73), 14),
    (Offset(.40, .97), 16),
    (Offset(.75, .96), 17),
    (Offset(.96, .82), 18),
  ];
  static final _stars = _starCoordinates();

  static List<Offset> _starCoordinates() {
    final random = math.Random(517);
    return List.generate(
      42,
      (_) => Offset(random.nextDouble(), random.nextDouble()),
      growable: false,
    );
  }

  Offset _point(Offset normalized, Size size) =>
      Offset(normalized.dx * size.width, normalized.dy * size.height);

  Size? _projectedSize;
  late List<Offset> _projectedNodes;
  late List<Offset> _projectedAnchors;
  late List<Offset> _projectedStars;

  void _project(Size size) {
    if (size == _projectedSize) return;
    _projectedSize = size;
    _projectedNodes = [for (final node in _nodes) _point(node, size)];
    _projectedAnchors = [for (final (at, _) in _anchors) _point(at, size)];
    _projectedStars = [for (final star in _stars) _point(star, size)];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    _project(size);
    final t = reveal.value;
    final color = _tint;
    final light = Color.lerp(colors.onSurface, color, .36)!;
    final paint = Paint()..strokeWidth = 1;

    // Local translucent shaders and fixed geometry only: no blur pass,
    // extra ticker, offscreen layer, or per-frame random.
    for (var i = 0; i < _stars.length; i++) {
      final point = _projectedStars[i];
      paint.color = light.withValues(alpha: i % 6 == 0 ? .16 : .097);
      canvas.drawCircle(point, .58, paint);
    }

    for (var i = 0; i < _links.length; i++) {
      final (a, b) = _links[i];
      _link(
        canvas,
        paint,
        _projectedNodes[a],
        _projectedNodes[b],
        color,
        light,
        delay: i / (_links.length + 4),
        t: t,
        quiet: i >= 23,
      );
    }
    for (var i = 0; i < _anchors.length; i++) {
      final (_, node) = _anchors[i];
      final point = _projectedAnchors[i];
      _link(
        canvas,
        paint,
        _projectedNodes[node],
        point,
        color,
        light,
        delay: .27 + i * .052,
        t: t,
        quiet: true,
      );
      paint
        ..strokeWidth = .73
        ..color = light.withValues(alpha: dark ? .22 : .17);
      canvas.drawLine(
        point - const Offset(2.15, 0),
        point + const Offset(2.15, 0),
        paint,
      );
      canvas.drawLine(
        point - const Offset(0, 2.15),
        point + const Offset(0, 2.15),
        paint,
      );
      paint.color = light.withValues(alpha: dark ? .33 : .24);
      canvas.drawCircle(point, 1.08, paint);
    }
    for (var i = 0; i < _nodes.length; i++) {
      final point = _projectedNodes[i];
      paint.color = light.withValues(alpha: dark ? .23 : .19);
      canvas.drawCircle(point, i % 3 == 0 ? 1.9 : 1.25, paint);
    }
    // Put the shaded core and delicate rim above the backdrop.
    if (drawBlackHole) {
      _blackHole.paintAt(
        canvas,
        _blackHoleCenter(size),
        _blackHoleRadius(size),
      );
    }
  }

  late final _blackHole = _AdaBlackHolePainter(dark);

  void _link(
    Canvas canvas,
    Paint paint,
    Offset start,
    Offset end,
    Color ink,
    Color light, {
    required double t,
    required double delay,
    required bool quiet,
  }) {
    final phase = t >= 1
        ? 1.0
        : Curves.easeOutCubic.transform((t * 1.88 - delay).clamp(0, 1));
    if (phase <= 0) return;
    final tip = phase == 1 ? end : Offset.lerp(start, end, phase)!;
    paint
      ..strokeWidth = quiet ? .82 : .95
      ..color = ink.withValues(
        alpha: quiet ? (dark ? .17 : .14) : (dark ? .23 : .18),
      );
    canvas.drawLine(start, tip, paint);
    if (phase < 1) {
      paint.color = light.withValues(alpha: phase * (1 - phase) * 1.23);
      canvas.drawCircle(tip, quiet ? 1.28 : 1.65, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AdaConstellationPainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.dark != dark ||
      oldDelegate.drawBlackHole != drawBlackHole ||
      oldDelegate.reveal != reveal;
}

Offset _blackHoleCenter(Size size) =>
    Offset(size.width * .79, size.height * .19);
double _blackHoleRadius(Size size) => size.shortestSide * .054;

class _AdaBlackHolePainter extends CustomPainter {
  _AdaBlackHolePainter(this.dark);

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
  void paint(Canvas canvas, Size size) =>
      paintAt(canvas, size.center(Offset.zero), size.shortestSide / 3.6);

  // The press listener can observe a touch without blocking an
  // underlying control where the decorative ring overlaps on narrow layouts.
  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(covariant _AdaBlackHolePainter oldDelegate) =>
      oldDelegate.dark != dark;
}

/// Stays separate from the star field, so pressing it never repaints the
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

/// Widget bounds in the call Stack's coordinate space. This decorative layer
/// is independent of the static backdrop and repaints only as anchors move.
typedef AdaCallStarAnchors = ({Rect avatar, Rect mic, Rect hangup});

class AdaCallStarLinks extends StatelessWidget {
  const AdaCallStarLinks({super.key, required this.anchors});

  final ValueListenable<AdaCallStarAnchors?> anchors;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _AdaCallStarLinkPainter(
            anchors,
            Theme.of(context).colorScheme,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

class _AdaCallStarLinkPainter extends CustomPainter {
  _AdaCallStarLinkPainter(this.anchors, this.colors) : super(repaint: anchors);

  final ValueListenable<AdaCallStarAnchors?> anchors;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final a = anchors.value;
    if (a == null || size.isEmpty) return;
    final ink = Color.lerp(colors.onSurface, colors.primary, .65)!;
    final dark = colors.brightness == Brightness.dark;
    final line = Paint()
      ..color = ink.withValues(alpha: dark ? .29 : .23)
      ..strokeWidth = .94
      ..strokeCap = StrokeCap.round;
    final star = Paint()..color = ink.withValues(alpha: dark ? .57 : .49);
    for (final (button, side) in [(a.mic, -1.0), (a.hangup, 1.0)]) {
      final delta = button.center - a.avatar.center;
      if (delta.dy <= 4) continue;
      final startDirection = Offset(side * .68, .7332);
      final start =
          a.avatar.center + startDirection * (a.avatar.size.shortestSide / 2);
      final approach = Offset(-side * .42, .9075);
      final end = button.center - approach * (button.size.shortestSide / 2);
      if (end.dy - start.dy < 8) continue;
      final elbow = Offset(
        start.dx + side * (size.width * .07).clamp(14.0, 34.0),
        start.dy + (end.dy - start.dy) * .32,
      );
      final lower = Offset.lerp(elbow, end, .59)! + Offset(side * 8, 0);
      canvas.drawLine(start, elbow, line);
      canvas.drawLine(elbow, lower, line);
      canvas.drawLine(lower, end, line);
      canvas.drawCircle(elbow, 1.55, star);
      canvas.drawCircle(lower, 1.1, star);
    }
  }

  @override
  bool shouldRepaint(covariant _AdaCallStarLinkPainter oldDelegate) =>
      oldDelegate.anchors != anchors || oldDelegate.colors != colors;
}
