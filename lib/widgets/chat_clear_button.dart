import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// «Очистить чат» в «AdaCode»: однотонная кнопка с метёлкой и искрой.
///
/// Без градиентов и цветного свечения — только нейтральные тона темы.
/// Подложка при нажатии заливается плавно (AnimatedContainer), а искра
/// мягко вспыхивает. Двойного нажатия нет: в «AdaCode» оно ничего не удаляет.
class ChatClearButton extends StatefulWidget {
  const ChatClearButton({
    super.key,
    required this.onPressed,
    this.size = 36,
    this.glyphSize = 20,
    this.semanticLabel,
  });

  final VoidCallback? onPressed;

  /// Видимый диаметр круга.
  final double size;

  /// Размер знака внутри круга.
  final double glyphSize;

  /// Подпись для экранного диктора.
  final String? semanticLabel;

  @override
  State<ChatClearButton> createState() => _ChatClearButtonState();
}

class _ChatClearButtonState extends State<ChatClearButton> {
  bool _down = false;

  void _setDown(bool value) {
    if (_down == value) return;
    setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = widget.onPressed != null;
    final ink = cs.onSurfaceVariant;
    // Видимое кольцо меньше области нажатия: палец не обязан попадать
    // точно в круг.
    final hit = math.max(44.0, widget.size + 8);
    final base = cs.surfaceContainerHigh.withValues(alpha: 0.55);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        opacity: enabled ? 1 : 0.4,
        child: IgnorePointer(
          ignoring: !enabled,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => _setDown(true) : null,
            onTapUp: enabled ? (_) => _setDown(false) : null,
            onTapCancel: enabled ? () => _setDown(false) : null,
            onTap: enabled ? widget.onPressed : null,
            child: SizedBox(
              width: hit,
              height: hit,
              child: Center(
                child: AnimatedScale(
                  scale: _down ? 0.93 : 1.0,
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color.alphaBlend(
                        ink.withValues(alpha: _down ? 0.16 : 0.0),
                        base,
                      ),
                      border: Border.all(
                        color: ink.withValues(alpha: _down ? 0.32 : 0.20),
                        width: 1,
                      ),
                    ),
                    child: Center(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: _down ? 1 : 0),
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        builder: (context, spark, _) => CustomPaint(
                          size: Size.square(widget.glyphSize),
                          painter: _BroomSweepPainter(ink: ink, spark: spark),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Метёлка, сметающая чат: ручка, трапециевидная колодка со щетиной и
/// маленькая искра слева сверху. Рисуется в сетке 24×24 и масштабируется
/// под `glyphSize`.
class _BroomSweepPainter extends CustomPainter {
  const _BroomSweepPainter({required this.ink, required this.spark});

  final Color ink;

  /// 0 — покой, 1 — нажатие: искра чуть крупнее.
  final double spark;

  static Path _star(Offset c, double r) {
    final k = r * 0.26;
    return Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + k, c.dy - k, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + k, c.dy + k, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - k, c.dy + k, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - k, c.dy - k, c.dx, c.dy - r)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0);

    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Ручка: от правого верхнего угла к колодке; конец чуть заходит в
    // колодку, чтобы не было шва.
    canvas.drawLine(const Offset(19.6, 4.6), const Offset(12.2, 12.0), stroke);

    // Колодка: короткая грань у ручки (A→B), длинная — край щетины (C→D).
    // Три равных пучка с одинаковыми просветами; низ — одна прямая линия.
    const a = Offset(11.0, 10.2);
    const b = Offset(14.0, 13.2);
    const c = Offset(5.86, 13.54);
    const d = Offset(10.66, 18.34);
    Offset lerp(Offset p, Offset q, double t) =>
        Offset(p.dx + (q.dx - p.dx) * t, p.dy + (q.dy - p.dy) * t);
    const cuts = [
      [0.0, 0.27],
      [0.38, 0.62],
      [0.73, 1.0],
    ];
    final fill = Paint()..color = ink;
    for (final cut in cuts) {
      final p0 = lerp(a, b, cut[0]);
      final p1 = lerp(a, b, cut[1]);
      final q0 = lerp(c, d, cut[0]);
      final q1 = lerp(c, d, cut[1]);
      final wedge = Path()
        ..moveTo(p0.dx, p0.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(q1.dx, q1.dy)
        ..lineTo(q0.dx, q0.dy)
        ..close();
      canvas.drawPath(wedge, fill);
    }

    // Искра: в покое маленькая, при нажатии чуть крупнее.
    final r = 2.0 + 0.5 * spark.clamp(0.0, 1.0);
    canvas.drawPath(_star(const Offset(5.0, 5.2), r), Paint()..color = ink);

    canvas.restore();
  }

  @override
  bool shouldRepaint(_BroomSweepPainter old) =>
      old.ink != ink || old.spark != spark;
}
