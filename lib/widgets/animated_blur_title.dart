import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/locale_provider.dart';
import '../services/haptics.dart';
import '../utils/motion_prefs.dart';
import '../services/prefs.dart';
import '../services/profile_service.dart';
import '../utils/design_tokens.dart';
import 'online_dot.dart';
import 'press_scale.dart';
import 'typing_text.dart';

/// Заголовок шапки главного экрана: «Agysha» или короткое имя юзера.
///
/// Кружок онлайна «растёт» из нижнего правого угла последней буквы заголовка,
/// от буквы к нему идёт тонкий хвостик (см. [_TitleWithDot]) — по кружку
/// открывается профиль ([OnlineDot]). Новогодняя шапка Деда Мороза отсюда
/// убрана.
///
/// Имя в профиле можно сменить на лету: заголовок меняется плавным
/// кросс-фейдом со сдвигом, без масштаба — глифы не расплываются.
///
/// Тап по заголовку прячет имя ПО БУКВАМ: буквы гаснут справа налево и
/// мягко уезжают влево, затем так же набирается `CLASSIFIED`. Повторный тап
/// стирает бейдж и набирает имя обратно — тем же темпом, что и в полях
/// ввода. Состояние живёт в prefs (`title_blurred`), поэтому переживает
/// перезапуск. Частые тапы не смешивают надписи: пока имя не стёрто, бейдж
/// ещё не начинает появляться.
class AnimatedBlurTitle extends StatefulWidget {
  /// Тап по кружку онлайна — открыть профиль.
  final VoidCallback? onOnlineTap;

  const AnimatedBlurTitle({super.key, this.onOnlineTap});

  @override
  State<AnimatedBlurTitle> createState() => _AnimatedBlurTitleState();
}

class _AnimatedBlurTitleState extends State<AnimatedBlurTitle>
    with SingleTickerProviderStateMixin {
  /// Стирание 420 мс + набор 220 мс — те же длительности, что у
  /// `SmoothTyping` в полях ввода.
  static const Duration _letterMotion = Duration(milliseconds: 640);

  /// 0 — видно имя, 1 — виден бейдж `CLASSIFIED`. Одно числовое состояние:
  /// при частых тапах буквы просто идут обратно, и два слоя никогда не
  /// оказываются видимыми одновременно.
  late AnimationController _controller;
  late final Animation<double> _eraseAnimation;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    _hidden = globalPrefs.getBool('title_blurred') ?? false;
    _controller = AnimationController(
      duration: _letterMotion,
      vsync: this,
      value: _hidden ? 1.0 : 0.0,
    );
    _eraseAnimation = _controller.drive(
      CurveTween(curve: const _EraseFractionCurve()),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    Haptics.heavy();
    setState(() => _hidden = !_hidden);
    globalPrefs.setBool('title_blurred', _hidden);
    if (MotionPrefs.shouldReduceMotion) {
      _controller.value = _hidden ? 1.0 : 0.0;
    } else {
      // `animateTo`, а не `forward/reverse`: повторный тап меняет только
      // цель, поэтому буквы идут обратно с текущего места. Темп задаёт
      // `TypingText`: стирание 420 мс, набор 220 мс.
      _controller.animateTo(
        _hidden ? 1.0 : 0.0,
        duration: _letterMotion,
        // На скрытие имя стирается 420 мс, бейдж набирается 220 мс. На
        // возврате наоборот: бейдж стирается 420 мс, имя набирается 220 мс.
        curve: _hidden ? Curves.linear : const _ReverseLetterCurve(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 27,
      fontWeight: FontWeight.w700,
      fontStyle: FontStyle.italic,
      letterSpacing: -0.8,
    );
    return PressScale(
      pressedScale: 0.95,
      duration: const Duration(milliseconds: 320),
      releaseDuration: const Duration(milliseconds: 440),
      child: GestureDetector(
        onTap: _toggle,
        behavior: HitTestBehavior.opaque,
        child: _ClassifiedReveal(
          reveal: _controller,
          // Имя строится ОДИН раз на смену текста, а не в каждом кадре
          // стирания/набора. `TypingText` и кружок сами слушают `_controller`
          // внутри, поэтому тяжёлое дерево заголовка не пересобирается 60 раз
          // в секунду.
          name: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedBuilder(
              // Имя юзера в шапке: как только профиль сохраняет короткое имя,
              // заголовок сам меняется на него — без пересборки всего Home.
              animation: ProfileService(),
              builder: (context, _) {
                // Своё имя вместо «Agysha»: пустое поле оставляем брендом,
                // чтобы шапка не оставалась пустой у нового пользователя.
                final name = ProfileService().displayName;
                final brand = LocaleProvider.of(context).languageCode == 'ru'
                    ? 'Агуша'
                    : 'Agysha';
                final title = name.isNotEmpty ? name : brand;
                // Смену имени ведёт сам заголовок: кросс-фейд только
                // текста, а кружок и хвостик остаются ОДНИМ слоем. Внешний
                // `AnimatedSwitcher` держал два `_TitleWithDot` сразу, и в
                // переходе «Classified»/обратно на миг появлялись два кружка
                // и две дорожки — это и читалось мусором.
                return _TitleWithDot(
                  text: title,
                  style: style,
                  erase: _eraseAnimation,
                  onDotTap: widget.onOnlineTap ?? () {},
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Доля стёртого имени: 0 — имя целое, 1 — стёрто. До 420/640 контроллер
/// ещё не трогает имя — сначала уходит бейдж, поэтому при обратном движении
/// имя не начинает набираться раньше времени.
class _EraseFractionCurve extends Curve {
  const _EraseFractionCurve();

  static const double _eraseEnd = 420 / 640;

  @override
  double transformInternal(double t) => (t / _eraseEnd).clamp(0.0, 1.0);
}

/// Кривая возврата из CLASSIFIED: первые 420 мс уходят на стирание бейджа,
/// последние 220 мс — на набор имени. Без неё при обратном движении
/// длительности менялись местами (набор шёл медленнее стирания).
class _ReverseLetterCurve extends Curve {
  const _ReverseLetterCurve();

  static const double _eraseEnd = 420 / 640;

  @override
  double transformInternal(double t) {
    if (t <= _eraseEnd) return (1 - _eraseEnd) * (t / _eraseEnd);
    return (1 - _eraseEnd) + _eraseEnd * ((t - _eraseEnd) / (1 - _eraseEnd));
  }
}

/// «Засекретка» по буквам: имя стирается справа налево, затем набирается
/// `CLASSIFIED`; при повторном тапе — наоборот. В любой момент виден ровно
/// один слой: пока имя не стёрто до конца, бейдж ещё не начинает появляться.
///
/// Оба слоя остаются в дереве: они держат ширину шапки, иначе при уходе в
/// CLASSIFIED заголовок схлопывался бы и кружок онлайна прыгал.
class _ClassifiedReveal extends StatelessWidget {
  final Animation<double> reveal;
  final Widget name;

  const _ClassifiedReveal({required this.reveal, required this.name});

  /// Стирание 420 мс и набор 220 мс от общих 640 мс.
  static const double _eraseEnd = 420 / 640;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: reveal,
      builder: (context, _) {
        final value = reveal.value.clamp(0.0, 1.0);
        final erase = (value / _eraseEnd).clamp(0.0, 1.0);
        final type = ((value - _eraseEnd) / (1 - _eraseEnd)).clamp(0.0, 1.0);
        return Stack(
          alignment: Alignment.centerLeft,
          children: [
            ExcludeSemantics(excluding: erase > 0.5, child: name),
            ExcludeSemantics(
              excluding: type < 0.5,
              child: IgnorePointer(child: _ClassifiedBadge(typeProgress: type)),
            ),
          ],
        );
      },
    );
  }
}

/// Полупрозрачный бейдж «CLASSIFIED»: без свечения, сканлайнов и цветных
/// двойников. Один тон темы, тонкая кромка и тихая алая точка.
class _ClassifiedBadge extends StatelessWidget {
  /// 0 — бейдж ещё не появился, 1 — набран полностью.
  final double typeProgress;

  const _ClassifiedBadge({required this.typeProgress});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final visible = typeProgress.clamp(0.0, 1.0);
    final textStyle = TextStyle(
      fontSize: 9.5,
      height: 1.0,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.35,
      fontFamily: 'monospace',
      color: cs.onSurfaceVariant.withValues(alpha: 0.78),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(
          alpha: (dark ? 0.30 : 0.44) * visible,
        ),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: cs.outlineVariant.withValues(
            alpha: (dark ? 0.32 : 0.46) * visible,
          ),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Opacity(
            opacity: visible,
            child: Container(
              width: 3.5,
              height: 3.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: BrandColors.red.withValues(alpha: 0.45),
              ),
            ),
          ),
          const SizedBox(width: 5),
          // Ширина текста постоянна (TypingText меряет полную строку),
          // поэтому бейдж не дёргается, пока буквы набираются. На узкой
          // шапке (320 px) `FittedBox` мягко ужимает надпись, иначе
          // `CustomPaint` выходил за `Row` и давал overflow.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: TypingText(
                key: const ValueKey('classified_badge_typing'),
                text: 'CLASSIFIED',
                style: textStyle,
                progress: typeProgress,
                erase: false,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Заголовок с кружком онлайна ВНИЗУ, справа от последней буквы.
///
/// Позиция кружка считается по реальной геометрии текста ([TextPainter]):
/// берём рамку последнего глифа и вешаем кружок к её нижнему правому углу —
/// он «растёт» из хвостика буквы, как ягодка на черешке, и не «плавает» при
/// смене имени или масштаба шрифта. От буквы к кружку идёт тонкий хвостик
/// ([_DotTailPainter]) — кружок читается продолжением росчерка, а не
/// отдельной точкой рядом.
class _TitleWithDot extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Animation<double> erase;
  final VoidCallback onDotTap;

  const _TitleWithDot({
    required this.text,
    required this.style,
    required this.erase,
    required this.onDotTap,
  });

  @override
  State<_TitleWithDot> createState() => _TitleWithDotState();
}

class _TitleWithDotState extends State<_TitleWithDot> {
  /// Зазор между правым краем последней буквы и ЛЕВЫМ краем кружка, px.
  /// Кружок стоит справа с воздухом — на букву не налезает. Считается от
  /// диаметра кружка: он растёт, а зазор должен оставаться прежним.
  static const double _gapLeft = 6.0;

  /// Смещение центра кружка от СЕРЕДИНЫ высоты последней буквы, px.
  /// Отрицательное — приподнимает кружок над серединой («ещё над»).
  static const double _dropY = -3.0;

  _TitleMetrics? _metrics;
  _TitleMetrics? _previousMetrics;
  String? _text;
  TextStyle? _effective;
  TextDirection? _direction;
  TextScaler? _scaler;

  /// Длительность кросс-фейда имени; она же ведёт переезд кружка.
  static const Duration _nameMotion = Duration(milliseconds: 520);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ensureMetrics();
  }

  @override
  void didUpdateWidget(covariant _TitleWithDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _ensureMetrics();
    }
  }

  void _ensureMetrics() {
    final effective = DefaultTextStyle.of(context).style.merge(widget.style);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    if (_metrics != null &&
        _text == widget.text &&
        _effective == effective &&
        _direction == direction &&
        _scaler == scaler) {
      return;
    }
    final previous = _metrics;
    _text = widget.text;
    _effective = effective;
    _direction = direction;
    _scaler = scaler;
    _metrics = _TitleMetrics.build(
      text: widget.text,
      style: effective,
      direction: direction,
      scaler: scaler,
      gapLeft: _gapLeft,
      dropY: _dropY,
    );
    _previousMetrics = previous;
  }

  @override
  void dispose() {
    _metrics = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = _metrics!;
    final previous = _previousMetrics ?? target;
    return TweenAnimationBuilder<_TitleMetrics>(
      tween: _TitleMetricsTween(begin: previous, end: target),
      duration: _nameMotion,
      curve: Curves.easeOutCubic,
      builder: (context, metrics, _) {
        return SizedBox(
          width: metrics.width,
          height: metrics.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                top: metrics.padTop,
                child: AnimatedSwitcher(
                  duration: _nameMotion,
                  // Имя не «переклеивается» кросс-фейдом: сначала старое
                  // полностью гаснет, потом проявляется новое. При
                  // одновременном fade-in/fade-out два текста полсекунды
                  // лежали друг на друге и читались мусором — особенно на
                  // коротком «Я» → «Classified» → «Я».
                  switchInCurve: const Interval(
                    0.50,
                    1.0,
                    curve: Curves.easeOutCubic,
                  ),
                  switchOutCurve: const Interval(
                    0.50,
                    1.0,
                    curve: Curves.easeInCubic,
                  ),
                  // Оба ребёнка держим слева: иначе короткое имя прыгало
                  // бы в центр широкого слота.
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [...previousChildren, ?currentChild],
                  ),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: RepaintBoundary(child: child),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(widget.text),
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: widget.erase,
                        builder: (context, _) => TypingText(
                          key: const ValueKey('classified_name_typing'),
                          text: widget.text,
                          style: _effective!,
                          progress: widget.erase.value.clamp(0.0, 1.0),
                          erase: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (metrics.lastGlyph != null)
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: widget.erase,
                    builder: (context, _) => IgnorePointer(
                      child: Opacity(
                        opacity: (1 - widget.erase.value).clamp(0.0, 1.0),
                        child: CustomPaint(
                          painter: _DotTailPainter(
                            from: metrics.tailFrom.translate(0, metrics.padTop),
                            to: metrics.tailTo.translate(0, metrics.padTop),
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (metrics.lastGlyph != null)
                Positioned(
                  left: metrics.dotCx - metrics.tapHalf,
                  top: metrics.dotCy - metrics.tapHalf + metrics.padTop,
                  child: AnimatedBuilder(
                    animation: widget.erase,
                    builder: (context, _) => IgnorePointer(
                      ignoring: widget.erase.value > 0.5,
                      child: Opacity(
                        opacity: (1 - widget.erase.value).clamp(0.0, 1.0),
                        child: OnlineDot(onTap: widget.onDotTap),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Геометрия заголовка с кружком. Считается один раз на текст/стиль, а не
/// в каждом кадре анимации: `TextPainter.getBoxesForSelection` на каждом
/// кадре добавлял заметный лаг при переходе имени в CLASSIFIED.
class _TitleMetrics {
  final double width;
  final double height;
  final Rect? lastGlyph;
  final double padTop;
  final double padBottom;
  final double padRight;
  final double dotCx;
  final double dotCy;
  final double tapHalf;
  final Offset tailFrom;
  final Offset tailTo;

  const _TitleMetrics({
    required this.width,
    required this.height,
    required this.lastGlyph,
    required this.padTop,
    required this.padBottom,
    required this.padRight,
    required this.dotCx,
    required this.dotCy,
    required this.tapHalf,
    required this.tailFrom,
    required this.tailTo,
  });

  static _TitleMetrics lerp(_TitleMetrics a, _TitleMetrics b, double t) {
    double mix(double x, double y) => x + (y - x) * t;
    return _TitleMetrics(
      width: mix(a.width, b.width),
      height: mix(a.height, b.height),
      lastGlyph: b.lastGlyph,
      padTop: mix(a.padTop, b.padTop),
      padBottom: mix(a.padBottom, b.padBottom),
      padRight: mix(a.padRight, b.padRight),
      dotCx: mix(a.dotCx, b.dotCx),
      dotCy: mix(a.dotCy, b.dotCy),
      tapHalf: mix(a.tapHalf, b.tapHalf),
      tailFrom: Offset.lerp(a.tailFrom, b.tailFrom, t)!,
      tailTo: Offset.lerp(a.tailTo, b.tailTo, t)!,
    );
  }

  factory _TitleMetrics.build({
    required String text,
    required TextStyle style,
    required TextDirection direction,
    required TextScaler scaler,
    required double gapLeft,
    required double dropY,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    Rect? lastGlyph;
    if (text.isNotEmpty) {
      final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: text.length - 1, extentOffset: text.length),
      );
      if (boxes.isNotEmpty) lastGlyph = boxes.last.toRect();
    }
    final tapHalf = OnlineDot.tapTarget / 2;
    final dotRadius = OnlineDot.dotSize / 2;
    final dotCx = (lastGlyph?.right ?? painter.width) + gapLeft + dotRadius;
    final dotCy =
        ((lastGlyph?.top ?? 0) + (lastGlyph?.bottom ?? painter.height)) / 2 +
        dropY;
    final padTop = math.max(0.0, tapHalf - dotCy);
    final padBottom = math.max(0.0, dotCy + tapHalf - painter.height);
    final padRight = math.max(0.0, dotCx + tapHalf - painter.width);
    final tailFrom = Offset(
      lastGlyph?.right ?? painter.width,
      ((lastGlyph?.top ?? 0) + (lastGlyph?.bottom ?? painter.height)) / 2 - 1,
    );
    final tailTo = Offset(dotCx - 2.6, dotCy - 1.4);
    final width = painter.width + padRight;
    final height = painter.height + padTop + padBottom;
    painter.dispose();
    return _TitleMetrics(
      width: width,
      height: height,
      lastGlyph: lastGlyph,
      padTop: padTop,
      padBottom: padBottom,
      padRight: padRight,
      dotCx: dotCx,
      dotCy: dotCy,
      tapHalf: tapHalf,
      tailFrom: tailFrom,
      tailTo: tailTo,
    );
  }
}

class _TitleMetricsTween extends Tween<_TitleMetrics> {
  _TitleMetricsTween({required super.begin, required super.end});

  @override
  _TitleMetrics lerp(double t) => _TitleMetrics.lerp(begin!, end!, t);
}

/// Тонкий «хвостик» от буквы заголовка к кружку онлайна: короткая дуга с
/// лёгким изгибом вниз — росчерк, из которого «вырастает» кружок.
///
/// Цвет берётся из темы с малой альфой: на светлой теме хвостик тёмный и
/// деликатный, на тёмной — светлый; он не спорит с глифом, а только ведёт
/// взгляд от буквы к статусу.
class _DotTailPainter extends CustomPainter {
  const _DotTailPainter({
    required this.from,
    required this.to,
    required this.color,
  });

  final Offset from;
  final Offset to;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Контрольная точка «под» хвостиком: линия получается выпуклой вниз, как
    // росчерк пера, а не прямой штрих.
    final mid = Offset(
      (from.dx + to.dx) / 2 + 1.6,
      (from.dy + to.dy) / 2 + 3.2,
    );
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..quadraticBezierTo(mid.dx, mid.dy, to.dx, to.dy);
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _DotTailPainter oldDelegate) =>
      oldDelegate.from != from ||
      oldDelegate.to != to ||
      oldDelegate.color != color;
}
