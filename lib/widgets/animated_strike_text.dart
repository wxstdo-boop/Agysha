import 'dart:math' as math;

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';

import '../utils/markdown_text.dart';

class StrikeTitleSpace extends InheritedWidget {
  const StrikeTitleSpace({
    super.key,
    required this.width,
    required this.actionHeight,
    required this.leading,
    required super.child,
  });
  final double width;
  final double actionHeight;
  final bool leading;

  @override
  bool updateShouldNotify(StrikeTitleSpace old) =>
      width != old.width ||
      actionHeight != old.actionHeight ||
      leading != old.leading;
}

// Split the already styled paragraph on a real line boundary. Never count
// characters to estimate width or parse a cut Markdown token a second time.
TextSpan _slice(TextSpan source, int start, int end) {
  final spans = <TextSpan>[];
  var offset = 0;
  for (final span in source.children!.cast<TextSpan>()) {
    final text = span.text!;
    final from = math.max(0, start - offset);
    final to = math.min(text.length, end - offset);
    if (from < to) {
      spans.add(TextSpan(text: text.substring(from, to), style: span.style));
    }
    offset += text.length;
    if (offset >= end) break;
  }
  return TextSpan(style: source.style, children: spans);
}

/// Completion fades the text and reveals little cross marks in reading
/// order. The text itself stays in the same position throughout the animation.
class AnimatedStrikeText extends StatefulWidget {
  final String text;
  final TextStyle style;

  /// Масштаб шрифта из MediaQuery: без него линии зачёркивания
  /// рисовались по метрикам масштаба 1.0 и при системном масштабе
  /// ≠ 1.0 (крупный шрифт на MIUI/Redmi) не совпадали со строками
  /// текста — зачёркнутое слово «разъезжалось» по строкам.
  ///
  /// null — взять `MediaQuery.textScalerOf(context)` (тот же масштаб,
  /// что рендерит сам RichText) — рекомендуется; явный масштаб можно
  /// передать только если нужно рассогласование.
  final TextScaler? textScaler;

  /// Whether the item is complete and should draw marks.
  final bool struck;

  /// Цвет текста в зачёркнутом состоянии (обычно приглушённый
  /// onSurfaceVariant) — между исходным и этим цветом идёт плавный переход.
  final Color? struckColor;

  /// Color of the completion marks (defaults to [struckColor]).
  final Color? strikeColor;

  final int? maxLines;
  final TextOverflow overflow;

  /// Выравнивание текста. `TextAlign.justify` здесь НЕ используется: он
  /// растягивает пробелы до правого края, и в узкой колонке карточки на
  /// короткой строке между словами открывались «дыры» в пол-экрана.
  final TextAlign? textAlign;
  static const completionDuration = Duration(milliseconds: 760);
  final Duration duration;

  /// Optional progress surviving a row's move between independent lists.
  final Animation<double>? completionProgress;
  final Curve curve;

  const AnimatedStrikeText({
    super.key,
    required this.text,
    required this.style,
    required this.struck,
    this.textScaler,
    this.struckColor,
    this.strikeColor,
    this.maxLines,
    this.textAlign,
    this.overflow = TextOverflow.clip,
    this.duration = completionDuration,
    this.completionProgress,
    this.curve = Curves.easeInOutSine,
  });

  @override
  State<AnimatedStrikeText> createState() => _AnimatedStrikeTextState();
}

class _AnimatedStrikeTextState extends State<AnimatedStrikeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  /// Раскладка строк пересчитывается только при смене текста/стиля/ширины,
  /// но не на каждый кадр анимации: см. [_StrikeLayout].
  final _StrikeLayout _layout = _StrikeLayout();
  final _StrikeLayout _tail = _StrikeLayout();

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.struck ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedStrikeText old) {
    super.didUpdateWidget(old);
    _ctrl.duration = widget.duration;
    if (old.struck != widget.struck) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _ctrl.value = widget.struck ? 1 : 0;
        return;
      }
      if (widget.struck) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = widget.style.color ?? const Color(0xFF000000);
    final struckColor = widget.struckColor ?? baseColor.withValues(alpha: 0.44);
    // Цвет линии берём КАК ЕСТЬ, вместе с его прозрачностью.
    final strikeColor = widget.strikeColor ?? struckColor;
    // Масштаб, которым рендерится видимый RichText: если явно не передан,
    // берём из MediaQuery, чтобы линии зачёркивания всегда совпадали
    // со строками текста (при системном масштабе шрифта ≠ 1.0).
    final textScaler = widget.textScaler ?? MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    // Спан для РАСКЛАДКИ один и тот же на все кадры: цвет в нём не участвует
    // (линии рисуются отдельным _StrikePainter, текст рисует RichText-ребёнок),
    // а сам объект стабильный — по `identical` кэш раскладки понимает, что
    // пересчитывать строки не надо.
    final layoutSpan = parseMarkdownSpans(
      widget.text,
      widget.style.copyWith(decoration: TextDecoration.none),
    );
    final progress = widget.completionProgress ?? _ctrl;
    Widget paragraph(
      TextSpan layoutSpan,
      _StrikeLayout layout,
      double start,
      double end,
    ) => AnimatedBuilder(
      animation: progress,
      builder: (context, _) {
        final t =
            ((widget.curve.transform(progress.value) - start) / (end - start))
                .clamp(0.0, 1.0);
        // Полупрозрачность текста меняется вместе с крестиками: при отметке текст
        // мягко уходит в приглушённый, при снятии — так же мягко
        // возвращается.
        //
        // Цвет подставляется в САМ InlineSpan: `RichText` не наследует
        // `DefaultTextStyle`, поэтому «прозрачность» через него до букв не
        // доходила вовсе, и текст оставался полностью непрозрачным.
        // The layout can split the title around card actions, but all glyphs
        // fade together; timing offsets only stagger the decorative marks.
        final fade = widget.curve.transform(progress.value);
        final color = Color.lerp(baseColor, struckColor, fade);
        final textSpan = fade <= .001
            ? layoutSpan
            : TextSpan(
                style: layoutSpan.style?.copyWith(color: color),
                children: [
                  for (final part in layoutSpan.children!.cast<TextSpan>())
                    TextSpan(
                      text: part.text,
                      style: part.style?.copyWith(
                        color: color,
                        backgroundColor: part.style?.backgroundColor == null
                            ? null
                            : color?.withValues(alpha: .1),
                      ),
                    ),
                ],
              );
        return CustomPaint(
          foregroundPainter: _StrikePainter(
            span: layoutSpan,
            direction: direction,
            layout: layout,
            maxLines: widget.maxLines,
            overflow: widget.overflow,
            textAlign: widget.textAlign,
            progress: t,
            strikeColor: strikeColor,
            textScaler: textScaler,
          ),
          child: RichText(
            text: textSpan,
            textScaler: textScaler,
            maxLines: widget.maxLines,
            overflow: widget.overflow,
            textAlign: widget.textAlign ?? TextAlign.start,
            softWrap: true,
          ),
        );
      },
    );
    final space = context
        .dependOnInheritedWidgetOfExactType<StrikeTitleSpace>();
    if (space == null || widget.maxLines != null || !space.width.isFinite) {
      return paragraph(layoutSpan, _layout, 0, 1);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final painter = TextPainter(
          text: layoutSpan,
          textScaler: textScaler,
          textDirection: Directionality.of(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout(maxWidth: width);
        try {
          if (painter.height <= space.actionHeight || width <= 0) {
            return paragraph(layoutSpan, _layout, 0, 1);
          }
          final lines = painter.computeLineMetrics();
          var count = 0;
          var height = 0.0;
          while (count < lines.length && height < space.actionHeight) {
            height += lines[count++].height;
          }
          if (count == lines.length) {
            return paragraph(layoutSpan, _layout, 0, 1);
          }
          final line = lines[count - 1];
          final pos = painter.getPositionForOffset(
            Offset(line.left + line.width / 2, line.baseline),
          );
          final split = painter.getLineBoundary(pos).end;
          final plain = layoutSpan.toPlainText();
          if (split <= 0 || split >= plain.length) {
            return paragraph(layoutSpan, _layout, 0, 1);
          }
          final next = split + (plain[split] == '\n' ? 1 : 0);
          final fraction = count / lines.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              paragraph(_slice(layoutSpan, 0, split), _layout, 0, fraction),
              OverflowBox(
                alignment: space.leading
                    ? AlignmentDirectional.topEnd
                    : AlignmentDirectional.topStart,
                fit: OverflowBoxFit.deferToChild,
                minWidth: space.width,
                maxWidth: space.width,
                child: paragraph(
                  _slice(layoutSpan, next, plain.length),
                  _tail,
                  fraction,
                  1,
                ),
              ),
            ],
          );
        } finally {
          painter.dispose();
        }
      },
    );
  }
}

/// Кэш раскладки абзаца для линий зачёркивания. Живёт в стейте виджета и
/// переиспользуется между кадрами одной анимации.
///
/// Почему это важно именно на слабом железе: `TextPainter.layout()` +
/// `computeLineMetrics()` на 1080×2400 при 60 fps пересобирали shaping всего
/// заголовка ~25 раз за один тап по галке, а в прокручиваемом списке таких
/// карточек десятки — это прямо заметные микрофризы на Adreno 610. При этом
/// за кадр меняется только `progress` и цвет, то есть геометрия строк ровно та
/// же. Пересчёт происходит при смене текста, стиля, ширины, maxLines,
/// выравнивания или системного масштаба шрифта.
class _StrikeLayout {
  TextSpan? _span;
  double? _width;
  int? _maxLines;
  TextOverflow? _overflow;
  TextAlign? _textAlign;
  TextDirection? _direction;
  TextScaler? _textScaler;
  List<LineMetrics> _metrics = const [];

  List<LineMetrics> metricsFor({
    required TextSpan span,
    required TextDirection direction,
    required double width,
    required int? maxLines,
    required TextOverflow overflow,
    required TextAlign? textAlign,
    required TextScaler textScaler,
  }) {
    if (identical(span, _span) &&
        width == _width &&
        maxLines == _maxLines &&
        overflow == _overflow &&
        direction == _direction &&
        textAlign == _textAlign &&
        identical(textScaler, _textScaler)) {
      return _metrics;
    }
    final tp = TextPainter(
      text: span,
      textAlign: textAlign ?? TextAlign.start,
      textDirection: direction,
      maxLines: maxLines,
      ellipsis: overflow == TextOverflow.ellipsis ? '…' : null,
      // КРИТИЧНО: тот же масштаб, что у видимого RichText. Без него
      // линии рисуются по раскладке масштаба 1.0 и при системном
      // масштабе шрифта ≠ 1.0 «сползают» с текста.
      textScaler: textScaler,
    )..layout(maxWidth: width);
    _direction = direction;
    _span = span;
    _width = width;
    _maxLines = maxLines;
    _overflow = overflow;
    _textAlign = textAlign;
    _textScaler = textScaler;
    _metrics = tp.computeLineMetrics();
    tp.dispose();
    return _metrics;
  }
}

/// Draws discrete completion marks in reading order without hiding the text.
class _StrikePainter extends CustomPainter {
  final TextSpan span;
  final TextDirection direction;
  final _StrikeLayout layout;
  final int? maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;
  final double progress;
  final Color strikeColor;
  final TextScaler textScaler;

  _StrikePainter({
    required this.span,
    required this.direction,
    required this.layout,
    required this.maxLines,
    required this.overflow,
    this.textAlign,
    required this.progress,
    required this.strikeColor,
    required this.textScaler,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.001) return;
    final metrics = layout.metricsFor(
      span: span,
      direction: direction,
      width: size.width,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
      textScaler: textScaler,
    );
    final fontSize = textScaler.scale(span.style?.fontSize ?? 16.0);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (fontSize * .076).clamp(1.0, 2.4)
      ..strokeCap = StrokeCap.round;
    final marksPerLine = [
      for (final m in metrics)
        m.width < 5
            ? 0
            : math.max(1, (m.width / math.max(14.0, fontSize * 1.45)).round()),
    ];
    final total = marksPerLine.fold<int>(0, (a, b) => a + b);
    var markIndex = 0;
    for (var i = 0; i < metrics.length; i++) {
      final line = metrics[i];
      final count = marksPerLine[i];
      for (var j = 0; j < count; j++, markIndex++) {
        final phase = (progress * (total + 1) - markIndex).clamp(0.0, 1.0);
        if (phase <= 0) return;
        final position = (j + .5) / count;
        final x =
            line.left +
            line.width *
                (direction == TextDirection.rtl ? 1 - position : position);
        final variation = const [-.075, .065, -.025, .04][markIndex % 4];
        final y = line.baseline - line.ascent * (.38 + variation);
        final radius =
            math.min((fontSize * .105).clamp(1.6, 3.8), line.width * .26) *
            (.75 + .25 * phase);
        paint.color = strikeColor.withValues(alpha: strikeColor.a * phase);
        // Draw both strokes as one path so the crossing has uniform alpha.
        canvas.drawPath(
          Path()
            ..moveTo(x - radius, y - radius)
            ..lineTo(x + radius, y + radius)
            ..moveTo(x - radius, y + radius)
            ..lineTo(x + radius, y - radius),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StrikePainter old) =>
      old.direction != direction ||
      old.progress != progress ||
      !identical(old.span, span) ||
      old.maxLines != maxLines ||
      old.overflow != overflow ||
      old.textAlign != textAlign ||
      old.strikeColor != strikeColor ||
      !identical(old.textScaler, textScaler);
}
