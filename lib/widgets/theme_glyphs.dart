import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Рисованный значок темы для барабана. У каждой темы своя палитра и свой
/// силуэт, поэтому карточки различаются не только подписью.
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
    final onDark = Theme.of(context).brightness == Brightness.dark;
    final (primary, secondary) = _paletteFor(themeKey, onDark);
    // Значок — полупрозрачная «стеклянная» эмблема: не спорит с карточкой
    // и выглядит легче, особенно у соседних тем.
    final amount = selection ?? (selected ? 1.0 : 0.0);
    return Opacity(
      opacity: .68 + .16 * amount,
      child: RepaintBoundary(
        child: CustomPaint(
          isComplex: true,
          size: Size.square(size),
          painter: _ThemeGlyphPainter(
            themeKey: themeKey,
            primary: primary,
            secondary: secondary,
            onDark: onDark,
            selected: .65,
          ),
        ),
      ),
    );
  }
}

(Color, Color) _paletteFor(String key, bool onDark) {
  return switch (key) {
    'mutilated' => (const Color(0xFFFF4D6D), const Color(0xFFFFC2CC)),
    'light' => (
      onDark ? const Color(0xFFFFC857) : const Color(0xFFE69A00),
      const Color(0xFFFFF3C4),
    ),
    'dark' => (const Color(0xFF8FA7FF), const Color(0xFFE0E8FF)),
    'oled' => (const Color(0xFFFFE45C), const Color(0xFF5DE8FF)),
    'system' => (const Color(0xFF9BB7FF), const Color(0xFFFFD27A)),
    'systemLight' => (
      onDark ? const Color(0xFFFFA45B) : const Color(0xFFE07A2E),
      const Color(0xFFFFE7B8),
    ),
    'matrix' => (const Color(0xFF3CFF88), const Color(0xFFB6FFD2)),
    'rose' => (const Color(0xFFFF6F9F), const Color(0xFFFFD2E0)),
    'peach' => (
      onDark ? const Color(0xFFFFA36C) : const Color(0xFFE8854A),
      const Color(0xFFFFE0C7),
    ),
    'grok' => (
      onDark ? const Color(0xFFE8E8F5) : const Color(0xFF4B45C9),
      onDark ? const Color(0xFFB9A8FF) : const Color(0xFF8E7BFF),
    ),
    'darkGrok' => (const Color(0xFF9D8CFF), const Color(0xFFE3DCFF)),
    'metel' => (
      onDark ? const Color(0xFF9FE8FF) : const Color(0xFF2D9CC4),
      const Color(0xFFFFFFFF),
    ),
    _ => (const Color(0xFFB8B8C8), const Color(0xFFFFFFFF)),
  };
}

class _ThemeGlyphPainter extends CustomPainter {
  const _ThemeGlyphPainter({
    required this.themeKey,
    required this.primary,
    required this.secondary,
    required this.onDark,
    required this.selected,
  });

  final String themeKey;
  final Color primary;
  final Color secondary;
  final bool onDark;
  final double selected;

  Paint _fill(Color color) => Paint()
    ..color = color
    ..isAntiAlias = true;

  Paint _line(Color color, [double width = 5]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  Path _star(double cx, double cy, double r) {
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final angle = -math.pi / 2 + i * math.pi / 4;
      final radius = i.isEven ? r : r * 0.30;
      final point = Offset(
        cx + math.cos(angle) * radius,
        cy + math.sin(angle) * radius,
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  void _arrowHead(Canvas canvas, Offset tip, double angle) {
    const length = 7.0;
    final back = tip - Offset(math.cos(angle), math.sin(angle)) * length;
    final perp = Offset(-math.sin(angle), math.cos(angle)) * 4.0;
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(back.dx + perp.dx, back.dy + perp.dy)
      ..lineTo(back.dx - perp.dx, back.dy - perp.dy)
      ..close();
    canvas.drawPath(path, _fill(primary));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.shortestSide / 100);

    // Мягкая стеклянная подложка: значок читается и на светлой, и на тёмной
    // карточке, а свечение подчёркивает его собственный цвет.
    const center = Offset(50, 50);
    // Faceted metal rim. The glyph is a stable layer during carousel motion.
    final rim = Rect.fromCircle(center: center, radius: 42);
    canvas.drawArc(
      rim,
      -.72,
      math.pi * 2,
      false,
      _line(primary, 2.4)
        ..shader = SweepGradient(
          colors: [
            secondary.withValues(alpha: .13),
            primary.withValues(alpha: .68),
            Colors.white.withValues(alpha: .72),
            secondary.withValues(alpha: .32),
            primary.withValues(alpha: .66),
            secondary.withValues(alpha: .13),
          ],
        ).createShader(rim),
    );
    canvas.drawPath(_star(80, 20, 5), _fill(secondary.withValues(alpha: .90)));
    canvas.drawCircle(
      center,
      47,
      Paint()
        ..shader = RadialGradient(
          colors: [
            primary.withValues(alpha: .17 + .11 * selected),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: 47)),
    );
    canvas.drawCircle(
      center,
      38,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.42, -0.55),
          radius: 1.05,
          colors: [
            onDark
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.62),
            onDark
                ? Colors.black.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.26),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: 38)),
    );
    canvas.drawCircle(
      center,
      38,
      _line(primary.withValues(alpha: .25 + .21 * selected), 1.8),
    );
    // Стеклянный блик сверху слева — общий, но лёгкий штрих, который
    // делает эмблему объёмнее и не мешает собственному силуэту темы.
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 32),
      math.pi * 1.06,
      math.pi * 0.44,
      false,
      _line(Colors.white.withValues(alpha: onDark ? 0.16 : 0.42), 1.8),
    );

    switch (themeKey) {
      case 'mutilated':
        _paintMutilated(canvas);
      case 'light':
        _paintLight(canvas);
      case 'dark':
        _paintDark(canvas);
      case 'oled':
        _paintCyber(canvas);
      case 'system':
        _paintSystem(canvas);
      case 'systemLight':
        _paintSystemLight(canvas);
      case 'matrix':
        _paintMatrix(canvas);
      case 'rose':
        _paintRose(canvas);
      case 'peach':
        _paintPeach(canvas);
      case 'grok':
        _paintGrok(canvas);
      case 'darkGrok':
        _paintDarkGrok(canvas);
      case 'metel':
        _paintMetel(canvas);
    }

    canvas.restore();
  }

  void _paintLight(Canvas canvas) {
    const c = Offset(50, 50);
    canvas.drawCircle(
      c,
      24,
      Paint()
        ..color = primary.withValues(alpha: 0.38)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawCircle(
      c,
      15,
      Paint()
        ..shader = RadialGradient(
          colors: [Color.lerp(primary, Colors.white, 0.82)!, primary],
        ).createShader(Rect.fromCircle(center: c, radius: 15)),
    );
    canvas.drawCircle(c, 9, _line(Colors.white.withValues(alpha: 0.42), 2));
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final inner = 23.0;
      final outer = i.isEven ? 34.0 : 30.0;
      canvas.drawLine(
        Offset(50 + math.cos(a) * inner, 50 + math.sin(a) * inner),
        Offset(50 + math.cos(a) * outer, 50 + math.sin(a) * outer),
        _line(primary, 5),
      );
    }
  }

  void _paintDark(Canvas canvas) {
    final outer = Path()
      ..addOval(Rect.fromCircle(center: const Offset(48, 50), radius: 22));
    final cut = Path()
      ..addOval(Rect.fromCircle(center: const Offset(59, 42), radius: 19));
    final crescent = Path.combine(PathOperation.difference, outer, cut);
    canvas.drawPath(
      crescent,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(primary, Colors.white, 0.45)!, primary],
        ).createShader(const Rect.fromLTWH(24, 26, 50, 48)),
    );
    canvas.drawPath(_star(72, 27, 7.5), _fill(secondary));
    canvas.drawPath(_star(30, 24, 4.8), _fill(secondary));
    canvas.drawPath(_star(74, 68, 4.2), _fill(secondary));
    canvas.drawCircle(const Offset(62, 70), 1.6, _fill(secondary));
    // Созвездие: тонкие нити связывают звёзды в отдельный рисунок.
    final thread = Path()
      ..moveTo(30, 24)
      ..lineTo(72, 27)
      ..lineTo(74, 68)
      ..lineTo(62, 70);
    canvas.drawPath(
      thread,
      _line(secondary.withValues(alpha: 0.38), 1.2)
        ..style = PaintingStyle.stroke,
    );
  }

  void _paintMutilated(Canvas canvas) {
    final left = Path()
      ..moveTo(50, 78)
      ..cubicTo(30, 64, 19, 50, 19, 37)
      ..cubicTo(19, 23, 36, 18, 50, 33)
      ..close();
    final right = Path()
      ..moveTo(50, 78)
      ..cubicTo(70, 64, 81, 50, 81, 37)
      ..cubicTo(81, 23, 64, 18, 50, 33)
      ..close();

    canvas.save();
    canvas.translate(50, 78);
    canvas.rotate(-0.16);
    canvas.translate(-52, -78);
    canvas.drawPath(
      left,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(primary, Colors.white, 0.38)!, primary],
        ).createShader(const Rect.fromLTWH(19, 18, 31, 60)),
    );
    canvas.restore();

    canvas.save();
    canvas.translate(50, 78);
    canvas.rotate(0.16);
    canvas.translate(-48, -78);
    canvas.drawPath(
      right,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [primary, Color.lerp(primary, Colors.black, 0.30)!],
        ).createShader(const Rect.fromLTWH(50, 18, 31, 60)),
    );
    canvas.restore();

    final drop = Path()
      ..moveTo(50, 80)
      ..cubicTo(45, 86, 45, 91, 50, 91)
      ..cubicTo(55, 91, 55, 86, 50, 80)
      ..close();
    canvas.drawPath(drop, _fill(secondary));
  }

  void _paintCyber(Canvas canvas) {
    // Неоновая подсветка над городом.
    canvas.drawRect(
      const Rect.fromLTWH(20, 44, 60, 30),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [secondary.withValues(alpha: 0.26), Colors.transparent],
        ).createShader(const Rect.fromLTWH(20, 44, 60, 30)),
    );

    const buildings = <(double, double, bool)>[
      (24, 20, false),
      (34, 38, true),
      (44, 28, false),
      (54, 46, true),
      (65, 32, false),
    ];
    const baseY = 74.0;
    for (final (x, h, hot) in buildings) {
      final color = hot ? secondary : primary;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, baseY - h, 8, h),
          const Radius.circular(1.5),
        ),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(color, Colors.white, 0.36)!, color],
          ).createShader(Rect.fromLTWH(x, baseY - h, 8, h)),
      );
      // Окошки-клетки.
      for (var y = baseY - h + 5; y < baseY - 4; y += 6) {
        canvas.drawRect(
          Rect.fromLTWH(x + 2, y, 1.8, 2.2),
          _fill(const Color(0xCC0B0B12)),
        );
        canvas.drawRect(
          Rect.fromLTWH(x + 4.6, y, 1.8, 2.2),
          _fill(const Color(0xCC0B0B12)),
        );
      }
    }
    // Яркая линия горизонта.
    canvas.drawLine(
      const Offset(21, 75.5),
      const Offset(77, 75.5),
      _line(secondary.withValues(alpha: 0.85), 3),
    );
    // Скоростной штрих неона.
    canvas.drawLine(
      const Offset(75, 22),
      const Offset(66, 35),
      _line(primary, 5),
    );
    canvas.drawLine(
      const Offset(82, 29),
      const Offset(76, 37),
      _line(secondary.withValues(alpha: 0.85), 3.5),
    );
  }

  void _paintSystem(Canvas canvas) {
    const c = Offset(50, 50);
    final orbit = Rect.fromCircle(center: c, radius: 29);
    final line = _line(primary, 4);

    // Две встречные стрелки — «система решает сама».
    const startTop = math.pi * 0.95;
    const sweep = math.pi * 0.78;
    canvas.drawArc(orbit, startTop, sweep, false, line);
    final topEnd = startTop + sweep;
    _arrowHead(
      canvas,
      Offset(50 + math.cos(topEnd) * 29, 50 + math.sin(topEnd) * 29),
      topEnd + math.pi / 2,
    );

    const startBottom = math.pi * 0.95 + math.pi;
    canvas.drawArc(orbit, startBottom, sweep, false, line);
    final bottomEnd = startBottom + sweep;
    _arrowHead(
      canvas,
      Offset(50 + math.cos(bottomEnd) * 29, 50 + math.sin(bottomEnd) * 29),
      bottomEnd + math.pi / 2,
    );

    // Внутри — половинка солнца и половинка луны.
    final disc = Path()..addOval(Rect.fromCircle(center: c, radius: 18));
    canvas.save();
    canvas.clipPath(disc);
    canvas.drawRect(const Rect.fromLTWH(30, 30, 20, 40), _fill(primary));
    canvas.drawRect(
      const Rect.fromLTWH(50, 30, 20, 40),
      _fill(secondary.withValues(alpha: 0.85)),
    );
    // Тень-полумесяц на правой половине.
    canvas.drawCircle(
      const Offset(57, 46),
      14,
      _fill(primary.withValues(alpha: 0.62)),
    );
    canvas.restore();
    canvas.drawCircle(c, 18, _line(primary.withValues(alpha: 0.85), 2.4));
  }

  void _paintSystemLight(Canvas canvas) {
    // Монитор с солнцем внутри: светлая автоматическая тема.
    final frame = RRect.fromRectAndRadius(
      const Rect.fromLTWH(23, 23, 54, 39),
      const Radius.circular(8),
    );
    canvas.drawRRect(frame, _fill(primary.withValues(alpha: 0.16)));
    canvas.drawRRect(frame, _line(primary, 4.2));

    const sun = Offset(44, 42);
    canvas.drawCircle(
      sun,
      14,
      Paint()
        ..color = primary.withValues(alpha: 0.32)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(sun, 8, _fill(primary));
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      canvas.drawLine(
        Offset(sun.dx + math.cos(a) * 11, sun.dy + math.sin(a) * 11),
        Offset(sun.dx + math.cos(a) * 14, sun.dy + math.sin(a) * 14),
        _line(primary, 2.6),
      );
    }
    canvas.drawPath(_star(65, 36, 6), _fill(secondary));
    canvas.drawPath(_star(68, 50, 3.4), _fill(secondary));

    canvas.drawLine(
      const Offset(50, 62),
      const Offset(50, 72),
      _line(primary, 4),
    );
    canvas.drawLine(
      const Offset(38, 75),
      const Offset(62, 75),
      _line(primary, 4),
    );
  }

  void _paintMatrix(Canvas canvas) {
    final screen = RRect.fromRectAndRadius(
      const Rect.fromLTWH(22, 18, 56, 66),
      const Radius.circular(10),
    );
    canvas.drawRRect(screen, _fill(const Color(0xFF06140D)));
    canvas.drawRRect(screen, _line(primary.withValues(alpha: 0.75), 3));

    // Вертикальные столбцы цифрового дождя.
    final columns = <int>[31, 41, 51, 61, 71];
    for (var col = 0; col < columns.length; col++) {
      final x = columns[col].toDouble();
      final offset = (col * 13) % 22;
      for (var row = 0; row < 7; row++) {
        final y = 25.0 + offset + row * 7.0;
        if (y > 74) break;
        if ((row + col) % 4 == 3) continue;
        final fade = (1 - ((y - 25) / 55)).clamp(0.12, 1.0);
        final head = row == 0 || (row + col) % 5 == 0;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, 5, 3.6),
            const Radius.circular(1.6),
          ),
          _fill(
            (head ? secondary : primary).withValues(alpha: 0.20 + 0.72 * fade),
          ),
        );
      }
    }
    // Лёгкий скан-луч.
    canvas.drawRect(
      const Rect.fromLTWH(25, 66, 50, 1.6),
      _fill(primary.withValues(alpha: 0.25)),
    );
  }

  void _paintRose(Canvas canvas) {
    // Стебель и лист.
    final stem = Path()
      ..moveTo(50, 85)
      ..cubicTo(49, 74, 52, 65, 50, 58);
    canvas.drawPath(stem, _line(primary, 4));
    canvas.save();
    canvas.translate(60, 75);
    canvas.rotate(-0.62);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 17, height: 8),
      Paint()
        ..shader = LinearGradient(colors: [secondary, primary]).createShader(
          Rect.fromCenter(center: Offset.zero, width: 17, height: 8),
        ),
    );
    canvas.restore();

    // Внешние лепестки.
    for (var i = 0; i < 5; i++) {
      canvas.save();
      canvas.translate(50, 40);
      canvas.rotate(i * 2 * math.pi / 5);
      final petal = Path()
        ..moveTo(0, -5)
        ..cubicTo(-13, -9, -15, -24, 0, -27)
        ..cubicTo(15, -24, 13, -9, 0, -5)
        ..close();
      canvas.drawPath(
        petal,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(primary, Colors.white, 0.34)!, primary],
          ).createShader(const Rect.fromLTWH(-15, -27, 30, 24)),
      );
      canvas.restore();
    }
    // Внутренние лепестки.
    for (var i = 0; i < 5; i++) {
      canvas.save();
      canvas.translate(50, 40);
      canvas.rotate(i * 2 * math.pi / 5 + math.pi / 5);
      final petal = Path()
        ..moveTo(0, -3)
        ..cubicTo(-9, -6, -10, -16, 0, -19)
        ..cubicTo(10, -16, 9, -6, 0, -3)
        ..close();
      canvas.drawPath(petal, _fill(secondary.withValues(alpha: 0.88)));
      canvas.restore();
    }
    canvas.drawCircle(
      const Offset(50, 40),
      5,
      _fill(Color.lerp(primary, Colors.white, 0.65)!),
    );
  }

  void _paintPeach(Canvas canvas) {
    final body = Path()
      ..moveTo(50, 79)
      ..cubicTo(25, 73, 18, 52, 24, 38)
      ..cubicTo(30, 24, 44, 24, 50, 32)
      ..cubicTo(56, 24, 70, 24, 76, 38)
      ..cubicTo(82, 52, 75, 73, 50, 79)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 0.95,
          colors: [
            Color.lerp(primary, Colors.white, 0.60)!,
            primary,
            Color.lerp(primary, const Color(0xFFFF5C5C), 0.30)!,
          ],
          stops: const [0.0, 0.60, 1.0],
        ).createShader(const Rect.fromLTWH(20, 26, 60, 54)),
    );
    // Бороздка плода.
    final cleft = Path()
      ..moveTo(50, 32)
      ..quadraticBezierTo(45, 55, 50, 79);
    canvas.drawPath(
      cleft,
      _line(
        Color.lerp(primary, Colors.black, 0.28)!.withValues(alpha: 0.5),
        2.2,
      ),
    );
    // Блик.
    canvas.drawArc(
      const Rect.fromLTWH(29, 36, 20, 24),
      math.pi * 0.85,
      math.pi * 0.55,
      false,
      _line(Colors.white.withValues(alpha: 0.42), 2.6),
    );
    // Лист и черешок.
    canvas.drawLine(
      const Offset(50, 32),
      const Offset(56, 21),
      _line(primary, 3.4),
    );
    canvas.save();
    canvas.translate(63, 25);
    canvas.rotate(-0.55);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 19, height: 9),
      Paint()
        ..shader = LinearGradient(colors: [secondary, primary]).createShader(
          Rect.fromCenter(center: Offset.zero, width: 19, height: 9),
        ),
    );
    canvas.restore();
  }

  void _paintGrok(Canvas canvas) {
    // Орбита.
    canvas.save();
    canvas.translate(50, 50);
    canvas.rotate(-0.52);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 68, height: 24),
      _line(primary, 3.6),
    );
    // Две планеты на орбите — рисунок сразу читается как «грок», а не
    // просто звезда в кольце.
    canvas.drawCircle(
      const Offset(-30, 1),
      4.2,
      _fill(Color.lerp(secondary, Colors.white, 0.35)!),
    );
    canvas.drawCircle(const Offset(28, -3), 2.6, _fill(primary));
    canvas.restore();
    // Сияющая звезда в центре.
    canvas.drawCircle(
      const Offset(50, 50),
      19,
      Paint()
        ..color = primary.withValues(alpha: 0.30)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(
      _star(50, 50, 15),
      Paint()
        ..shader =
            RadialGradient(
              colors: [Colors.white, secondary, primary],
              stops: const [0.0, 0.45, 1.0],
            ).createShader(
              Rect.fromCircle(center: const Offset(50, 50), radius: 15),
            ),
    );
    canvas.drawCircle(const Offset(50, 50), 2.8, _fill(Colors.white));
    canvas.drawPath(_star(73, 30, 5.2), _fill(secondary));
  }

  void _paintDarkGrok(Canvas canvas) {
    const c = Offset(50, 50);
    // Тёмная сфера-затмение.
    canvas.drawCircle(
      c,
      20,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF08060D),
            Color.lerp(primary, Colors.black, 0.55)!,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: 20)),
    );
    canvas.drawCircle(c, 20, _line(primary, 4));
    canvas.drawCircle(c, 20, _line(secondary.withValues(alpha: 0.45), 1.4));
    // Узкий светящийся серп.
    final outer = Path()..addOval(Rect.fromCircle(center: c, radius: 15));
    final cut = Path()
      ..addOval(Rect.fromCircle(center: const Offset(55, 44), radius: 14));
    canvas.drawPath(
      Path.combine(PathOperation.difference, outer, cut),
      _fill(Color.lerp(primary, Colors.white, 0.35)!.withValues(alpha: 0.65)),
    );
    canvas.drawPath(_star(72, 28, 7.5), _fill(secondary));
    canvas.drawCircle(
      const Offset(28, 31),
      2.2,
      _fill(secondary.withValues(alpha: 0.85)),
    );
    canvas.drawCircle(
      const Offset(76, 66),
      1.7,
      _fill(primary.withValues(alpha: 0.85)),
    );
  }

  void _paintMetel(Canvas canvas) {
    canvas.drawCircle(
      const Offset(50, 50),
      26,
      Paint()
        ..color = primary.withValues(alpha: 0.26)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    // Две закрученные дуги метели.
    final swirl = Rect.fromCircle(center: const Offset(50, 50), radius: 34);
    final swirlPaint = _line(secondary.withValues(alpha: 0.42), 2.2);
    canvas.drawArc(swirl, -0.5, 1.45, false, swirlPaint);
    canvas.drawArc(swirl, math.pi - 0.5, 1.45, false, swirlPaint);
    // Ледяная пыль вокруг хлопьев.
    for (final (x, y, r) in const [
      (21.0, 26.0, 1.8),
      (79.0, 31.0, 1.5),
      (72.0, 75.0, 1.6),
      (24.0, 70.0, 1.3),
    ]) {
      canvas.drawCircle(
        Offset(x, y),
        r,
        _fill(secondary.withValues(alpha: 0.72)),
      );
    }

    // Шестилучевая снежинка с веточками.
    final arm = _line(primary, 4.2);
    for (var i = 0; i < 6; i++) {
      canvas.save();
      canvas.translate(50, 50);
      canvas.rotate(i * math.pi / 3);
      canvas.drawLine(const Offset(0, 0), const Offset(0, -28), arm);
      canvas.drawLine(const Offset(0, -20), const Offset(-7, -27), arm);
      canvas.drawLine(const Offset(0, -20), const Offset(7, -27), arm);
      canvas.drawLine(const Offset(0, -12), const Offset(-6, -18), arm);
      canvas.drawLine(const Offset(0, -12), const Offset(6, -18), arm);
      canvas.drawCircle(const Offset(0, -29), 2.2, _fill(secondary));
      canvas.restore();
    }
    canvas.drawCircle(const Offset(50, 50), 4.4, _fill(secondary));
    canvas.drawCircle(const Offset(50, 50), 4.4, _line(primary, 2));
  }

  @override
  bool shouldRepaint(covariant _ThemeGlyphPainter old) =>
      old.themeKey != themeKey ||
      old.primary != primary ||
      old.secondary != secondary ||
      old.onDark != onDark ||
      old.selected != selected;
}
