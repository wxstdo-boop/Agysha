import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../utils/motion_prefs.dart';
import '../services/prefs.dart';
import '../services/profile_service.dart';
import '../utils/design_tokens.dart';
import 'online_dot.dart';
import 'press_scale.dart';

/// Заголовок шапки главного экрана: «Agysha» или короткое имя юзера.
///
/// Кружок онлайна «растёт» из нижнего правого угла последней буквы заголовка,
/// от буквы к нему идёт тонкий хвостик (см. [_TitleWithDot]) — по кружку
/// открывается профиль ([OnlineDot]). Новогодняя шапка Деда Мороза отсюда
/// убрана.
///
/// Имя в профиле можно сменить на лету: заголовок меняется плавно
/// (AnimatedSwitcher — кросс-фейд с лёгким масштабом), а не подменяется кадром.
///
/// Тап по заголовку прячет имя: оно мягко гаснет, а на его месте проявляется
/// прозрачный бейдж `CLASSIFIED`. Повторный тап возвращает имя. Состояние
/// живёт в prefs (`title_blurred`), поэтому переживает перезапуск.
class AnimatedBlurTitle extends StatefulWidget {
  /// Тап по кружку онлайна — открыть профиль.
  final VoidCallback? onOnlineTap;

  const AnimatedBlurTitle({super.key, this.onOnlineTap});

  @override
  State<AnimatedBlurTitle> createState() => _AnimatedBlurTitleState();
}

class _AnimatedBlurTitleState extends State<AnimatedBlurTitle>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late final Animation<double> _nameOpacity;
  late final Animation<double> _badgeOpacity;
  late final Animation<Offset> _nameShift;
  late final Animation<Offset> _badgeShift;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    _hidden = globalPrefs.getBool('title_blurred') ?? false;
    _controller = AnimationController(
      duration: const Duration(milliseconds: 520),
      vsync: this,
      value: _hidden ? 0.0 : 1.0,
    );
    // Оба слоя читают ОДИН контроллер напрямую: кадр обновляет только
    // прозрачность (RenderAnimatedOpacity), без пересборки Stack и текста.
    // Имя уходит первым и возвращается последним, поэтому две надписи не
    // накладываются; общий конец фазы (32–44 %) даёт мягкую передачу.
    _nameOpacity = _controller.drive(
      TweenSequence<double>([
        TweenSequenceItem(tween: ConstantTween<double>(0), weight: 32),
        TweenSequenceItem(
          tween: Tween(
            begin: 0.0,
            end: 1.0,
          ).chain(CurveTween(curve: Curves.easeInOutCubic)),
          weight: 52,
        ),
        TweenSequenceItem(tween: ConstantTween<double>(1), weight: 16),
      ]),
    );
    _badgeOpacity = _controller.drive(
      TweenSequence<double>([
        TweenSequenceItem(tween: ConstantTween<double>(1), weight: 4),
        TweenSequenceItem(
          tween: Tween(
            begin: 1.0,
            end: 0.0,
          ).chain(CurveTween(curve: Curves.easeInOutCubic)),
          weight: 40,
        ),
        TweenSequenceItem(tween: ConstantTween<double>(0), weight: 56),
      ]),
    );
    // Лёгкая вертикальная передача: имя поднимается с нижней позиции, бейдж
    // уходит вверх. Смещение — доли высоты самого слоя (2–3 px), поэтому
    // движение читается, но не выглядит «прыжком»; масштаба нет, чтобы
    // глифы не мылились.
    _nameShift = _controller.drive(
      TweenSequence<Offset>([
        TweenSequenceItem(
          tween: ConstantTween<Offset>(const Offset(0, 0.08)),
          weight: 32,
        ),
        TweenSequenceItem(
          tween: Tween<Offset>(
            begin: const Offset(0, 0.08),
            end: Offset.zero,
          ).chain(CurveTween(curve: Curves.easeOutCubic)),
          weight: 52,
        ),
        TweenSequenceItem(
          tween: ConstantTween<Offset>(Offset.zero),
          weight: 16,
        ),
      ]),
    );
    _badgeShift = _controller.drive(
      TweenSequence<Offset>([
        TweenSequenceItem(tween: ConstantTween<Offset>(Offset.zero), weight: 4),
        TweenSequenceItem(
          tween: Tween<Offset>(
            begin: Offset.zero,
            end: const Offset(0, -0.14),
          ).chain(CurveTween(curve: Curves.easeInCubic)),
          weight: 40,
        ),
        TweenSequenceItem(
          tween: ConstantTween<Offset>(const Offset(0, -0.14)),
          weight: 56,
        ),
      ]),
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
      _controller.value = _hidden ? 0.0 : 1.0;
    } else if (_hidden) {
      _controller.reverse();
    } else {
      _controller.forward();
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
          nameOpacity: _nameOpacity,
          badgeOpacity: _badgeOpacity,
          nameShift: _nameShift,
          badgeShift: _badgeShift,
          visibleChild: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedBuilder(
              // Имя юзера в шапке: как только профиль сохраняет короткое имя,
              // заголовок сам меняется на него — без пересборки всего Home.
              animation: ProfileService(),
              builder: (context, _) {
                // Своё имя вместо «Agysha»: пустое поле оставляем брендом,
                // чтобы шапка не оставалась пустой у нового пользователя.
                final name = ProfileService().displayName;
                final title = name.isNotEmpty ? name : 'Agysha';
                // Смена имени — плавная: кросс-фейд со сдвигом, а не
                // мгновенная подмена текста. Масштаба здесь НЕТ: он заставлял
                // GPU фильтровать буквы, и при смене на «Classified»/обратно
                // заголовок расплывался. Глифы остаются растром в своём слое.
                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 520),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position:
                          Tween<Offset>(
                                begin: const Offset(0, 0.06),
                                end: Offset.zero,
                              )
                              .chain(CurveTween(curve: Curves.easeOutCubic))
                              .animate(anim),
                      child: RepaintBoundary(child: child),
                    ),
                  ),
                  child: _TitleWithDot(
                    key: ValueKey(title),
                    text: title,
                    style: style,
                    onDotTap: widget.onOnlineTap ?? () {},
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Мягкая «засекретка» вместо глитча: имя сначала гаснет, потом на его
/// месте проявляется полупрозрачный бейдж. Обе стороны идут по одной кривой
/// с нулевой скоростью на концах — перехода не видно как «щелчка», а две
/// надписи не накладываются друг на друга.
///
/// Имя остаётся в дереве даже скрытым: оно держит ширину шапки, иначе при
/// уходе в CLASSIFIED заголовок схлопывался и кружок онлайна прыгал.
class _ClassifiedReveal extends StatelessWidget {
  final Animation<double> nameOpacity;
  final Animation<double> badgeOpacity;
  final Animation<Offset> nameShift;
  final Animation<Offset> badgeShift;
  final Widget visibleChild;

  const _ClassifiedReveal({
    required this.nameOpacity,
    required this.badgeOpacity,
    required this.nameShift,
    required this.badgeShift,
    required this.visibleChild,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.centerLeft,
      children: [
        // Текст растрируется в СВОЁМ слое и только один раз: прозрачность
        // гасит готовый растр, а не перерисовывает глифы каждый кадр.
        // Сдвиг не масштабирует буквы — растр лишь переносится на 2–3 px,
        // поэтому глифы остаются чёткими.
        SlideTransition(
          key: const ValueKey('classified_name_shift'),
          position: nameShift,
          child: FadeTransition(
            key: const ValueKey('classified_name_fade'),
            opacity: nameOpacity,
            child: RepaintBoundary(child: visibleChild),
          ),
        ),
        // Бейдж живёт в дереве всегда (при нулевой прозрачности) — он
        // держит ширину будущего состояния. Иначе у короткого имени шапка
        // на переходе расширялась бы под бейдж и кружок онлайна прыгал.
        SlideTransition(
          key: const ValueKey('classified_badge_shift'),
          position: badgeShift,
          child: FadeTransition(
            key: const ValueKey('classified_badge_fade'),
            opacity: badgeOpacity,
            child: const RepaintBoundary(
              child: IgnorePointer(child: _ClassifiedBadge()),
            ),
          ),
        ),
      ],
    );
  }
}

/// Полупрозрачный бейдж «CLASSIFIED»: без свечения, сканлайнов и цветных
/// двойников. Один тон темы, тонкая кромка и тихая алая точка.
class _ClassifiedBadge extends StatelessWidget {
  const _ClassifiedBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: dark ? 0.40 : 0.55),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: dark ? 0.42 : 0.58),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 3,
            height: 3,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: BrandColors.red.withValues(alpha: 0.52),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            'CLASSIFIED',
            style: TextStyle(
              fontSize: 8.5,
              height: 1.0,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.6,
              fontFamily: 'monospace',
              color: cs.onSurfaceVariant.withValues(alpha: 0.82),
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
class _TitleWithDot extends StatelessWidget {
  final String text;
  final TextStyle style;
  final VoidCallback onDotTap;

  const _TitleWithDot({
    super.key,
    required this.text,
    required this.style,
    required this.onDotTap,
  });

  /// Зазор между правым краем последней буквы и ЛЕВЫМ краем кружка, px.
  /// Кружок стоит справа с воздухом — на букву не налезает. Считается от
  /// диаметра кружка: он растёт, а зазор должен оставаться прежним.
  static const double _gapLeft = 6.0;

  /// Смещение центра кружка от СЕРЕДИНЫ высоты последней буквы, px.
  /// Отрицательное — приподнимает кружок над серединой («ещё над»).
  static const double _dropY = -3.0;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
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
    // Центр кружка: СПРАВА от последней буквы, у СЕРЕДИНЫ её высоты (чуть
    // выше середины — «ещё над»). Зона тапа OnlineDot — квадрат 30×30.
    final tapHalf = OnlineDot.tapTarget / 2;
    // Левый край кружка ставим в фиксированный зазор от буквы: диаметр кружка
    // может меняться, а воздух до буквы должен оставаться тем же.
    final dotRadius = OnlineDot.dotSize / 2;
    final dotCx = (lastGlyph?.right ?? painter.width) + _gapLeft + dotRadius;
    final dotCy =
        ((lastGlyph?.top ?? 0) + (lastGlyph?.bottom ?? painter.height)) / 2 +
        _dropY;

    // Stack хит-тестит только ВНУТРИ своих границ: кружок, вынесенный за
    // границы, было бы не нажать. Поэтому раздуваем рамку на недостающие поля,
    // а текст внутри сдвигаем на ту же величину — вертикальный центр текста не
    // меняется, шапка не «съезжает».
    final padTop = math.max(0.0, tapHalf - dotCy);
    final padBottom = math.max(0.0, dotCy + tapHalf - painter.height);
    final padRight = math.max(0.0, dotCx + tapHalf - painter.width);
    // Короткий росчерк от середины буквы к кружку — кружок читается
    // продолжением имени, а не отдельной точкой.
    final tailFrom = Offset(
      lastGlyph?.right ?? painter.width,
      ((lastGlyph?.top ?? 0) + (lastGlyph?.bottom ?? painter.height)) / 2 - 1,
    );
    final tailTo = Offset(dotCx - 2.6, dotCy - 1.4);
    return SizedBox(
      width: painter.width + padRight,
      height: painter.height + padTop + padBottom,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: padTop,
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          if (lastGlyph != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _DotTailPainter(
                    from: tailFrom.translate(0, padTop),
                    to: tailTo.translate(0, padTop),
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          if (lastGlyph != null)
            Positioned(
              left: dotCx - tapHalf,
              top: dotCy - tapHalf + padTop,
              child: OnlineDot(onTap: onDotTap),
            ),
        ],
      ),
    );
  }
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
