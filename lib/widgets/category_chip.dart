import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

/// Плашка чуть теплее листа, без глухой заливки. Подпись всегда чернилами
/// темы: от яркости плашки она не зависит и не пропадает на белом.
Color categoryPlate(ColorScheme cs, double amount) {
  final idle = Color.alphaBlend(
    cs.onSurface.withValues(
      alpha: cs.brightness == Brightness.dark ? 0.10 : 0.05,
    ),
    cs.surface,
  );
  final warm = Color.alphaBlend(cs.primary.withValues(alpha: 0.18), idle);
  return Color.lerp(idle, warm, amount.clamp(0.0, 1.0))!;
}

Color categoryInk(ColorScheme cs) => cs.brightness == Brightness.dark
    ? const Color(0xFFF6F2FA)
    : const Color(0xFF1A1422);

/// Чип категории с ПЛАВНОЙ шириной.
///
/// Ширина пилюли ведётся не снаружи: внешний `AnimatedSize` режет таблетку
/// прямоугольником — на глазах «расширяются острые углы», а подпись внутри
/// дёргается. Здесь ширина считается по реальной ширине подписи и анимируется
/// ВНУТРИ пилюли: подпись и ширина едут одним непрерывным движением, а
/// скругление остаётся целым на каждом кадре.
///
/// Из этого же следует, что соседи по ряду (и кнопка «+ Новая категория»)
/// переезжают кадр в кадр, а не прыгают на новое место: их позицию ведёт
/// ширина этого чипа, которая меняется плавно, а не мгновенно.
class CategoryChip extends StatefulWidget {
  const CategoryChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Высота пилюли (по ней же центрируется текст).
  static const double height = 36;

  /// Горизонтальная набивка подписи.
  static const double hPad = 14;

  /// Обводка. Толщина ПОСТОЯННАЯ (у невыбранного она прозрачная): иначе
  /// выбор «жирного» чипа добавлял бы 4 px ширины рывком.
  static const double borderWidth = 2;

  /// Длительность переезда ширины.
  static const Duration widthDuration = Duration(milliseconds: 300);

  @override
  State<CategoryChip> createState() => _CategoryChipState();
}

class _CategoryChipState extends State<CategoryChip> {
  (String, TextStyle, TextDirection, TextScaler)? _metrics;
  double _width = 0;

  /// Ширина подписи, посчитанная тем же движком, что и рисует текст.
  double _measure(BuildContext context, String text, TextStyle style) {
    final metrics = (
      text,
      style,
      Directionality.of(context),
      MediaQuery.textScalerOf(context),
    );
    if (_metrics == metrics) return _width;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final w = painter.width;
    painter.dispose();
    _metrics = metrics;
    return _width = w;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selected = widget.selected;

    final plate = categoryPlate(cs, selected ? 1 : 0);
    final ink = categoryInk(cs);
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    final style = base.copyWith(
      fontSize: base.fontSize ?? 14,
      height: 1.25,
      letterSpacing: 0,
      // Насыщенность ОДНА И ТА ЖЕ у выбранного и обычного чипа. Раньше
      // выбранный был жирнее — и в момент выбора его ширина менялась, а
      // вместе с ней уезжали все соседи по ряду. Переключение читалось как
      // «дёрнулось». Выбор и так виден по заливке и цвету подписи.
      fontWeight: FontWeight.w700,
      color: ink.withValues(alpha: ink.a * .89),
    );

    // Запас только на субпиксель. Лишние 18 px раньше оставались справа
    // от подписи: текст стоял слева, а пилюля была шире букв.
    final target =
        _measure(context, widget.label, style) + CategoryChip.hPad * 2 + 2;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Center(
        child: PressScale(
          pressedScale: 0.96,
          duration: const Duration(milliseconds: 400),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: CategoryChip.widthDuration,
              // Та же кривая, что у ширины: заливка и обводка приезжают
              // синхронно с переездом таблетки, а не раньше/позже неё.
              curve: Curves.easeInOutCubic,
              decoration: ShapeDecoration(
                color: plate,
                shape: StadiumBorder(
                  side: BorderSide(
                    width: CategoryChip.borderWidth,
                    color: selected
                        ? cs.primary.withValues(alpha: 0.72)
                        : ink.withValues(alpha: 0.22),
                  ),
                ),
              ),
              child: ClipRRect(
                // Клип по форме пилюли: пока ширина едет, подпись не
                // вылезает за скруглённые концы.
                borderRadius: BorderRadius.circular(999),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: target),
                  duration: CategoryChip.widthDuration,
                  curve: Curves.easeInOutCubic,
                  builder: (context, w, _) {
                    return SizedBox(
                      width: w,
                      height: CategoryChip.height,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 240),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        // Обе подписи лежат слева и НЕ влияют на размер: ширину
                        // ведёт только Tween выше. Иначе ряд прыгал бы на
                        // ширину более длинной из двух подписей.
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [...previous, ?current],
                        ),
                        transitionBuilder: (child, anim) =>
                            FadeTransition(opacity: anim, child: child),
                        child: Padding(
                          key: ValueKey<String>('chip_label_${widget.label}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: CategoryChip.hPad,
                          ),
                          // Подпись тоже перетекает: цвет и насыщенность
                          // анимируются вместе с заливкой. Раньше стиль
                          // подставлялся готовым, и в момент выбора текст
                          // «щелчком» становился белым и жирным — при
                          // переключении между категориями это и читалось
                          // как рывок.
                          child: AnimatedDefaultTextStyle(
                            duration: CategoryChip.widthDuration,
                            curve: Curves.easeInOutCubic,
                            style: style,
                            child: Align(
                              alignment: Alignment.center,
                              child: TiltLabel(
                                stable: true,
                                child: Text(
                                  widget.label,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.visible,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Пилюля категории в карусели раздела задач.
///
/// Заливка и обводка перетекают ОДНОЙ неявной анимацией
/// ([AnimatedContainer]): подпись не пересобирается кадр в кадр, а тонкая
/// обводка не перерисовывается заново на каждом тике пружины карусели.
/// Раньше здесь стоял `TweenAnimationBuilder` с `Container` внутри — он
/// перестраивал всё поддерево (вместе с текстом) каждый кадр перехода.
///
/// Геометрия и толщина обводки постоянны: выбор меняет только цвет заливки
/// и кромки, поэтому пилюля не меняет ширину и не дёргает соседей.
class CategoryPill extends StatelessWidget {
  const CategoryPill({super.key, required this.label, required this.selected});

  final String label;
  final bool selected;

  /// Длительность перетекания заливки и обводки. Совпадает с ходом пружины
  /// карусели (около 0,46 с на соседний пункт): подсветка приезжает вместе с
  /// таблеткой, а не раньше и не позже неё.
  static const Duration duration = Duration(milliseconds: 430);

  /// Кривая с нулевой скоростью на обоих концах: без рывка на старте и
  /// «щелчка» на финише.
  static const Curve curve = Curves.easeInOutSine;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ink = categoryInk(cs);
    final reduceMotion =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : duration,
      curve: curve,
      // Тот же габарит, что был у прежней связки `Container` + `Padding`:
      // 14 по горизонтали и 9 по вертикали (5 + 4).
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: ShapeDecoration(
        color: categoryPlate(cs, selected ? 1 : 0),
        shape: StadiumBorder(
          side: BorderSide(
            width: 2.4,
            color: Color.lerp(
              ink.withValues(alpha: 0.20),
              cs.primary.withValues(alpha: 0.55),
              selected ? 1 : 0,
            )!,
          ),
        ),
      ),
      child: TiltLabel(
        stable: true,
        doubleSample: true,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.visible,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: ink.withValues(alpha: .82),
            fontSize: 15,
            height: 1.25,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
