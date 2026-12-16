import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/locale_provider.dart';
import '../services/haptics.dart';
import '../utils/motion_prefs.dart';
import '../services/prefs.dart';
import '../services/profile_service.dart';
import '../utils/design_tokens.dart';
import 'online_dot.dart';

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
/// Тап плавно гасит имя и показывает `CLASSIFIED`; повторный — наоборот.
/// На экране никогда не накладываются два текста. Состояние сохраняется
/// в prefs (`title_blurred`) и переживает перезапуск.
class AnimatedBlurTitle extends StatefulWidget {
  /// Тап по кружку онлайна — открыть профиль.
  final VoidCallback? onOnlineTap;

  const AnimatedBlurTitle({super.key, this.onOnlineTap});

  @override
  State<AnimatedBlurTitle> createState() => _AnimatedBlurTitleState();
}

class _AnimatedBlurTitleState extends State<AnimatedBlurTitle>
    with TickerProviderStateMixin {
  /// Стирание 420 мс + набор 220 мс — те же длительности, что у
  /// `SmoothTyping` в полях ввода.
  static const Duration _letterMotion = Duration(milliseconds: 640);
  static const double _nameEnd = 420 / 640;

  /// 0 — видно имя, 1 — виден бейдж `CLASSIFIED`. Одно числовое состояние:
  /// при частых тапах прозрачность просто идёт обратно, и два слоя никогда не
  /// оказываются видимыми одновременно.
  late AnimationController _controller;
  late final _TitlePhase _eraseAnimation;
  late final _TitlePhase _badgeAnimation;
  bool _hidden = false;
  late final AnimationController _pressTrace;

  @override
  void initState() {
    super.initState();
    _pressTrace = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 185),
      reverseDuration: const Duration(milliseconds: 310),
    );
    _hidden = globalPrefs.getBool('title_blurred') ?? false;
    _controller = AnimationController(
      duration: _letterMotion,
      vsync: this,
      value: _hidden ? 1.0 : 0.0,
    );
    _eraseAnimation = _TitlePhase(_controller, const Interval(0, _nameEnd));
    _badgeAnimation = _TitlePhase(_controller, const Interval(_nameEnd, 1));
  }

  @override
  void dispose() {
    _eraseAnimation.dispose();
    _badgeAnimation.dispose();
    _controller.dispose();
    _pressTrace.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _pressTrace.value = 0;
      return;
    }
    if (pressed) {
      _pressTrace.forward();
    } else {
      _pressTrace.reverse();
    }
  }

  void _toggle() {
    Haptics.heavy();
    _hidden = !_hidden;
    globalPrefs.setBool('title_blurred', _hidden);
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _controller.value = _hidden ? 1.0 : 0.0;
    } else {
      final remaining = _hidden
          ? 1 - _controller.value
          : _ReverseLetterCurve.timeline(_controller.value);
      _controller.animateTo(
        _hidden ? 1.0 : 0.0,
        duration: _letterMotion * remaining,
        // A reversal starts at the current phase and keeps its tempo;
        // it does not apply the full transition curve to a partial move.
        curve: _hidden ? Curves.linear : _ReverseLetterCurve(_controller.value),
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
    return GestureDetector(
      onTap: _toggle,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      behavior: HitTestBehavior.opaque,
      child: CustomPaint(
        key: const ValueKey('home_title_press_trace'),
        foregroundPainter: _TitlePressTrace(_pressTrace),
        child: _ClassifiedReveal(
          erase: _eraseAnimation,
          type: _badgeAnimation,
          // Keep the text paragraph mounted and animate only its opacity.
          // Rasterizing and moving individual glyphs kept submitting a
          // changing atlas every frame, including the final name frame.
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

// A short hand-drawn stroke instead of a filled press surface. Paint only:
// keeping the name subtree untouched also keeps the online dot in place.
class _TitlePressTrace extends CustomPainter {
  _TitlePressTrace(this.progress) : super(repaint: progress);

  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress.value <= 0 || size.isEmpty) return;
    final amount = Curves.easeInOutSine.transform(progress.value);
    final length = math.min(44.0, size.width * .42) * amount;
    final x = 1.0 + (1 - amount) * 4;
    final y = size.height - 1;
    canvas.drawPath(
      Path()
        ..moveTo(x, y)
        ..quadraticBezierTo(x + length * .35, y + 1.2, x + length, y - 2),
      Paint()
        ..color = BrandColors.red.withValues(alpha: .72 * amount)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_TitlePressTrace oldDelegate) =>
      oldDelegate.progress != progress;
}

/// A clamped phase is silent while the other word is moving. Animation.drive
/// forwards every parent tick even when the interval's value hasn't changed.
class _TitlePhase extends Animation<double> {
  _TitlePhase(this.parent, this.curve) {
    _listeners = ValueNotifier(value);
    parent.addListener(_notifyChanged);
  }

  final Animation<double> parent;
  final Curve curve;
  late final ValueNotifier<double> _listeners;

  @override
  double get value => curve.transform(parent.value);

  @override
  AnimationStatus get status => parent.status;

  void _notifyChanged() => _listeners.value = value;

  @override
  void addListener(VoidCallback listener) => _listeners.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _listeners.removeListener(listener);

  @override
  void addStatusListener(AnimationStatusListener listener) =>
      parent.addStatusListener(listener);

  @override
  void removeStatusListener(AnimationStatusListener listener) =>
      parent.removeStatusListener(listener);

  void dispose() {
    parent.removeListener(_notifyChanged);
    _listeners.dispose();
  }
}

/// Converts a forward reveal position to the remaining reverse time:
/// hiding the badge takes 420 ms, typing the name takes 220 ms.
class _ReverseLetterCurve extends Curve {
  const _ReverseLetterCurve(this.start);

  final double start;
  static const double _nameEnd = _AnimatedBlurTitleState._nameEnd;

  static double timeline(double value) => value <= _nameEnd
      ? value * (1 - _nameEnd) / _nameEnd
      : (1 - _nameEnd) + (value - _nameEnd) * _nameEnd / (1 - _nameEnd);

  static double _position(double value) => value <= 1 - _nameEnd
      ? value * _nameEnd / (1 - _nameEnd)
      : _nameEnd + (value - (1 - _nameEnd)) * (1 - _nameEnd) / _nameEnd;

  @override
  double transformInternal(double t) {
    final remaining = timeline(start) * (1 - t);
    final phaseStart = math.min(60 / 640, timeline(start) * .4);
    if (remaining >= phaseStart) return 1 - _position(remaining) / start;
    final u = 1 - remaining / phaseStart;
    // Keep unit velocity as we enter the short settling phase, then settle to
    // zero at the visible endpoint instead of stopping a linear ramp.
    final eased = u + u * u * (1 - u);
    return 1 - _position(phaseStart * (1 - eased)) / start;
  }
}

/// «Засекретка»: имя гаснет, затем проявляется `CLASSIFIED`; при
/// повторном тапе — наоборот. В любой момент виден не более чем
/// один слой: пока имя не стёрто до конца, бейдж ещё не начинает появляться.
///
/// Оба слоя остаются в дереве: они держат ширину шапки, иначе при уходе в
/// CLASSIFIED заголовок схлопывался бы и кружок онлайна прыгал.
class _ClassifiedReveal extends StatelessWidget {
  final Animation<double> erase;
  final Animation<double> type;
  final Widget name;

  const _ClassifiedReveal({
    required this.erase,
    required this.type,
    required this.name,
  });

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.centerLeft,
    children: [
      _TitleGate(
        animation: erase,
        below: false,
        builder: (closed, child) =>
            ExcludeSemantics(excluding: closed, child: child),
        child: FadeTransition(
          key: const ValueKey('classified_name_typing'),
          opacity: ReverseAnimation(erase),
          child: _TitleScan(
            visibility: ReverseAnimation(erase),
            child: RepaintBoundary(child: name),
          ),
        ),
      ),
      _TitleGate(
        animation: type,
        below: true,
        builder: (closed, child) =>
            ExcludeSemantics(excluding: closed, child: child),
        child: IgnorePointer(child: _ClassifiedBadge(animation: type)),
      ),
    ],
  );
}

/// Reveal native glyphs with a paint-only scan, never a stretched texture.
class _TitleScan extends StatelessWidget {
  const _TitleScan({required this.visibility, required this.child});

  final Animation<double> visibility;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _TitleScanEdge(visibility),
    child: ClipRect(
      key: const ValueKey('classified_scan_clip'),
      clipBehavior: Clip.hardEdge,
      clipper: _TitleScanClip(visibility),
      child: child,
    ),
  );
}

class _TitleScanClip extends CustomClipper<Rect> {
  _TitleScanClip(this.visibility) : super(reclip: visibility);

  final Animation<double> visibility;

  @override
  Rect getClip(Size size) {
    // Restore italic overhang and the indicator halo at rest.
    const bleed = 4.0;
    final travel = Curves.easeInOutSine.transform(visibility.value);
    final edge = (size.width + 2 * bleed) * travel - bleed;
    return Rect.fromLTRB(-bleed, -bleed, edge, size.height + bleed);
  }

  @override
  bool shouldReclip(_TitleScanClip oldClipper) =>
      oldClipper.visibility != visibility;
}

class _TitleScanEdge extends CustomPainter {
  _TitleScanEdge(this.visibility) : super(repaint: visibility);

  final Animation<double> visibility;

  @override
  void paint(Canvas canvas, Size size) {
    final p = visibility.value;
    if (p <= 0 || p >= 1 || size.isEmpty) return;
    final travel = Curves.easeInOutSine.transform(p);
    final x = ((size.width + 8) * travel - 4).clamp(0.0, size.width).toDouble();
    final paint = Paint()
      ..color = BrandColors.red.withValues(alpha: .68 * math.sin(math.pi * p))
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    final y = size.height - 1;
    canvas.drawPath(
      Path()
        ..moveTo(math.max(0.0, x - 11 * math.sin(math.pi * p)), y)
        ..lineTo(math.max(0.0, x - 2), y)
        ..lineTo(x, y - 3.2),
      paint..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_TitleScanEdge oldDelegate) =>
      oldDelegate.visibility != visibility;
}

/// Semantics and hit-test state changes at one threshold; the visual
/// animation continues in paint without rebuilding wrappers on every tick.
class _TitleGate extends StatefulWidget {
  const _TitleGate({
    required this.animation,
    required this.below,
    required this.builder,
    required this.child,
  });

  final Animation<double> animation;
  final bool below;
  final Widget Function(bool, Widget) builder;
  final Widget child;

  @override
  State<_TitleGate> createState() => _TitleGateState();
}

class _TitleGateState extends State<_TitleGate> {
  late bool _closed;

  bool _readGate() =>
      widget.below ? widget.animation.value < .5 : widget.animation.value > .5;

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

/// Полупрозрачный бейдж «CLASSIFIED»: без свечения, сканлайнов и цветных
/// двойников. Один тон темы, тонкая кромка и тихая алая точка.
class _ClassifiedBadge extends StatelessWidget {
  /// 0 — бейдж ещё не появился, 1 — набран полностью.
  final Animation<double> animation;

  const _ClassifiedBadge({required this.animation});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final textStyle = TextStyle(
      fontSize: 9.5,
      height: 1.0,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.35,
      fontFamily: 'monospace',
      color: cs.onSurfaceVariant.withValues(alpha: 0.78),
    );
    return RepaintBoundary(
      child: CustomPaint(
        painter: _ClassifiedBadgePainter(
          animation: animation,
          fill: cs.surfaceContainerHighest.withValues(alpha: dark ? .30 : .44),
          edge: cs.outlineVariant.withValues(alpha: dark ? .32 : .46),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.8, vertical: 3.8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 8.5),
              // Constant width prevents the badge jumping during the reveal.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: FadeTransition(
                    key: const ValueKey('classified_badge_typing'),
                    opacity: animation,
                    child: RepaintBoundary(
                      child: _TitleScan(
                        visibility: animation,
                        child: Text(
                          'CLASSIFIED',
                          style: textStyle,
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClassifiedBadgePainter extends CustomPainter {
  _ClassifiedBadgePainter({
    required this.animation,
    required this.fill,
    required this.edge,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Color fill;
  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = Curves.easeInOutSine.transform(animation.value);
    if (opacity == 0) return;
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(7),
    );
    final paint = Paint()..color = fill.withValues(alpha: fill.a * opacity);
    canvas.drawRRect(shape, paint);
    paint
      ..color = edge.withValues(alpha: edge.a * opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8;
    canvas.drawRRect(shape.deflate(.4), paint);
    paint
      ..style = PaintingStyle.fill
      ..color = BrandColors.red.withValues(alpha: .45 * opacity);
    canvas.drawCircle(Offset(10.55, size.height / 2), 1.75, paint);
  }

  @override
  bool shouldRepaint(covariant _ClassifiedBadgePainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.fill != fill ||
      oldDelegate.edge != edge;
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
                    child: Text(widget.text, style: _effective!, maxLines: 1),
                  ),
                ),
              ),
              if (metrics.lastGlyph != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _DotTailPainter(
                        from: metrics.tailFrom.translate(0, metrics.padTop),
                        to: metrics.tailTo.translate(0, metrics.padTop),
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              if (metrics.lastGlyph != null)
                Positioned(
                  left: metrics.dotCx - metrics.tapHalf,
                  top: metrics.dotCy - metrics.tapHalf + metrics.padTop,
                  child: _TitleGate(
                    animation: widget.erase,
                    below: false,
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
