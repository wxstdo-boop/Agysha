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
  double? _pixelRatio;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    if (direction != _direction ||
        scaler != _scaler ||
        pixelRatio != _pixelRatio) {
      _direction = direction;
      _scaler = scaler;
      _pixelRatio = pixelRatio;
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
      pixelRatio: _pixelRatio ?? 1.0,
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
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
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

/// Разложенная строка: полный [TextPainter] для геометрии и атлас готовых
/// глифов. Атлас растрируется один раз на текст/стиль/масштаб, а в кадре
/// анимации остаётся ОДИН `drawAtlas`: прозрачность и сдвиг задаются
/// трансформами, без `TextPainter` на каждую букву.
class _TypingLayout {
  final TextPainter full;
  final ui.Image atlas;
  final List<Rect> rects;
  final List<Offset> offsets;
  final double pixelRatio;
  final int levels;
  final Size size;

  const _TypingLayout({
    required this.full,
    required this.atlas,
    required this.rects,
    required this.offsets,
    required this.pixelRatio,
    required this.levels,
    required this.size,
  });

  static const int _levels = 16;
  static const double _pad = 1.0;

  factory _TypingLayout.build({
    required String text,
    required TextStyle style,
    required TextDirection direction,
    required TextScaler scaler,
    required double pixelRatio,
  }) {
    final full = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final base = style.color ?? const Color(0xFF000000);
    final chars = text.characters.toList();
    final offsets = <Offset>[];
    final widths = <double>[];
    final heights = <double>[];
    var codeUnit = 0;
    for (final ch in chars) {
      offsets.add(
        full.getOffsetForCaret(TextPosition(offset: codeUnit), Rect.zero),
      );
      final measure = TextPainter(
        text: TextSpan(text: ch, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widths.add(measure.width);
      heights.add(measure.height);
      measure.dispose();
      codeUnit += ch.length;
    }

    var logicalWidth = _pad;
    var cellHeight = 0.0;
    for (var i = 0; i < widths.length; i++) {
      logicalWidth += widths[i] + _pad * 2;
      cellHeight = math.max(cellHeight, heights[i]);
    }
    cellHeight += _pad * 2;
    final logicalHeight = math.max(1.0, cellHeight * _levels);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixelRatio);
    final rects = List<Rect>.filled(widths.length * _levels, Rect.zero);
    var x = _pad;
    for (var i = 0; i < widths.length; i++) {
      for (var level = 0; level < _levels; level++) {
        final alpha = (level + 1) / _levels;
        final painter = TextPainter(
          text: TextSpan(
            text: chars[i],
            style: style.copyWith(
              color: base.withValues(alpha: base.a * alpha),
            ),
          ),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final y = level * cellHeight + _pad;
        painter.paint(canvas, Offset(x, y));
        rects[i * _levels + level] = Rect.fromLTWH(
          x * pixelRatio,
          y * pixelRatio,
          widths[i] * pixelRatio,
          heights[i] * pixelRatio,
        );
        painter.dispose();
      }
      x += widths[i] + _pad * 2;
    }
    final picture = recorder.endRecording();
    final atlas = picture.toImageSync(
      (logicalWidth * pixelRatio).ceil(),
      (logicalHeight * pixelRatio).ceil(),
    );
    picture.dispose();
    return _TypingLayout(
      full: full,
      atlas: atlas,
      rects: rects,
      offsets: offsets,
      pixelRatio: pixelRatio,
      levels: _levels,
      size: Size(full.width, full.height),
    );
  }

  void dispose() {
    full.dispose();
    atlas.dispose();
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
    if (layout.offsets.isEmpty || (erase && progress >= 1.0)) return;
    final length = layout.offsets.length;
    final fade = erase ? 1.0 - progress : progress;
    if (fade <= 0.004) return;

    final transforms = <RSTransform>[];
    final rects = <Rect>[];
    // Хвост, как в старом по-буквенном варианте: при самом начале набора и
    // самом конце стирания все буквы уже почти прозрачны. Рисуем их одним
    // уровнем без сдвига, чтобы не плодить разные альфы на пустом месте.
    final tail = math.min(0.45, math.max(0.06, length * _stagger + 0.02));
    if ((!erase && progress < tail) || (erase && progress > 1.0 - tail)) {
      final level = (fade * layout.levels).ceil().clamp(1, layout.levels);
      for (var i = 0; i < length; i++) {
        transforms.add(
          RSTransform.fromComponents(
            rotation: 0,
            scale: 1 / layout.pixelRatio,
            anchorX: 0,
            anchorY: 0,
            translateX: layout.offsets[i].dx,
            translateY: layout.offsets[i].dy,
          ),
        );
        rects.add(layout.rects[i * layout.levels + level - 1]);
      }
      canvas.drawAtlas(
        layout.atlas,
        transforms,
        rects,
        null,
        null,
        null,
        Paint()..filterQuality = FilterQuality.medium,
      );
      return;
    }
    for (var i = 0; i < length; i++) {
      final local = _localProgress(i, length);
      final alpha = erase ? 1.0 - local : local;
      if (alpha <= 0.004) continue;
      final level = ((alpha * layout.levels).ceil()).clamp(1, layout.levels);
      final drift = erase
          ? -math.min(
                  _maxDrift,
                  math.max(
                    4.0,
                    layout.rects[i * layout.levels].width /
                        layout.pixelRatio *
                        0.8,
                  ),
                ) *
                Curves.easeOutCubic.transform(local)
          : 0.0;
      transforms.add(
        RSTransform.fromComponents(
          rotation: 0,
          scale: 1 / layout.pixelRatio,
          anchorX: 0,
          anchorY: 0,
          translateX: layout.offsets[i].dx + drift,
          translateY: layout.offsets[i].dy,
        ),
      );
      rects.add(layout.rects[i * layout.levels + level - 1]);
    }
    if (transforms.isEmpty) return;
    canvas.drawAtlas(
      layout.atlas,
      transforms,
      rects,
      null,
      null,
      null,
      Paint()..filterQuality = FilterQuality.medium,
    );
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
