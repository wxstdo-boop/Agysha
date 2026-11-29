import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Текст, который появляется и стирается ПО БУКВАМ, как в полях ввода.
///
/// [progress] = 0 — все буквы на месте, 1 — все стёрты (для [erase]) или
/// все набраны (для набора). При стирании буквы гаснут справа налево и
/// мягко уезжают влево; при наборе проявляются слева направо с короткой
/// задержкой между соседними. Темп и характер движения повторяют
/// `SmoothTyping`, но без настоящего `TextField`: заголовку не нужны
/// курсор, IME и выделение.
class TypingText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final double progress;

  /// `true` — стирание (0 → 1), `false` — набор (0 → 1).
  final bool erase;

  const TypingText({
    super.key,
    required this.text,
    required this.style,
    required this.progress,
    required this.erase,
  });

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final size = Size(painter.width, painter.height);
    painter.dispose();
    return Semantics(
      label: text,
      child: CustomPaint(
        size: size,
        painter: _TypingTextPainter(
          text: text,
          style: style,
          progress: progress.clamp(0.0, 1.0),
          erase: erase,
          direction: direction,
          scaler: scaler,
        ),
      ),
    );
  }
}

class _TypingTextPainter extends CustomPainter {
  final String text;
  final TextStyle style;
  final double progress;
  final bool erase;
  final TextDirection direction;
  final TextScaler scaler;

  static const double _stagger = 0.008;
  static const double _maxDrift = 16.0;

  const _TypingTextPainter({
    required this.text,
    required this.style,
    required this.progress,
    required this.erase,
    required this.direction,
    required this.scaler,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (text.isEmpty || (erase && progress >= 1.0)) return;
    final chars = text.characters.toList();
    if (chars.isEmpty) return;

    final full = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();

    var codeUnit = 0;
    for (var i = 0; i < chars.length; i++) {
      final ch = chars[i];
      final local = _localProgress(i, chars.length);
      final alpha = erase ? 1.0 - local : local;
      if (alpha > 0.004) {
        final offset = full.getOffsetForCaret(
          TextPosition(offset: codeUnit),
          Rect.zero,
        );
        final baseColor = style.color ?? const Color(0xFF000000);
        final charPainter = TextPainter(
          text: TextSpan(
            text: ch,
            style: style.copyWith(
              color: baseColor.withValues(alpha: baseColor.a * alpha),
            ),
          ),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final drift = erase
            ? -math.min(_maxDrift, math.max(4.0, charPainter.width * 0.8)) *
                  Curves.easeOutCubic.transform(local)
            : 0.0;
        canvas.save();
        canvas.translate(offset.dx + drift, offset.dy);
        charPainter.paint(canvas, Offset.zero);
        canvas.restore();
        charPainter.dispose();
      }
      codeUnit += ch.length;
    }
    full.dispose();
  }

  /// Задержка волны: при стирании первой гаснет правая буква, при наборе
  /// первой появляется левая. Полное прохождение укладывается в progress=1.
  double _localProgress(int index, int length) {
    final span = 1.0 + math.max(0, length - 1) * _stagger;
    final delay = erase ? (length - 1 - index) * _stagger : index * _stagger;
    return (progress * span - delay).clamp(0.0, 1.0);
  }

  @override
  bool shouldRepaint(covariant _TypingTextPainter oldDelegate) =>
      oldDelegate.text != text ||
      oldDelegate.style != style ||
      oldDelegate.progress != progress ||
      oldDelegate.erase != erase ||
      oldDelegate.direction != direction ||
      oldDelegate.scaler != scaler;
}
