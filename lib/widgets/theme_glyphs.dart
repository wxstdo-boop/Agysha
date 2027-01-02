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
    this.color,
  });

  final Color? color;
  final String themeKey;
  final double size;
  final bool selected;
  final double? selection;

  @override
  Widget build(BuildContext context) {
    final t = selection ?? (selected ? 1.0 : 0.0);
    final ink = color ?? Theme.of(context).colorScheme.onSurface;
    return Transform.scale(
      scale: .92 + .08 * t,
      child: Opacity(
        opacity: color == null ? .43 + .26 * t : .65 + .22 * t,
        child: RepaintBoundary(
          child: CustomPaint(size: Size.square(size), painter: _ThemeGlyphPainter(themeKey, ink)),
        ),
      ),
    );
  }
}

class _ThemeGlyphPainter extends CustomPainter {
  const _ThemeGlyphPainter(this.key, this.ink);
  final String key;
  final Color ink;

  // Cut metal stencils. Store the finished outlines at a fixed 48-unit
  // grid so travelling around the drum never regenerates the geometry.
  static final _shapes = <String, Path>{};

  static Path _emblem(String key) {
    final path = Path()..fillType = PathFillType.evenOdd;
    void plate(List<double> points) {
      path.moveTo(points.first, points[1]);
      for (var i = 2; i < points.length; i += 2) {
        path.lineTo(points[i], points[i + 1]);
      }
      path.close();
    }

    void circle(double x, double y, double radius) =>
        path.addOval(Rect.fromCircle(center: Offset(x, y), radius: radius));
    void repeat(int count, List<double> blade) {
      for (var i = 0; i < count; i++) {
        final a = 2 * math.pi * i / count;
        final c = math.cos(a), s = math.sin(a);
        plate([
          for (var j = 0; j < blade.length; j += 2) ...[
            24 + c * blade[j] - s * blade[j + 1],
            24 + s * blade[j] + c * blade[j + 1],
          ],
        ]);
      }
    }

    switch (key) {
      case 'mutilated': // Broken crown and split visor
        plate([3, 8, 15, 16, 24, 4, 33, 16, 45, 8, 40, 26, 32, 21, 16, 21, 8, 26]);
        plate([
          9,
          29,
          17,
          25,
          31,
          25,
          39,
          29,
          33,
          39,
          26,
          44,
          26,
          35,
          33,
          30,
          15,
          30,
          22,
          35,
          22,
          44,
          15,
          39,
        ]);
      case 'light': // Aperture
        repeat(8, [-2, -21, 4, -21, 2, -13, -2, -13]);
        circle(24, 24, 10);
        circle(24, 24, 5);
      case 'dark': // Eclipse with a four-point beacon
        path.moveTo(29, 4);
        path.cubicTo(1, -1, -7, 42, 23, 44);
        path.quadraticBezierTo(38, 45, 44, 29);
        path.cubicTo(24, 40, 11, 15, 29, 4);
        path.close();
        plate([34, 6, 36, 14, 43, 17, 36, 19, 33, 26, 31, 19, 25, 17, 31, 14]);
      case 'oled': // Split lightning
        plate([21, 4, 38, 4, 26, 18, 42, 18, 12, 45, 21, 26, 6, 26]);
        plate([6, 19, 15, 5, 11, 5, 2, 19]);
        plate([42, 24, 30, 37, 35, 37, 46, 24]);
      case 'system': // Twin processors
        repeat(4, [-11, -19, 4, -19, 4, -15, -9, -15, -15, -9, -19, -9, -19, -11]);
        plate([13, 19, 19, 13, 31, 13, 19, 35, 13, 35]);
        plate([35, 13, 35, 29, 29, 35, 23, 35]);
      case 'systemLight': // Sunrise behind scan lines
        path.moveTo(7, 25);
        path.arcToPoint(const Offset(41, 25), radius: const Radius.circular(17));
        path.lineTo(34, 25);
        path.arcToPoint(const Offset(14, 25), radius: const Radius.circular(10), clockwise: false);
        path.close();
        plate([3, 28, 45, 28, 41, 33, 7, 33]);
        plate([10, 36, 38, 36, 34, 40, 14, 40]);
        plate([22, 21, 26, 21, 26, 25, 22, 25]);
      case 'matrix': // Staggered data rails
        for (var i = 0; i < 5; i++) {
          final x = 5.0 + 8 * i;
          final y = [12.0, 5.0, 16.0, 8.0, 4.0][i];
          plate([x, y, x + 5, y, x + 5, y + 18, x, y + 23]);
          plate([x, y + 27, x + 5, y + 22, x + 5, y + 27, x, y + 29]);
        }
      case 'rose': // Serrated bloom
        repeat(6, [-2, -9, -6, -17, 0, -22, 7, -17, 3, -10]);
        plate([17, 21, 24, 17, 31, 21, 31, 27, 24, 31, 17, 27]);
        circle(24, 24, 3);
      case 'peach':
        path.moveTo(23, 16);
        path.cubicTo(-1, 5, -2, 40, 23, 44);
        path.cubicTo(47, 41, 51, 10, 30, 14);
        path.cubicTo(35, 21, 33, 32, 26, 38);
        path.quadraticBezierTo(32, 23, 23, 16);
        path.close();
        plate([21, 11, 29, 3, 41, 3, 33, 10]);
        plate([18, 11, 10, 9, 7, 4, 15, 5]);
      case 'grok': // Orbital lens with diagonal slit
        plate([3, 24, 15, 11, 32, 11, 26, 17, 18, 17, 11, 24, 16, 29, 11, 34]);
        plate([45, 24, 33, 37, 16, 37, 22, 31, 30, 31, 37, 24, 32, 19, 37, 14]);
        plate([5, 45, 22, 21, 43, 3, 26, 27]);
      case 'darkGrok':
        repeat(3, [-3, -6, -10, -14, -4, -21, 12, -16, 1, -15, 4, -8]);
        circle(24, 24, 5);
      case 'metel':
        repeat(6, [
          -2,
          -6,
          -2,
          -11,
          -7,
          -15,
          -5,
          -18,
          -2,
          -16,
          -2,
          -22,
          2,
          -22,
          2,
          -16,
          5,
          -18,
          7,
          -15,
          2,
          -11,
          2,
          -6,
        ]);
        circle(24, 24, 4);
      case 'itshnik': // Terminal cartridge
        plate([4, 13, 12, 5, 44, 5, 44, 35, 36, 43, 4, 43]);
        plate([8, 15, 14, 9, 40, 9, 40, 33, 34, 39, 8, 39]);
        plate([12, 17, 15, 14, 25, 23, 15, 33, 12, 30, 19, 23]);
        plate([23, 30, 36, 30, 33, 34, 20, 34]);
      case 'resident': // Containment mask
        plate([5, 14, 15, 4, 33, 4, 43, 14, 39, 30, 33, 35, 28, 27, 20, 27, 15, 35, 9, 30]);
        plate([10, 14, 22, 19, 20, 24, 12, 21]);
        plate([38, 14, 26, 19, 28, 24, 36, 21]);
        plate([16, 38, 21, 30, 27, 30, 32, 38, 28, 44, 20, 44]);
        circle(24, 37, 3);
      default:
        repeat(4, [-2, -21, 2, -21, 2, -8, -2, -8]);
        circle(24, 24, 5);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _shapes.putIfAbsent(key, () => _emblem(key));
    canvas.save();
    canvas.scale(size.shortestSide / 48);
    canvas.drawPath(path, Paint()..color = ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThemeGlyphPainter old) => key != old.key || ink != old.ink;
}
