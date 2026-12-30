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

    switch (key) {
      case 'mutilated':
        // Two halves of a fractured heart.
        canvas.drawPath(
          Path()
            ..moveTo(20, 37)
            ..cubicTo(16, 34, 6, 25, 6, 17)
            ..cubicTo(6, 7, 17, 5, 23, 13)
            ..lineTo(18, 23)
            ..lineTo(25, 23)
            ..lineTo(22, 31),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(28, 11)
            ..cubicTo(36, 5, 44, 12, 42, 20)
            ..quadraticBezierTo(40, 28, 25, 40)
            ..lineTo(31, 18)
            ..lineTo(26, 18),
          pen,
        );
      case 'light':
        canvas.drawCircle(center, 10, pen);
        spark(24, 24, 7);
        rays(8, () {
          line(0, -15, 0, -18);
          canvas.drawCircle(const Offset(0, -21), .9, fill);
        });
      case 'dark':
        canvas.drawPath(
          Path()
            ..moveTo(21, 7)
            ..cubicTo(1, 11, 3, 41, 24, 41)
            ..quadraticBezierTo(36, 41, 41, 29)
            ..cubicTo(25, 35, 15, 20, 21, 7)
            ..close(),
          pen,
        );
        spark(32, 13, 8);
        spark(40, 20, 3.5);
        canvas.drawCircle(const Offset(24, 20), 1.3, fill);
      case 'oled':
        line(7, 17, 15, 7);
        line(11, 18, 14, 14);
        line(32, 40, 41, 28);
        line(32, 34, 36, 29);
        canvas.drawPath(
          Path()
            ..moveTo(27, 5)
            ..lineTo(10, 26)
            ..lineTo(22, 26)
            ..lineTo(19, 43)
            ..lineTo(39, 20)
            ..lineTo(26, 20)
            ..close(),
          pen,
        );
      case 'system':
        canvas.drawCircle(center, 15, pen);
        rays(4, () => canvas.drawCircle(const Offset(0, -20), 1.6, fill));
        spark(30, 24, 5);
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 12.5),
          math.pi / 2,
          math.pi,
          true,
          fill,
        );
      case 'systemLight':
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(24, 27), radius: 10),
          math.pi,
          math.pi,
          false,
          pen,
        );
        line(6, 28, 42, 28);
        line(12, 34, 36, 34);
        line(19, 40, 29, 40);
        line(24, 7, 24, 11);
        line(10, 13, 13, 16);
        line(38, 13, 35, 16);
      case 'matrix':
        line(21, 14, 21, 16);
        line(27, 14, 27, 21);
        line(33, 14, 33, 18);
        canvas.drawCircle(const Offset(33, 23), 1.3, fill);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(5, 9, 43, 39),
            const Radius.circular(7),
          ),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(13, 18)
            ..lineTo(20, 24)
            ..lineTo(13, 30),
          pen,
        );
        line(25, 30, 34, 30);
      case 'rose':
        rays(6, () {
          canvas.drawPath(
            Path()
              ..moveTo(-4, -7)
              ..cubicTo(-9, -22, 9, -22, 4, -7),
            pen,
          );
        });
        spark(24, 24, 6);
        rays(6, () => canvas.drawCircle(const Offset(7, -13), 1.5, fill));
      case 'peach':
        spark(13, 24, 5);
        canvas.drawCircle(const Offset(16, 29), 1.3, fill);
        canvas.drawPath(
          Path()
            ..moveTo(24, 16)
            ..cubicTo(6, 6, 1, 32, 18, 40)
            ..quadraticBezierTo(24, 43, 30, 40)
            ..cubicTo(47, 32, 42, 6, 24, 16)
            ..quadraticBezierTo(31, 25, 25, 34),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(23, 12)
            ..quadraticBezierTo(24, 4, 36, 5)
            ..quadraticBezierTo(33, 12, 23, 12),
          fill,
        );
      case 'grok':
        spark(24, 24, 7);
        spark(40, 8, 4);
        canvas.drawCircle(center, 12, pen);
        canvas.save();
        canvas.translate(24, 24);
        canvas.rotate(-.63);
        canvas.drawArc(
          const Rect.fromLTRB(-22, -6, 22, 6),
          -.93,
          5,
          false,
          pen,
        );
        canvas.restore();
      case 'darkGrok':
        spark(35, 36, 5);
        canvas.drawPath(
          Path()
            ..moveTo(25, 5)
            ..quadraticBezierTo(27, 21, 42, 24)
            ..quadraticBezierTo(27, 26, 25, 42)
            ..quadraticBezierTo(22, 26, 7, 24)
            ..quadraticBezierTo(22, 21, 25, 5)
            ..close(),
          pen,
        );
        canvas.drawCircle(const Offset(38, 10), 2.3, fill);
        canvas.drawCircle(const Offset(10, 37), 1.8, fill);
      case 'metel':
        rays(6, () {
          canvas.drawCircle(const Offset(0, -21), 1.1, fill);
          line(0, -8, 5, -8);
          line(0, -5, 0, -19);
          canvas.drawPath(
            Path()
              ..moveTo(-4, -15)
              ..lineTo(0, -11)
              ..lineTo(4, -15),
            pen,
          );
        });
        canvas.drawCircle(center, 5, pen);
      default:
        canvas.drawCircle(center, 14, pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThemeGlyphPainter old) =>
      key != old.key || ink != old.ink;
}
