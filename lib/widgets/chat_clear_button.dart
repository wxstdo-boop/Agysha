import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';
import 'press_scale.dart';

/// «Очистить чат» — одна кнопка для «AdaCode» и чата Ады.
///
/// Вместо стандартной метёлки — свой знак: комета со следом и искрой.
/// Круг с акцентным градиентом и мягким свечением. При нажатии след
/// прочерчивается заново и искра вспыхивает: отклик виден, но постоянной
/// петли нет — в покое кнопка не жжёт кадры.
class ChatClearButton extends StatefulWidget {
  const ChatClearButton({
    super.key,
    required this.onPressed,
    this.onDoubleTap,
    this.size = 36,
    this.glyphSize = 20,
    this.semanticLabel,
  });

  final VoidCallback? onPressed;
  final VoidCallback? onDoubleTap;

  /// Видимый диаметр круга.
  final double size;

  /// Размер знака внутри круга.
  final double glyphSize;

  /// Подпись для экранного диктора.
  final String? semanticLabel;

  @override
  State<ChatClearButton> createState() => _ChatClearButtonState();
}

class _ChatClearButtonState extends State<ChatClearButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    value: 1,
  );

  void _pulse() {
    if (MotionPrefs.shouldReduceMotion) return;
    _sweep.forward(from: 0);
  }

  void _tap() {
    widget.onPressed?.call();
    _pulse();
  }

  void _doubleTap() {
    widget.onDoubleTap?.call();
    _pulse();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = widget.onPressed != null;
    final accent = cs.primary;
    final spark = Color.lerp(accent, cs.tertiary, 0.55) ?? accent;
    // Видимое кольцо меньше области нажатия: палец не обязан попадать
    // точно в круг.
    final hit = math.max(44.0, widget.size + 8);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        opacity: enabled ? 1 : 0.45,
        child: IgnorePointer(
          ignoring: !enabled,
          child: PressScale(
            pressedScale: 0.88,
            enableTilt: true,
            duration: const Duration(milliseconds: 130),
            releaseDuration: const Duration(milliseconds: 260),
            maxTiltAngle: 0.20,
            pressTint: accent,
            pressTintStrength: 0.10,
            pressTintRadius: BorderRadius.circular(999),
            child: SizedBox(
              width: hit,
              height: hit,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        accent.withValues(alpha: 0.24),
                        cs.surfaceContainerHigh.withValues(alpha: 0.55),
                        accent.withValues(alpha: 0.10),
                      ],
                      stops: const [0.0, 0.55, 1.0],
                    ),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.46),
                      width: 1.1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.20),
                        blurRadius: 9,
                        spreadRadius: -2,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      splashColor: accent.withValues(alpha: 0.16),
                      highlightColor: accent.withValues(alpha: 0.08),
                      onTap: enabled ? _tap : null,
                      onDoubleTap: enabled && widget.onDoubleTap != null
                          ? _doubleTap
                          : null,
                      child: SizedBox(
                        width: widget.size,
                        height: widget.size,
                        child: Center(
                          child: AnimatedBuilder(
                            animation: _sweep,
                            builder: (context, _) => CustomPaint(
                              size: Size.square(widget.glyphSize),
                              painter: _CometSweepPainter(
                                progress: _sweep.value,
                                ink: accent,
                                spark: spark,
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
          ),
        ),
      ),
    );
  }
}

/// Комета, сметающая чат: дуга следа из левого нижнего угла к правому
/// верхнему, искра на острие и звёздная пыль позади.
class _CometSweepPainter extends CustomPainter {
  const _CometSweepPainter({
    required this.progress,
    required this.ink,
    required this.spark,
  });

  final double progress;
  final Color ink;
  final Color spark;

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
    final p = progress.clamp(0.0, 1.0);
    canvas.save();
    canvas.scale(size.width / 20.0);

    // Знак нарисован в сетке 20×20 и масштабируется под glyphSize.
    final sweepT = Curves.easeOutCubic.transform((p / 0.62).clamp(0.0, 1.0));
    if (sweepT > 0) {
      final tail = Path()
        ..moveTo(3.0, 16.0)
        ..quadraticBezierTo(5.2, 8.2, 14.2, 4.9);
      for (final metric in tail.computeMetrics()) {
        final cut = metric.extractPath(0, metric.length * sweepT);
        canvas.drawPath(
          cut,
          Paint()
            ..color = ink.withValues(alpha: 0.20)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.4
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawPath(
          cut,
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    // Искра на острие: появляется с лёгким перелётом и доворотом.
    final sparkT = Curves.easeOutBack.transform(
      ((p - 0.42) / 0.58).clamp(0.0, 1.0),
    );
    if (sparkT > 0) {
      const c = Offset(14.4, 4.8);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate((1 - sparkT) * -0.55);
      canvas.scale(sparkT);
      canvas.translate(-c.dx, -c.dy);
      canvas.drawPath(
        _star(c, 4.1),
        Paint()..color = spark.withValues(alpha: 0.30),
      );
      canvas.drawPath(_star(c, 2.7), Paint()..color = spark);
      canvas.restore();
    }

    // Маленькая искра-спутник.
    final smallT = Curves.easeOutCubic.transform(
      ((p - 0.60) / 0.40).clamp(0.0, 1.0),
    );
    if (smallT > 0) {
      canvas.drawPath(
        _star(const Offset(17.1, 10.4), 1.9 * smallT),
        Paint()..color = spark.withValues(alpha: 0.85),
      );
    }

    // Звёздная пыль позади кометы.
    final dustT = Curves.easeOutCubic.transform(
      ((p - 0.15) / 0.50).clamp(0.0, 1.0),
    );
    if (dustT > 0) {
      canvas.drawCircle(
        const Offset(3.6, 18.0),
        0.85 * dustT,
        Paint()..color = ink.withValues(alpha: 0.55 * dustT),
      );
      canvas.drawCircle(
        const Offset(1.8, 13.0),
        0.65 * dustT,
        Paint()..color = ink.withValues(alpha: 0.38 * dustT),
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_CometSweepPainter old) =>
      old.progress != progress || old.ink != ink || old.spark != spark;
}
