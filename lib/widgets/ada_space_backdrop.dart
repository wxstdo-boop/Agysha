import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';

/// Quiet decorative layer, isolated from the composer and message list.
/// The constellation draws itself once; steady chat needs no animation frames.
class AdaSpaceBackdrop extends StatefulWidget {
  const AdaSpaceBackdrop({super.key, this.animate = true});

  final bool animate;

  @override
  State<AdaSpaceBackdrop> createState() => _AdaSpaceBackdropState();
}

class _AdaSpaceBackdropState extends State<AdaSpaceBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: MotionPrefs.ambient(this),
    duration: const Duration(milliseconds: 2200),
  );

  void _syncMotion() {
    if (!widget.animate ||
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _reveal.value = 1;
    } else if (_reveal.isDismissed) {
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
  void dispose() {
    MotionPrefs.enabled.removeListener(_syncMotion);
    _reveal.dispose();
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
            _reveal,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

class _AdaConstellationPainter extends CustomPainter {
  _AdaConstellationPainter(this.colors, this.dark, this.reveal)
    : super(repaint: reveal);

  final ColorScheme colors;
  final bool dark;
  final Animation<double> reveal;

  // Theme and local unit-space shaders stay unchanged across reveal frames.
  late final Color _tint = Color.lerp(colors.primary, colors.tertiary, .48)!;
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

  // Soft translucent light, not a tinted wash over the entire conversation.
  late final Shader _milkyGlow = RadialGradient(
    colors: [
      _tint.withValues(alpha: dark ? .073 : .043),
      _tint.withValues(alpha: dark ? .034 : .022),
      _tint.withValues(alpha: 0),
    ],
    stops: const [0, .48, 1],
  ).createShader(const Rect.fromLTRB(-1, -1, 1, 1));
  late final Shader _galaxyGlow = RadialGradient(
    colors: [
      Color.lerp(
        colors.onSurface,
        _tint,
        .58,
      )!.withValues(alpha: dark ? .20 : .12),
      _tint.withValues(alpha: dark ? .067 : .045),
      _tint.withValues(alpha: 0),
    ],
    stops: const [0, .28, 1],
  ).createShader(const Rect.fromLTRB(-1, -1, 1, 1));
  late final Shader _spiralInk = RadialGradient(
    colors: [
      Color.lerp(
        colors.onSurface,
        _tint,
        .48,
      )!.withValues(alpha: dark ? .32 : .25),
      _tint.withValues(alpha: dark ? .25 : .21),
      _tint.withValues(alpha: 0),
    ],
    stops: const [0, .42, 1],
  ).createShader(const Rect.fromLTRB(-1, -1, 1, 1));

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
  static final _milkyDust = _milkyDustCoordinates();
  static const _milkyPockets = [
    (.07, .16),
    (.20, .19),
    (.31, .17),
    (.43, .22),
    (.56, .19),
    (.69, .24),
    (.82, .18),
    (.95, .15),
  ];

  // One soft continuous band with a slight bend. Scatter is sampled once
  // around its spine, more concentrated towards the inner ribbon.
  static Offset _milkySpine(double u) {
    final v = 1 - u;
    return Offset(
      -.08 + u * 1.16,
      .98 * v * v * v +
          3 * .79 * u * v * v +
          3 * .75 * u * u * v +
          .40 * u * u * u,
    );
  }

  static List<(Offset, bool)> _milkyDustCoordinates() {
    final random = math.Random(825);
    return List.generate(48, (i) {
      final spine = _milkySpine((i + random.nextDouble()) / 48);
      final drift = random.nextDouble() + random.nextDouble() - 1;
      final side = drift * (i.isEven ? .057 : .103);
      return (spine + Offset(side * .42, side), i % 8 == 3);
    }, growable: false);
  }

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

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = reveal.value;
    final color = _tint;
    final light = Color.lerp(colors.onSurface, color, .36)!;
    final paint = Paint()..strokeWidth = 1;

    // Local translucent shaders and fixed geometry only: no blur pass,
    // extra ticker, offscreen layer, or per-frame random.
    final depth = size.shortestSide;
    _milkyWay(canvas, size, light, paint);
    _galaxy(canvas, _point(const Offset(.19, .32), size), depth * .16, -.55);
    _galaxy(canvas, _point(const Offset(.85, .72), size), depth * .12, .45);
    for (var i = 0; i < _stars.length; i++) {
      final point = _point(_stars[i], size);
      paint.color = light.withValues(alpha: i % 6 == 0 ? .16 : .097);
      canvas.drawCircle(point, .58, paint);
    }

    for (var i = 0; i < _links.length; i++) {
      final (a, b) = _links[i];
      _link(
        canvas,
        paint,
        _point(_nodes[a], size),
        _point(_nodes[b], size),
        color,
        light,
        delay: i / (_links.length + 4),
        t: t,
        quiet: i >= 23,
      );
    }
    for (var i = 0; i < _anchors.length; i++) {
      final (at, node) = _anchors[i];
      final point = _point(at, size);
      _link(
        canvas,
        paint,
        _point(_nodes[node], size),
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
      final point = _point(_nodes[i], size);
      paint.color = light.withValues(alpha: dark ? .23 : .19);
      canvas.drawCircle(point, i % 3 == 0 ? 1.9 : 1.25, paint);
    }
    // Put the shaded core and delicate rim above the backdrop.
    _blackHole(canvas, _point(const Offset(.79, .19), size), depth * .054);
  }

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
    ..cubicTo(.43, .69, .62, .60, .75, .45);

  void _blackHole(Canvas canvas, Offset center, double radius) {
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
      ..shader = null
      ..strokeWidth = .028
      ..color = _diskHighlight.withValues(alpha: dark ? .24 : .22);
    canvas.drawPath(_innerCrest, paint);
    canvas.restore();
  }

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
    final phase = Curves.easeOutCubic.transform((t * 1.88 - delay).clamp(0, 1));
    if (phase <= 0) return;
    final tip = Offset.lerp(start, end, phase)!;
    paint
      ..strokeWidth = quiet ? .65 : .75
      ..color = ink.withValues(
        alpha: quiet ? (dark ? .145 : .125) : (dark ? .19 : .15),
      );
    canvas.drawLine(start, tip, paint);
    if (phase < 1) {
      paint.color = light.withValues(alpha: phase * (1 - phase) * 1.23);
      canvas.drawCircle(tip, quiet ? 1.28 : 1.65, paint);
    }
  }

  void _milkyWay(Canvas canvas, Size size, Color light, Paint paint) {
    final fan = size.shortestSide;
    paint.shader = _milkyGlow;
    for (final (u, width) in _milkyPockets) {
      final point = _point(_milkySpine(u), size);
      final radius = width * fan;
      canvas.save();
      canvas.translate(point.dx, point.dy);
      canvas.rotate(-.30 - u * .36);
      canvas.scale(radius * 1.65, radius * (.53 + u * .16));
      canvas.drawCircle(Offset.zero, 1, paint);
      canvas.restore();
    }
    paint.shader = null;
    for (final (at, bright) in _milkyDust) {
      paint.color = light.withValues(alpha: bright ? .19 : .084);
      canvas.drawCircle(_point(at, size), bright ? .98 : .53, paint);
    }
  }

  static final _spiralArms = _spiralGeometry();

  static List<Path> _spiralGeometry() => List.generate(2, (arm) {
    final path = Path();
    for (var i = 0; i <= 32; i++) {
      final progress = i / 32;
      final theta = progress * 5.85 + arm * math.pi + .19;
      final r = .11 + math.pow(progress, 1.35) * .88;
      final x = math.cos(theta) * r;
      final y = math.sin(theta) * r;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path;
  }, growable: false);

  void _galaxy(Canvas canvas, Offset center, double radius, double tilt) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tilt);
    canvas.scale(radius, radius * .57);
    final paint = Paint()..shader = _galaxyGlow;
    canvas.drawCircle(Offset.zero, 1, paint);

    paint
      ..shader = _spiralInk
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .082;
    for (final arm in _spiralArms) {
      canvas.drawPath(arm, paint);
    }
    paint
      ..shader = _galaxyGlow
      ..style = PaintingStyle.fill;
    canvas.drawOval(const Rect.fromLTRB(-.12, -.10, .12, .10), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AdaConstellationPainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.dark != dark ||
      oldDelegate.reveal != reveal;
}
