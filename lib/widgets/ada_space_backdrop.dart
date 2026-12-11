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

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = reveal.value;
    final color = Color.lerp(colors.primary, colors.tertiary, .48)!;
    final light = Color.lerp(colors.onSurface, color, .36)!;
    final paint = Paint();

    // Two distant galaxy spirals and one small black-hole accretion ring.
    // Thin paths, no full-screen blur, shaders, layers, or per-frame random.
    final depth = size.shortestSide;
    _galaxy(
      canvas,
      _point(const Offset(.19, .32), size),
      depth * .14,
      -.55,
      color,
    );
    _galaxy(
      canvas,
      _point(const Offset(.85, .72), size),
      depth * .10,
      .45,
      color,
    );
    final hole = _point(const Offset(.79, .19), size);
    canvas.save();
    canvas.translate(hole.dx, hole.dy);
    canvas.rotate(-.43);
    final radius = depth * .048;
    paint.color = Color.lerp(
      colors.surface,
      colors.shadow,
      .16,
    )!.withValues(alpha: .50);
    canvas.drawCircle(Offset.zero, radius * .78, paint);
    paint
      ..color = color.withValues(alpha: dark ? .22 : .17)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: radius * 2.95,
        height: radius * .95,
      ),
      paint,
    );
    canvas.restore();
    paint.style = PaintingStyle.fill;

    for (var i = 0; i < _stars.length; i++) {
      final point = _point(_stars[i], size);
      final bright = i % 9 == 0;
      paint.color = light.withValues(alpha: bright ? .24 : .13);
      canvas.drawCircle(point, bright ? 1.15 : .62, paint);
      if (bright) {
        canvas.drawLine(
          point - const Offset(2.4, 0),
          point + const Offset(2.4, 0),
          paint,
        );
        canvas.drawLine(
          point - const Offset(0, 2.4),
          point + const Offset(0, 2.4),
          paint,
        );
      }
    }

    paint.strokeWidth = .75;
    for (var i = 0; i < _links.length; i++) {
      final (a, b) = _links[i];
      final start = _point(_nodes[a], size);
      final end = _point(_nodes[b], size);
      final phase = Curves.easeOutCubic.transform(
        (t * 1.8 - i / 27).clamp(0, 1),
      );
      paint.color = color.withValues(alpha: dark ? .19 : .15);
      canvas.drawLine(start, Offset.lerp(start, end, phase)!, paint);
      if (phase > 0 && phase < 1) {
        paint.color = light.withValues(alpha: phase * (1 - phase) * 1.35);
        canvas.drawCircle(Offset.lerp(start, end, phase)!, 1.65, paint);
      }
    }
    for (var i = 0; i < _nodes.length; i++) {
      final point = _point(_nodes[i], size);
      paint.color = light.withValues(alpha: dark ? .23 : .19);
      canvas.drawCircle(point, i % 3 == 0 ? 1.9 : 1.25, paint);
    }
  }

  void _galaxy(
    Canvas canvas,
    Offset center,
    double radius,
    double tilt,
    Color color,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tilt);
    canvas.scale(1, .52);
    final paint = Paint()
      ..color = color.withValues(alpha: dark ? .18 : .14)
      ..strokeWidth = 1.05
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var arm = 0; arm < 2; arm++) {
      final path = Path();
      for (var i = 0; i <= 24; i++) {
        final phase = i / 24;
        final angle = phase * 4.7 + arm * math.pi;
        final distance = radius * (.05 + phase * .95);
        final dx = math.cos(angle) * distance;
        final dy = math.sin(angle) * distance;
        if (i == 0) {
          path.moveTo(dx, dy);
        } else {
          path.lineTo(dx, dy);
        }
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AdaConstellationPainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.dark != dark ||
      oldDelegate.reveal != reveal;
}
