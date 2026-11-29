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
/// Имя в профиле можно сменить на лету: заголовок меняется плавным
/// кросс-фейдом со сдвигом, без масштаба — глифы не расплываются.
///
/// Тап по заголовку прячет имя: поперёк шапки плавно проходит
/// полупрозрачная стеклянная полоса, под её полным покрытием имя сменяется
/// бейджем `CLASSIFIED`, и полоса так же мягко уходит. Повторный тап
/// возвращает имя. Состояние живёт в prefs (`title_blurred`), поэтому
/// переживает перезапуск. Частые тапы не смешивают надписи: видимым всегда
/// остаётся ровно один слой, а полоса лишь ведёт переход.
class AnimatedBlurTitle extends StatefulWidget {
  /// Тап по кружку онлайна — открыть профиль.
  final VoidCallback? onOnlineTap;

  const AnimatedBlurTitle({super.key, this.onOnlineTap});

  @override
  State<AnimatedBlurTitle> createState() => _AnimatedBlurTitleState();
}

class _AnimatedBlurTitleState extends State<AnimatedBlurTitle>
    with SingleTickerProviderStateMixin {
  static const Duration _veilMotion = Duration(milliseconds: 620);

  /// 0 — видно имя, 1 — виден бейдж `CLASSIFIED`. Одно числовое состояние:
  /// при частых тапах полоса просто разворачивается обратно, и два слоя
  /// никогда не оказываются видимыми одновременно.
  late AnimationController _controller;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    _hidden = globalPrefs.getBool('title_blurred') ?? false;
    _controller = AnimationController(
      duration: _veilMotion,
      vsync: this,
      value: _hidden ? 1.0 : 0.0,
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
      // цель, поэтому полоса плавно разворачивается с текущей ширины.
      _controller.animateTo(
        _hidden ? 1.0 : 0.0,
        duration: _veilMotion,
        curve: Curves.easeInOutCubic,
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

/// «Засекретка» полупрозрачной полосой: полоса растёт слева направо,
/// полностью накрывает заголовок, под её покровом видимый слой меняется
/// (имя ↔ бейдж), затем полоса уходит тем же движением.
///
/// Слои не смешиваются: в любой момент виден РОВНО один — имя при
/// `reveal < 0.5`, бейдж при `reveal >= 0.5`; переключение происходит в
/// середине, когда полоса уже полностью закрыла текст. Поэтому частые тапы
/// лишь разворачивают полосу, а не показывают две надписи одновременно.
///
/// Оба слоя остаются в дереве: они держат ширину шапки, иначе при уходе в
/// CLASSIFIED заголовок схлопывался бы и кружок онлайна прыгал.
class _ClassifiedReveal extends StatelessWidget {
  final Animation<double> reveal;
  final Widget visibleChild;

  const _ClassifiedReveal({required this.reveal, required this.visibleChild});

  /// Доля ширины, которую закрывает полоса. На краях — 0, в середине — 1;
  /// полка 0.44…0.56 держит полное покрытие, чтобы смена слоя была скрыта.
  static double _cover(double value) {
    final v = value.clamp(0.0, 1.0);
    final progress = v <= 0.5 ? v / 0.44 : (1 - v) / 0.44;
    return Curves.easeInOutCubic.transform(progress.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: reveal,
      builder: (context, _) {
        final value = reveal.value;
        final showBadge = value >= 0.5;
        final cover = _cover(value);
        return Stack(
          alignment: Alignment.centerLeft,
          children: [
            // Текст растрируется в СВОЁМ слое, прозрачность не перерисовывает
            // глифы. Невидимый слой остаётся ради стабильной ширины.
            Opacity(
              key: const ValueKey('classified_name_fade'),
              opacity: showBadge ? 0.0 : 1.0,
              child: RepaintBoundary(child: visibleChild),
            ),
            Opacity(
              key: const ValueKey('classified_badge_fade'),
              opacity: showBadge ? 1.0 : 0.0,
              child: const RepaintBoundary(
                child: IgnorePointer(child: _ClassifiedBadge()),
              ),
            ),
            if (cover > 0.004)
              Positioned.fill(
                child: IgnorePointer(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      key: const ValueKey('classified_veil'),
                      widthFactor: cover,
                      heightFactor: 1,
                      child: _ClassifiedVeil(
                        base: cs.surfaceContainerHighest,
                        accent: BrandColors.red,
                        outline: cs.outlineVariant,
                        dark: dark,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Полупрозрачная «стеклянная» полоса поверх заголовка. Без `BackdropFilter`
/// и размытия: они пересобирают слой каждый кадр и мигают под анимацией.
/// Тот же вид даёт градиент с тонкой кромкой и световым краем.
class _ClassifiedVeil extends StatelessWidget {
  final Color base;
  final Color accent;
  final Color outline;
  final bool dark;

  const _ClassifiedVeil({
    required this.base,
    required this.accent,
    required this.outline,
    required this.dark,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                base.withValues(alpha: dark ? 0.56 : 0.70),
                accent.withValues(alpha: dark ? 0.18 : 0.13),
                base.withValues(alpha: dark ? 0.62 : 0.76),
              ],
              stops: const [0.0, 0.56, 1.0],
            ),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: outline.withValues(alpha: dark ? 0.44 : 0.58),
              width: 0.7,
            ),
          ),
        ),
        // Световой край ведёт полосу: он чуть ярче подложки и читается
        // движущейся кромкой, а не второй рамкой.
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: 1.2,
            margin: const EdgeInsets.symmetric(vertical: 2.5),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: dark ? 0.40 : 0.30),
              borderRadius: BorderRadius.circular(2),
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
