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
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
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
  final List<TextPainter> faded;
  final List<_TypingGlyph> glyphs;
  final Size size;

  const _TypingLayout({
    required this.full,
    required this.faded,
    required this.glyphs,
    required this.size,
  });

  /// Сколько ступеней прозрачности держим готовыми на каждый глиф.
  /// Шага ~1/16 достаточно: в кадре меняется только выбор готовой
  /// растеризации, а не раскладка `TextPainter`.
  static const int _tintLevels = 16;

  factory _TypingLayout.build({
    required String text,
    required TextStyle style,
    required TextDirection direction,
    required TextScaler scaler,
  }) {
    final full = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final baseColor = style.color ?? const Color(0xFF000000);
    final faded = <TextPainter>[
      for (var level = 1; level <= _tintLevels; level++)
        TextPainter(
          text: TextSpan(
            text: text,
            style: style.copyWith(
              color: baseColor.withValues(
                alpha: baseColor.a * (level / _tintLevels),
              ),
            ),
          ),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout(),
    ];
    final glyphs = <_TypingGlyph>[];
    final chars = text.characters.toList();
    var codeUnit = 0;
    for (final ch in chars) {
      final offset = full.getOffsetForCaret(
        TextPosition(offset: codeUnit),
        Rect.zero,
      );
      final painter = TextPainter(
        text: TextSpan(text: ch, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final tinted = <TextPainter>[
        for (var level = 1; level <= _tintLevels; level++)
          TextPainter(
            text: TextSpan(
              text: ch,
              style: style.copyWith(
                color: baseColor.withValues(
                  alpha: baseColor.a * (level / _tintLevels),
                ),
              ),
            ),
            textDirection: direction,
            textScaler: scaler,
            maxLines: 1,
          )..layout(),
      ];
      glyphs.add(
        _TypingGlyph(ch: ch, painter: painter, tinted: tinted, offset: offset),
      );
      codeUnit += ch.length;
    }
    return _TypingLayout(
      full: full,
      faded: faded,
      glyphs: glyphs,
      size: Size(full.width, full.height),
    );
  }

  void dispose() {
    full.dispose();
    for (final p in faded) {
      p.dispose();
    }
    for (final glyph in glyphs) {
      glyph.dispose();
    }
  }
}

class _TypingGlyph {
  final String ch;
  final TextPainter painter;
  final List<TextPainter> tinted;
  final Offset offset;

  const _TypingGlyph({
    required this.ch,
    required this.painter,
    required this.tinted,
    required this.offset,
  });

  void dispose() {
    painter.dispose();
    for (final p in tinted) {
      p.dispose();
    }
  }
}

class _TypingTextPainter extends CustomPainter {
  final _TypingLayout layout;
  final double progress;
  final bool erase;

  static const double _stagger = 0.008;
  static const double _maxDrift = 16.0;

  const _TypingTextPainter({
    required this.layout,
    required this.progress,
    required this.erase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (layout.glyphs.isEmpty || (erase && progress >= 1.0)) return;
    final length = layout.glyphs.length;

    // Хвост набора/стирания: все буквы уже в одной и той же почти
    // нулевой прозрачности. Рисуем строку ОДНИМ слоем, а не создаём
    // TextPainter на каждую букву в каждом кадре — именно этот хвост
    // давал рывок в конце возврата из CLASSIFIED.
    final tail = math.min(0.45, math.max(0.06, length * _stagger + 0.02));
    final fade = erase ? 1.0 - progress : progress;
    if (fade <= 0.004) return;
    if ((!erase && progress < tail) || (erase && progress > 1.0 - tail)) {
      final level = (fade * _TypingLayout._tintLevels).ceil().clamp(
        1,
        _TypingLayout._tintLevels,
      );
      layout.faded[level - 1].paint(canvas, Offset.zero);
      return;
    }

    for (var i = 0; i < length; i++) {
      final glyph = layout.glyphs[i];
      final local = _localProgress(i, length);
      final alpha = erase ? 1.0 - local : local;
      if (alpha <= 0.004) continue;

      final drift = erase
          ? -math.min(_maxDrift, math.max(4.0, glyph.painter.width * 0.8)) *
                Curves.easeOutCubic.transform(local)
          : 0.0;
      canvas.save();
      canvas.translate(glyph.offset.dx + drift, glyph.offset.dy);
      if (alpha >= 0.996 || glyph.tinted.isEmpty) {
        glyph.painter.paint(canvas, Offset.zero);
      } else {
        final level = (alpha * _TypingLayout._tintLevels).ceil().clamp(
          1,
          _TypingLayout._tintLevels,
        );
        glyph.tinted[level - 1].paint(canvas, Offset.zero);
      }
      canvas.restore();
    }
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
      oldDelegate.layout != layout ||
      oldDelegate.progress != progress ||
      oldDelegate.erase != erase;
}
