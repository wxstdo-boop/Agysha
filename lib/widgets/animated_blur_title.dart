import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/locale_provider.dart';
import '../services/haptics.dart';
import '../utils/motion_prefs.dart';
import '../services/prefs.dart';
import '../services/profile_service.dart';
import 'online_dot.dart';
import 'press_scale.dart';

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
/// Тап плавно гасит имя вместе с кружком; повторный возвращает имя.
/// На месте скрытого заголовка остаётся пустота. Состояние сохраняется
/// в prefs (`title_blurred`) и переживает перезапуск.
class AnimatedBlurTitle extends StatefulWidget {
  /// Тап по кружку онлайна — открыть профиль.
  final VoidCallback? onOnlineTap;

  const AnimatedBlurTitle({super.key, this.onOnlineTap});

  @override
  State<AnimatedBlurTitle> createState() => _AnimatedBlurTitleState();
}

class _AnimatedBlurTitleState extends State<AnimatedBlurTitle>
    with SingleTickerProviderStateMixin {
  static const Duration _letterMotion = Duration(milliseconds: 420);

  /// 0 — имя видно, 1 — заголовок полностью прозрачен.
  late final AnimationController _controller;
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
      CurveTween(curve: Curves.easeInOutSine),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    Haptics.heavy();
    _hidden = !_hidden;
    globalPrefs.setBool('title_blurred', _hidden);
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _controller.value = _hidden ? 1.0 : 0.0;
    } else {
      final target = _hidden ? 1.0 : 0.0;
      final remaining = (target - _controller.value).abs();
      // Reverse from the current opacity and position without jumping, using
      // the same timeline both ways and no invisible wait for a badge.
      _controller.animateTo(
        target,
        duration: _letterMotion * remaining,
        curve: Curves.linear,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 27,
      fontFamilyFallback: [
        'Noto Color Emoji',
        'Apple Color Emoji',
        'Segoe UI Emoji',
      ],
      fontWeight: FontWeight.w700,
      fontStyle: FontStyle.italic,
      letterSpacing: -0.8,
    );
    return PressScale(
      softTilt: true,
      maxTiltAngle: .23,
      pressedScale: .936,
      repeatGuard: Duration.zero,
      minTapProgress: .4,
      curve: Curves.easeInOutSine,
      duration: const Duration(milliseconds: 220),
      releaseDuration: const Duration(milliseconds: 390),
      child: GestureDetector(
        onTap: _toggle,
        behavior: HitTestBehavior.opaque,
        child: _NameReveal(
          erase: _eraseAnimation,
          // Keep the text paragraph mounted and animate only its opacity.
          // Rasterizing and moving individual glyphs kept submitting a
          // changing atlas every frame, including the final name frame.
          name: AnimatedBuilder(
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
    );
  }
}

// Move the entire title in whole pixels, without filtering individual glyphs.
class _TitleDrift extends StatelessWidget {
  const _TitleDrift({
    required this.hiddenAmount,
    required this.travel,
    required this.child,
  });

  final Animation<double> hiddenAmount;
  final Offset travel;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: hiddenAmount,
    child: child,
    builder: (context, child) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      double snap(double value) => (value * dpr).roundToDouble() / dpr;
      final delta = travel * hiddenAmount.value;
      return Transform.translate(
        offset: Offset(snap(delta.dx), snap(delta.dy)),
        transformHitTests: false,
        child: child,
      );
    },
  );
}

/// Keep the same layout and opaque parent hit region while fading the name.
/// Hidden text is also excluded from the accessibility tree.
class _NameReveal extends StatelessWidget {
  final Animation<double> erase;
  final Widget name;

  const _NameReveal({required this.erase, required this.name});

  @override
  Widget build(BuildContext context) => _TitleGate(
    animation: erase,
    builder: (closed, child) =>
        ExcludeSemantics(excluding: closed, child: child),
    child: FadeTransition(
      key: const ValueKey('classified_name_typing'),
      opacity: ReverseAnimation(erase),
      child: _TitleDrift(
        hiddenAmount: erase,
        travel: const Offset(-7, 2),
        child: RepaintBoundary(child: name),
      ),
    ),
  );
}

/// Semantics and hit-test state changes at one threshold; the visual
/// animation continues in paint without rebuilding wrappers on every tick.
class _TitleGate extends StatefulWidget {
  const _TitleGate({
    required this.animation,
    required this.builder,
    required this.child,
  });

  final Animation<double> animation;
  final Widget Function(bool, Widget) builder;
  final Widget child;

  @override
  State<_TitleGate> createState() => _TitleGateState();
}

class _TitleGateState extends State<_TitleGate> {
  late bool _closed;

  bool _readGate() => widget.animation.value > .5;

  void _updateGate() {
    final value = _readGate();
    if (value != _closed) setState(() => _closed = value);
  }

  @override
  void initState() {
    super.initState();
    _closed = _readGate();
    widget.animation.addListener(_updateGate);
  }

  @override
  void didUpdateWidget(covariant _TitleGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeListener(_updateGate);
      widget.animation.addListener(_updateGate);
    }
    _closed = _readGate();
  }

  @override
  void dispose() {
    widget.animation.removeListener(_updateGate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_closed, widget.child);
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
        return LayoutBuilder(
          builder: (context, box) {
            // Scale only the name. Keep the profile button easy to tap.
            final width = math.min(box.maxWidth, metrics.width);
            final shift = width - metrics.width;
            final height = math.min(box.maxHeight, metrics.height);
            final dy = (height - metrics.height) / 2 + metrics.padTop;
            return SizedBox(
              width: width,
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: math.max(0, width - metrics.padRight),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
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
                        layoutBuilder: (currentChild, previousChildren) =>
                            Stack(
                              alignment: Alignment.centerLeft,
                              children: [...previousChildren, ?currentChild],
                            ),
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: RepaintBoundary(child: child),
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(widget.text),
                          child: Text(
                            widget.text,
                            style: _effective!,
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _DotTailPainter(
                          from: metrics.tailFrom.translate(shift, dy),
                          to: metrics.tailTo.translate(shift, dy),
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: metrics.dotCx - metrics.tapHalf + shift,
                    top: (metrics.dotCy - metrics.tapHalf + dy).clamp(
                      0.0,
                      math.max(0.0, height - metrics.tapHalf * 2),
                    ),
                    child: _TitleGate(
                      animation: widget.erase,
                      child: OnlineDot(onTap: widget.onDotTap),
                      builder: (closed, child) =>
                          IgnorePointer(ignoring: closed, child: child),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Геометрия заголовка с кружком. Считается один раз на текст/стиль, а не
/// в каждом кадре анимации: `TextPainter.getBoxesForSelection` на каждом
/// кадре добавлял заметный лаг при скрытии имени.
class _TitleMetrics {
  final double width;
  final double height;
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
        TextSelection(
          baseOffset: text.length - text.characters.last.length,
          extentOffset: text.length,
        ),
      );
      if (boxes.isNotEmpty) lastGlyph = boxes.last.toRect();
    }
    final tapHalf = OnlineDot.tapTarget / 2;
    final dotRadius = OnlineDot.dotSize / 2;
    final dotCx = painter.width + gapLeft + dotRadius;
    final dotCy =
        ((lastGlyph?.top ?? 0) + (lastGlyph?.bottom ?? painter.height)) / 2 +
        dropY;
    final padTop = math.max(0.0, tapHalf - dotCy);
    final padBottom = math.max(0.0, dotCy + tapHalf - painter.height);
    final padRight = math.max(0.0, dotCx + tapHalf - painter.width);
    final tailFrom = Offset(
      painter.width,
      ((lastGlyph?.top ?? 0) + (lastGlyph?.bottom ?? painter.height)) / 2 - 1,
    );
    final tailTo = Offset(dotCx - 2.6, dotCy - 1.4);
    final width = painter.width + padRight;
    final height = painter.height + padTop + padBottom;
    painter.dispose();
    return _TitleMetrics(
      width: width,
      height: height,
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
    // Лента, а не волосок: широкое свечение, плотное ядро и тонкий блик.
    // Изгиб чуть ниже прямой, чтобы хвостик читался росчерком к капле.
    final bow = Offset(
      (from.dx + to.dx) / 2 + 2.4,
      (from.dy + to.dy) / 2 + 6.4,
    );
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..quadraticBezierTo(bow.dx, bow.dy, to.dx, to.dy);
    final bounds = Rect.fromPoints(from, to).inflate(8);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF8B5CFF).withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6)
        ..isAntiAlias = true,
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0x2EF6F1FF),
            Color(0x59C9B6FF),
            Color(0x447C3AED),
          ],
        ).createShader(bounds)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.20)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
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
