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

/// Плавное зачёркивание текста: при отметке линия «рисуется» слева направо
/// по каждой строке (эффект пера), при снятии — плавно «стирается» обратно.
///
/// Обычный `TextDecoration.lineThrough` переключается мгновенно:
/// `TextStyle.lerp` меняет decoration скачком на середине анимации, поэтому
/// «плавного зачёркивания» не выходит даже через AnimatedDefaultTextStyle.
/// Здесь линия рисуется своим CustomPainter и анимируется контроллером.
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

  /// true — текст зачёркнут (линия рисуется), false — чистый текст.
  final bool struck;

  /// Цвет текста в зачёркнутом состоянии (обычно приглушённый
  /// onSurfaceVariant) — между исходным и этим цветом идёт плавный переход.
  final Color? struckColor;

  /// Цвет самой линии зачёркивания (по умолчанию — [struckColor]).
  final Color? strikeColor;

  final int? maxLines;
  final TextOverflow overflow;

  /// Выравнивание текста. `TextAlign.justify` здесь НЕ используется: он
  /// растягивает пробелы до правого края, и в узкой колонке карточки на
  /// короткой строке между словами открывались «дыры» в пол-экрана.
  final TextAlign? textAlign;
  final Duration duration;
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
    // 420→520 мс и `easeInOutCubic`: ход «пера» начинался и заканчивался
    // рывком (easeOut стартует сразу на полной скорости), и зачёркивание
    // казалось щелчком, а не проведением линии. Кривая симметрична, поэтому
    // одинаково плавна и при снятии отметки (реверс кривой в этом Flutter не
    // работает — берётся прямая).
    this.duration = const Duration(milliseconds: 520),
    this.curve = Curves.easeInOutCubic,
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
    if (old.struck != widget.struck) {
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
    //
    // Здесь долго стояло принудительное `withValues(alpha: 1.0)`: «линия
    // сплошная, иначе полупрозрачное перо над глифами плотнее, чем в
    // промежутках». Из-за этой строки НЕ РАБОТАЛА настройка прозрачности:
    // владелец просил «полупрозрачнее», `StrikeStyle.lineAlpha` менялся, а
    // на экране всё оставалось сплошным алым — отсюда «нихуя не изменилось».
    // Ровную плотность даёт не непрозрачность цвета, а `PaintingStyle.stroke`
    // с постоянной толщиной: перо одной ширины кладётся по всей строке.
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
    Widget paragraph(
      TextSpan layoutSpan,
      _StrikeLayout layout,
      double start,
      double end,
    ) => AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t =
            ((widget.curve.transform(_ctrl.value) - start) / (end - start))
                .clamp(0.0, 1.0);
        // Полупрозрачность текста едет ВМЕСТЕ с линией: при отметке текст
        // мягко уходит в приглушённый, при снятии — так же мягко
        // возвращается.
        //
        // Цвет подставляется в САМ InlineSpan: `RichText` не наследует
        // `DefaultTextStyle`, поэтому «прозрачность» через него до букв не
        // доходила вовсе, и текст оставался полностью непрозрачным.
        final color = Color.lerp(baseColor, struckColor, t);
        final textSpan = t <= .001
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
          // Линия рисуется ПОВЕРХ текста: под глифами она пряталась за
          // буквами, и зачёркивание читалось рваным — «то тонкая, то толстая».
          // С foregroundPainter линия идёт непрерывно по всей строке.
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

/// Рисует линию зачёркивания по каждой строке текста. Прогресс 0..1 —
/// ширина линии; линия растёт слева направо с мягким «пером» на конце.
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
    // МАСШТАБИРОВАННЫЙ размер: baseline от TextPainter приходит уже в
    // масштабированных координатах (textScaler применён к раскладке), а
    // span.style.fontSize — нет. Если брать немасштабированный fontSize,
    // линия при масштабе > 1.0 рисуется ниже, чем нужно, и «залезает»
    // в текст/descenders.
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

    final linePaint = Paint()
      ..color = strikeColor
      // КРИТИЧНО: `PaintingStyle.stroke`. Раньше здесь стоял голый `Paint()`,
      // а у него по умолчанию `PaintingStyle.fill`. Для заливки `strokeWidth`,
      // `strokeCap` и `strokeJoin` НЕ ДЕЙСТВУЮТ: `drawPath` закрывал волну в
      // тонкую замкнутую фигуру высотой в амплитуду, и на экране вместо
      // толстой змейки появлялась рваная нитка. Именно это и читалось как
      // «кривое зачёркивание».
      ..style = PaintingStyle.stroke
      // Толщина: теперь тонкая линия-корешок, а не перо. 0.20·fontSize
      // (≈4.5px на 22.5) владелец всё ещё видел жирным. Держим 0.11·fontSize
      // с полом 2.4px: на крупном шрифте это ≈2.5px — как аккуратная линия
      // от руки. Пол держим низко, но не ниже: 1px на экране 2× распадается
      // на рваные точки, а 2.4px читается ровно.
      ..strokeWidth = math.max(2.4, fontSize * 0.11)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Линии рисуются ПОСЛЕДОВАТЕЛЬНО (первая → вторая → третья), а не все
    // сразу: раньше «перо» телепортировалось между строками, и зачёркивание
    // выглядело щелчком, а не плавным ходом.
    final n = metrics.length;
    for (var i = 0; i < n; i++) {
      final m = metrics[i];
      final local = ((progress * n) - i).clamp(0.0, 1.0);
      final lineWidth = m.width * local;
      if (lineWidth <= 0.3) continue;
      // Позиция по реальным метрикам КАЖДОЙ строки: середина строчных букв.
      // 0.38 от ascent от верха — чуть ниже оптического центра, поэтому у
      // глифов с хвостиками (у, р, д) линия идёт по их «телу», а не по
      // выносным элементам.
      final y = m.baseline - m.ascent * 0.38;
      // ЗМЕЙКА. Раньше амплитуда была ~1.4px при периоде ~90px: на экране
      // это читалось не волной, а дрожанием — «почти прямая с заусенцами».
      // Теперь изгиб виден: амплитуда ~2.6px на 22.5px шрифта (0.115·fontSize,
      // пол 2px), период 4.2·fontSize — на строке помещается 2–3 плавных
      // изгиба, как от руки.
      //
      // Форма — сглаженный синус: шаг выбирается из периода (≈34 точки на
      // волну), а не 24 фиксированные точки. `lineTo` по мелкому шагу даёт
      // ровную полилинию без петель на стыках: при обводке круглым пером
      // каждая точка — это диск того же диаметра, поэтому толщина постоянна
      // на всём протяжении, а изгиб остаётся плавным.
      // Плавнее и спокойнее: волна стала ниже (0.085·fontSize ≈ 1.9px на
      // 22.5 против прежних 2.6) и длиннее (5.4·fontSize ≈ 121px), поэтому
      // изгиб читается как лёгкая живая линия от руки, а не как пила.
      final amp = math.max(1.6, fontSize * 0.085);
      final period = math.max(72.0, fontSize * 5.4);
      final phase = 2 * math.pi / period;
      double waveAt(double x) => math.sin(x * phase) * amp;

      final step = math.max(1.0, period / 34);
      final path = Path()..moveTo(m.left, y + waveAt(0));
      for (var x = step; x < lineWidth; x += step) {
        path.lineTo(m.left + x, y + waveAt(x));
      }
      path.lineTo(m.left + lineWidth, y + waveAt(lineWidth));
      canvas.drawPath(path, linePaint);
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
