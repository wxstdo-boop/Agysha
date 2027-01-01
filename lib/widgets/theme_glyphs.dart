import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// One ink per theme. The carousel owns the position and selection phase.
/// Using the animated foreground instead of branching on brightness avoids a
/// one-frame palette change halfway through a dark/light transition.
class ThemeGlyph extends StatelessWidget {
  const ThemeGlyph({
    super.key,
    required this.themeKey,
    required this.size,
    this.selected = false,
    this.selection,
  });

  final String themeKey;
  final double size;
  final bool selected;
  final double? selection;

  @override
  Widget build(BuildContext context) {
    final t = selection ?? (selected ? 1.0 : 0.0);
    final ink = Theme.of(context).colorScheme.onSurface;
    return Transform.scale(
      scale: .92 + .08 * t,
      child: Opacity(
        opacity: .46 + .27 * t,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(size),
            painter: _ThemeGlyphPainter(themeKey, ink),
          ),
        ),
      ),
    );
  }
}

class _ThemeGlyphPainter extends CustomPainter {
  const _ThemeGlyphPainter(this.key, this.ink);
  final String key;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.shortestSide / 48);
    const center = Offset(24, 24);
    final pen = Paint()
      ..color = ink
      ..strokeWidth = 2.45
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final fill = Paint()..color = ink;
    void line(double x, double y, double u, double v) =>
        canvas.drawLine(Offset(x, y), Offset(u, v), pen);
    void rays(int count, void Function() draw) {
      canvas.save();
      canvas.translate(24, 24);
      for (var i = 0; i < count; i++) {
        draw();
        canvas.rotate(math.pi * 2 / count);
      }
      canvas.restore();
    }

    void spark(double x, double y, double radius) {
      final star = Path()..moveTo(x, y - radius);
      star.quadraticBezierTo(x, y, x + radius, y);
      star.quadraticBezierTo(x, y, x, y + radius);
      star.quadraticBezierTo(x, y, x - radius, y);
      star.quadraticBezierTo(x, y, x, y - radius);
      canvas.drawPath(star, fill);
    }

    void trace(Path path) => canvas.drawPath(path, pen);
    void ring(double radius) => canvas.drawCircle(center, radius, pen);
    void dot(double x, double y, [double r = 2]) =>
        canvas.drawCircle(Offset(x, y), r, fill);
    switch (key) {
      case 'mutilated':
        // Split wing crest.
        for (final sign in [-1.0, 1.0]) {
          canvas.save();
          canvas.translate(24, 0);
          canvas.scale(sign, 1);
          canvas.drawPath(
            Path()
              ..moveTo(2, 19)
              ..lineTo(21, 6)
              ..quadraticBezierTo(20, 15, 11, 20)
              ..lineTo(18, 18)
              ..quadraticBezierTo(16, 25, 8, 28)
              ..lineTo(12, 29)
              ..lineTo(3, 39)
              ..close(),
            fill,
          );
          canvas.restore();
        }
        spark(24, 10, 5);
      case 'light':
        // Sun rising above two water lines.
        trace(
          Path()
            ..moveTo(13, 28)
            ..arcToPoint(
              const Offset(35, 28),
              radius: const Radius.circular(11),
            ),
        );
        line(5, 28, 43, 28);
        line(11, 34, 37, 34);
        line(18, 40, 30, 40);
        for (var i = 0; i < 5; i++) {
          final a = (i - 2) * .61;
          line(
            24 + 15 * math.sin(a),
            28 - 15 * math.cos(a),
            24 + 20 * math.sin(a),
            28 - 20 * math.cos(a),
          );
        }
      case 'dark':
        canvas.drawPath(
          Path()
            ..moveTo(22, 5)
            ..cubicTo(11, 20, 23, 36, 41, 27)
            ..cubicTo(39, 44, 15, 49, 7, 31)
            ..cubicTo(2, 18, 11, 7, 22, 5),
          fill,
        );
        spark(32, 14, 9);
        dot(40, 6, 1.3);
      case 'oled':
        // Segmented, angular visor.
        trace(
          Path()
            ..moveTo(4, 17)
            ..lineTo(13, 10)
            ..lineTo(35, 10)
            ..lineTo(44, 17)
            ..lineTo(39, 33)
            ..lineTo(29, 33)
            ..lineTo(24, 28)
            ..lineTo(19, 33)
            ..lineTo(9, 33)
            ..close(),
        );
        canvas.drawPath(
          Path()
            ..moveTo(10, 18)
            ..lineTo(26, 18)
            ..lineTo(21, 23)
            ..lineTo(12, 23)
            ..close(),
          fill,
        );
        line(32, 18, 28, 22);
        line(38, 18, 34, 22);
        line(19, 39, 29, 39);
      case 'system':
        // Three nested orbital paths and a common nucleus.
        rays(
          3,
          () => canvas.drawOval(const Rect.fromLTRB(-8, -20, 8, 20), pen),
        );
        dot(24, 24, 3.8);
      case 'systemLight':
        rays(6, () {
          trace(
            Path()
              ..moveTo(0, -7)
              ..quadraticBezierTo(-7, -12, 0, -20)
              ..quadraticBezierTo(7, -12, 0, -7),
          );
        });
        dot(24, 24, 3.6);
      case 'matrix':
        for (var i = 0; i < 5; i++) {
          final x = 8.0 + 8 * i;
          final y = [14.0, 5.0, 10.0, 6.0, 13.0][i];
          final end = [28.0, 37.0, 42.0, 31.0, 36.0][i];
          dot(x, y, 1.6);
          line(x, y + 6, x, end - 7);
          canvas.drawRect(
            Rect.fromCenter(center: Offset(x, end), width: 4, height: 5),
            fill,
          );
        }
      case 'rose':
        rays(5, () {
          trace(
            Path()
              ..moveTo(-3, -6)
              ..cubicTo(-18, -16, -2, -25, 7, -16)
              ..quadraticBezierTo(12, -10, 5, -4),
          );
        });
        trace(
          Path()
            ..moveTo(27, 30)
            ..cubicTo(12, 30, 18, 13, 28, 19)
            ..cubicTo(35, 24, 24, 30, 23, 24),
        );
      case 'peach':
        trace(
          Path()
            ..moveTo(24, 17)
            ..cubicTo(5, 6, -3, 34, 24, 43)
            ..cubicTo(51, 34, 43, 6, 24, 17)
            ..cubicTo(30, 22, 31, 31, 24, 38),
        );
        canvas.drawPath(
          Path()
            ..moveTo(24, 14)
            ..quadraticBezierTo(9, 14, 9, 4)
            ..quadraticBezierTo(23, 3, 24, 14),
          fill,
        );
        line(24, 16, 30, 6);
        trace(
          Path()
            ..moveTo(12, 27)
            ..quadraticBezierTo(11, 22, 16, 20),
        );
      case 'grok':
        // Comet and broken orbit.
        trace(
          Path()
            ..addArc(const Rect.fromLTWH(7, 7, 34, 34), -.25, math.pi * 1.52),
        );
        canvas.drawPath(
          Path()
            ..moveTo(44, 4)
            ..lineTo(27, 30)
            ..quadraticBezierTo(15, 35, 18, 22)
            ..close(),
          fill,
        );
        spark(9, 11, 5);
      case 'darkGrok':
        canvas.save();
        canvas.translate(24, 24);
        canvas.rotate(-.56);
        canvas.drawOval(const Rect.fromLTRB(-22, -7, 22, 7), pen);
        canvas.drawCircle(Offset.zero, 10, fill);
        trace(
          Path()
            ..addArc(const Rect.fromLTWH(-15, -15, 30, 30), .72, 1.7)
            ..addArc(const Rect.fromLTWH(-15, -15, 30, 30), math.pi + .72, 1.7),
        );
        canvas.restore();
        spark(38, 7, 5);
      case 'metel':
        rays(6, () {
          line(0, -6, 0, -20);
          trace(
            Path()
              ..moveTo(-5, -16)
              ..lineTo(0, -11)
              ..lineTo(5, -16),
          );
          dot(0, -20, 1.7);
        });
        ring(6);
      default:
        ring(16);
        spark(24, 24, 13);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThemeGlyphPainter old) =>
      key != old.key || ink != old.ink;
}
