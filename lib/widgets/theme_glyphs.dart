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
        opacity: .34 + .24 * t,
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

  // Two solid silhouettes per palette. Only colour changes while the
  // carousel is turning, so keep the geometry outside the paint loop.
  static final _shapes = <String, (Path, Path)>{};

  static (Path, Path) _emblem(String key) {
    final body = Path()..fillType = PathFillType.evenOdd;
    final detail = Path();
    void disc(Path p, double x, double y, double r) =>
        p.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
    void star(Path p, double x, double y, double r) {
      p.moveTo(x, y - r);
      for (var i = 0; i < 4; i++) {
        final a = i * math.pi / 2;
        p.quadraticBezierTo(x, y, x + r * math.cos(a), y + r * math.sin(a));
      }
      p.close();
    }

    void radial(Path layer, Path petal, int n) {
      for (var i = 0; i < n; i++) {
        layer.addPath(
          petal,
          Offset.zero,
          matrix4:
              (Matrix4.identity()
                    ..translateByDouble(24, 24, 0, 1)
                    ..rotateZ(i * 2 * math.pi / n))
                  .storage,
        );
      }
    }

    switch (key) {
      case 'mutilated':
        // Split obsidian butterfly.
        final wing = Path()
          ..moveTo(-3, -4)
          ..quadraticBezierTo(-9, -16, -21, -17)
          ..quadraticBezierTo(-21, -3, -12, 1)
          ..lineTo(-18, 3)
          ..quadraticBezierTo(-18, 13, -8, 17)
          ..lineTo(-9, 10)
          ..lineTo(-3, 4)
          ..close()
          ..moveTo(-16, -10)
          ..lineTo(-6, -2)
          ..lineTo(-11, -3)
          ..close();
        body.addPath(wing, const Offset(24, 24));
        body.addPath(
          wing,
          Offset.zero,
          matrix4:
              (Matrix4.identity()
                    ..translateByDouble(24, 24, 0, 1)
                    ..scaleByDouble(-1, 1, 1, 1))
                  .storage,
        );
        star(detail, 24, 17, 7);
        detail
          ..moveTo(24, 22)
          ..lineTo(26, 28)
          ..lineTo(24, 40)
          ..lineTo(22, 28)
          ..close();
      case 'light':
        disc(body, 24, 24, 10);
        radial(
          detail,
          Path()
            ..moveTo(-3, -14)
            ..lineTo(0, -22)
            ..lineTo(3, -14)
            ..close(),
          10,
        );
      case 'dark':
        body
          ..moveTo(29, 4)
          ..cubicTo(1, 1, -5, 41, 23, 44)
          ..quadraticBezierTo(40, 44, 44, 27)
          ..cubicTo(30, 37, 11, 16, 29, 4)
          ..close();
        star(detail, 34, 15, 10);
      case 'oled':
        body
          ..moveTo(7, 11)
          ..lineTo(42, 11)
          ..lineTo(37, 18)
          ..lineTo(20, 18)
          ..lineTo(15, 26)
          ..lineTo(27, 26)
          ..lineTo(22, 33)
          ..lineTo(9, 33)
          ..lineTo(3, 25)
          ..close();
        detail
          ..moveTo(33, 21)
          ..lineTo(45, 21)
          ..lineTo(26, 42)
          ..lineTo(31, 30)
          ..lineTo(27, 30)
          ..close();
      case 'system':
        // Split dial with a solid daylight half and a cut-out night half.
        disc(body, 24, 24, 19);
        body
          ..moveTo(24, 9)
          ..arcToPoint(const Offset(24, 39), radius: const Radius.circular(15))
          ..cubicTo(12, 39, 36, 9, 24, 9)
          ..close();
        star(body, 16, 20, 6);
        star(detail, 31, 28, 6);
      case 'systemLight':
        body
          ..moveTo(24, 3)
          ..cubicTo(30, 14, 41, 21, 41, 29)
          ..cubicTo(41, 49, 7, 49, 7, 29)
          ..quadraticBezierTo(7, 21, 24, 3)
          ..close();
        star(body, 23, 28, 12);
        star(detail, 38, 10, 6);
      case 'matrix':
        for (var i = 0; i < 5; i++) {
          final x = 5.0 + 8 * i;
          final y = const [14.0, 7.0, 12.0, 4.0, 16.0][i];
          final end = const [30.0, 36.0, 43.0, 33.0, 29.0][i];
          body.addRRect(
            RRect.fromLTRBR(x, y, x + 5, end - 8, const Radius.circular(2.5)),
          );
          disc(detail, x + 2.5, end - 3, 2.6);
        }
      case 'rose':
        radial(
          body,
          Path()
            ..moveTo(-4, -7)
            ..quadraticBezierTo(-11, -20, 0, -21)
            ..quadraticBezierTo(8, -21, 1, -8)
            ..close(),
          6,
        );
        disc(detail, 24, 24, 5.3);
      case 'peach':
        body
          ..moveTo(23, 16)
          ..cubicTo(-1, 5, -2, 38, 24, 44)
          ..cubicTo(50, 38, 50, 5, 26, 16)
          ..quadraticBezierTo(36, 26, 25, 38)
          ..quadraticBezierTo(31, 25, 23, 16)
          ..close();
        detail
          ..moveTo(23, 13)
          ..quadraticBezierTo(24, 3, 39, 3)
          ..quadraticBezierTo(35, 12, 23, 13)
          ..close()
          ..moveTo(20, 13)
          ..quadraticBezierTo(10, 11, 10, 4)
          ..quadraticBezierTo(19, 5, 20, 13)
          ..close();
      case 'grok':
        body
          ..moveTo(44, 4)
          ..lineTo(29, 35)
          ..cubicTo(18, 54, -8, 31, 12, 19)
          ..close();
        star(body, 19, 29, 11);
        star(detail, 12, 10, 6);
      case 'darkGrok':
        disc(body, 24, 24, 19);
        body
          ..moveTo(10, 34)
          ..lineTo(26, 14)
          ..lineTo(22, 23)
          ..lineTo(38, 14)
          ..lineTo(22, 34)
          ..lineTo(26, 25)
          ..close();
        star(detail, 40, 8, 7);
      case 'metel':
        radial(
          body,
          Path()
            ..moveTo(-1.6, -4)
            ..lineTo(-1.6, -11)
            ..lineTo(-7, -15)
            ..lineTo(-5, -17.5)
            ..lineTo(-1.6, -15)
            ..lineTo(-1.6, -22)
            ..lineTo(1.6, -22)
            ..lineTo(1.6, -15)
            ..lineTo(5, -17.5)
            ..lineTo(7, -15)
            ..lineTo(1.6, -11)
            ..lineTo(1.6, -4)
            ..close(),
          6,
        );
        disc(detail, 24, 24, 4.8);
      default:
        star(body, 24, 24, 21);
    }
    return (body, detail);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final (body, detail) = _shapes.putIfAbsent(key, () => _emblem(key));
    canvas.save();
    canvas.scale(size.shortestSide / 48);
    final paint = Paint()..color = ink;
    canvas.drawPath(body, paint);
    canvas.drawPath(detail, paint..color = ink.withValues(alpha: ink.a * .72));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThemeGlyphPainter old) =>
      key != old.key || ink != old.ink;
}
