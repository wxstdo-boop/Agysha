import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Текст, который появляется и стирается ПО БУКВАМ, как в полях ввода.
///
/// [progress] = 0 — все буквы на месте, 1 — все стёрты (для [erase]) или
/// все набраны (для набора). При стирании буквы гаснут справа налево и
/// мягко уезжают влево; при наборе проявляются слева направо с короткой
/// задержкой между соседними. Темп и характер движения повторяют
/// `SmoothTyping`, но без настоящего `TextField`: заголовку не нужны
/// курсор, IME и выделение.
///
/// Геометрия строки и все глифы раскладываются ОДИН раз на текст/стиль:
/// в кадре анимации меняется только прозрачность и сдвиг уже готовых
/// растеризаций. Раньше `TextPainter` пересобирался на каждую букву в каждом
/// кадре, и переход имени в CLASSIFIED заметно лагал.
class TypingText extends StatefulWidget {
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
  State<TypingText> createState() => _TypingTextState();
}

class _TypingTextState extends State<TypingText> {
  _TypingLayout? _layout;
  TextDirection? _direction;
  TextScaler? _scaler;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    if (direction != _direction || scaler != _scaler) {
      _direction = direction;
      _scaler = scaler;
      _rebuildLayout();
    }
  }

  @override
  void didUpdateWidget(covariant TypingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.erase != widget.erase) {
      _rebuildLayout();
    }
  }

  void _rebuildLayout() {
    _layout?.dispose();
    _layout = _TypingLayout.build(
      text: widget.text,
      style: widget.style,
      direction: _direction ?? TextDirection.ltr,
      scaler: _scaler ?? TextScaler.noScaling,
      erase: widget.erase,
    );
  }

  @override
  void dispose() {
    _layout?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layout = _layout ??= _TypingLayout.build(
      text: widget.text,
      style: widget.style,
      direction: Directionality.of(context),
      scaler: MediaQuery.textScalerOf(context),
      erase: widget.erase,
    );
    return Semantics(
      label: widget.text,
      child: RepaintBoundary(
        child: CustomPaint(
          size: layout.size,
          painter: _TypingTextPainter(
            layout: layout,
            progress: widget.progress.clamp(0.0, 1.0),
            erase: widget.erase,
          ),
        ),
      ),
    );
  }
}

/// Разложенная строка: полный [TextPainter] для геометрии и по глифу на
/// каждую букву. Живёт столько же, сколько [TypingText], и пересобирается
/// только при смене текста/стиля/масштаба — не в кадре анимации.
class _TypingLayout {
  final TextPainter full;
  final List<TextPainter> masked;
  final Size size;

  const _TypingLayout({
    required this.full,
    required this.masked,
    required this.size,
  });

  /// Сколько ступеней сдвига мягкой кромки держим готовыми. В кадре
  /// меняется только выбор готовой растеризации: ни `TextPainter`, ни
  /// `ParagraphBuilder` заново не собираются.
  static const int _maskLevels = 32;

  factory _TypingLayout.build({
    required String text,
    required TextStyle style,
    required TextDirection direction,
    required TextScaler scaler,
    required bool erase,
  }) {
    final full = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = full.width;
    final feather = math.max(6.0, width * 0.16);
    final base = style.color ?? const Color(0xFF000000);
    final masked = <TextPainter>[];
    for (var level = 0; level <= _maskLevels; level++) {
      final p = level / _maskLevels;
      final boundary = (erase ? 1.0 - p : p) * width;
      final shader = ui.Gradient.linear(
        Offset(boundary - feather, 0),
        Offset(boundary + feather, 0),
        [base, base.withValues(alpha: 0)],
      );
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(foreground: Paint()..shader = shader),
        ),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      masked.add(painter);
    }
    return _TypingLayout(
      full: full,
      masked: masked,
      size: Size(full.width, full.height),
    );
  }

  void dispose() {
    full.dispose();
    for (final p in masked) {
      p.dispose();
    }
  }
}

class _TypingTextPainter extends CustomPainter {
  final _TypingLayout layout;
  final double progress;
  final bool erase;

  const _TypingTextPainter({
    required this.layout,
    required this.progress,
    required this.erase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    // На концах текст либо целиком виден, либо целиком погашен. Держим это
    // отдельными ветками, чтобы не рисовать полностью прозрачный слой.
    if (p <= 0.001) {
      if (!erase) return;
      layout.full.paint(canvas, Offset.zero);
      return;
    }
    if (p >= 0.999) {
      if (erase) return;
      layout.full.paint(canvas, Offset.zero);
      return;
    }
    final level = (p * _TypingLayout._maskLevels).round().clamp(
      1,
      _TypingLayout._maskLevels - 1,
    );
    layout.masked[level].paint(canvas, Offset.zero);
  }

  @override
  bool shouldRepaint(covariant _TypingTextPainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.progress != progress ||
      oldDelegate.erase != erase;
}
