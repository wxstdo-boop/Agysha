import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../services/profile_service.dart';
import '../utils/motion_prefs.dart';
import 'press_scale.dart';

/// Фиолетовая капля статуса: объёмная, чуть кривая, справа от последней
/// буквы заголовка и рядом с именем в профиле.
///
/// Слушает [ProfileService]: когда профиль переключает онлайн-статус, капля
/// сама перетекает между фиолетовой и «пустой» (прозрачная середина,
/// тонкое кольцо) — без резкого щелчка цвета. Тап открывает профиль
/// (или переключает статус — задаёт вызывающий): зона нажатия заметно больше
/// самого глифа (см. [tapTarget]), чтобы по нему было удобно попадать пальцем.
class OnlineDot extends StatefulWidget {
  /// Диаметр самого кружка по умолчанию, px. В шапке главного он чуть
  /// крупнее прежнего (9 → 11): маленькая точка терялась рядом с крупным
  /// курсивным заголовком.
  static const double dotSize = 11;

  /// Диаметр зоны тапа, px: сам кружок маленький, но палец должен попадать.
  /// Публичен, чтобы вызывающие могли скомпенсировать «свес» зоны в лэйауте
  /// (она шире глифа — см. шапку профиля).
  static const double tapTarget = 30;

  final VoidCallback onTap;
  final ScrollController? scroll;

  /// Диаметр кружка, px. В шапке он мельче ([dotSize]), у имени — крупнее.
  final double size;

  /// Глубина «вдавливания» под пальцем. Меньше 1 — кружок мягко сжимается.
  final double pressedScale;

  /// Радиус фона, подсвечиваемого при зажатии. По умолчанию круг (равен
  /// половине зоны тапа); у кружка в шапке профиля фон квадратный — там
  /// задаётся скруглённый прямоугольник, чтобы подсветка не читалась углом.
  final double pressedBorderRadius;

  /// Длительность перетекания «фиолетовая ↔ пустая» и вдавливания. Долгая по
  /// умолчанию: смена статуса читается как «дыхание», а не как мигание.
  final Duration duration;

  const OnlineDot({
    super.key,
    required this.onTap,
    this.scroll,
    this.size = dotSize,
    this.pressedScale = 0.78,
    this.pressedBorderRadius = tapTarget / 2,
    this.duration = const Duration(milliseconds: 640),
  });

  @override
  State<OnlineDot> createState() => _OnlineDotState();
}

class _OnlineDotState extends State<OnlineDot> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: ProfileService(),
      builder: (context, _) {
        final online = ProfileService().online;
        // При «убрать анимации» кружок переключается мгновенно: плавное
        // перетекание цвета — как раз тот декоративный эффект, который
        // выключает тумблер.
        final reduce =
            MotionPrefs.shouldReduceMotion ||
            MediaQuery.disableAnimationsOf(context);
        final duration = reduce ? Duration.zero : widget.duration;
        return PressScale(
          pressedScale: widget.pressedScale,
          duration: duration,
          child: Semantics(
            button: true,
            label: online ? 'Online' : 'Offline',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Haptics.light();
                widget.onTap();
              },
              onTapDown: (_) => _setPressed(true),
              onTapUp: (_) => _setPressed(false),
              onTapCancel: () => _setPressed(false),
              child: SizedBox(
                width: OnlineDot.tapTarget,
                height: OnlineDot.tapTarget,
                // Фон тапа — со скруглением, а не квадрат: под пальцем он
                // мягко подсвечивается в тон кружка и так же мягко гаснет.
                child: AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeInOutCubic,
                  decoration: BoxDecoration(
                    color: _pressed
                        ? const Color(0x2E8B5CFF)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(
                      widget.pressedBorderRadius,
                    ),
                  ),
                  child: Center(
                    // Пустой кружок чуть меньше налитого: смена статуса видна
                    // и по размеру, и по цвету — но мягко, вместе с цветом.
                    child: AnimatedScale(
                      scale: online ? 1.0 : 0.82,
                      duration: duration,
                      curve: Curves.easeInOutCubic,
                      child: RepaintBoundary(
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(end: online ? 1 : 0),
                          duration: duration,
                          curve: Curves.easeInOutSine,
                          builder: (_, fill, _) => CustomPaint(
                            size: Size.square(widget.size),
                            painter: _StatusDrop(
                              fill,
                              theme.colorScheme.outline,
                              reduce ? null : widget.scroll,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Smooth, repeatable scroll-driven deformation. At every boundary the
/// shape is round and the derivative is zero, so direction changes do not
/// leave a visible seam. No idle animation or ticker is needed.
double statusDropFlow(double offset) {
  final phase = (offset.abs() % 148) / 148;
  final wave = math.sin(math.pi * phase);
  return wave * wave;
}

class _StatusDrop extends CustomPainter {
  _StatusDrop(this.fill, this.outline, this.scroll) : super(repaint: scroll);
  final double fill;
  final Color outline;
  final ScrollController? scroll;

  @override
  void paint(Canvas canvas, Size size) {
    final controller = scroll;
    final y = controller != null && controller.positions.length == 1
        ? controller.offset
        : 0.0;
    // A round bead stretches into a lopsided neck, then gathers again.
    final flow = statusDropFlow(y) * fill;
    final r = size.width / 2;
    canvas.translate(r, r);
    final width = r * (1.08 - .12 * flow);
    final end = r * (1.22 + 1.35 * flow);
    final neck = width * (.62 - .28 * flow);
    final lobe = width * (.22 + .18 * flow);
    final silhouette = Path()
      ..moveTo(0, -r * 1.05)
      ..cubicTo(
        width * .72,
        -r * 1.08,
        width * 1.05,
        -r * .35,
        width * .92,
        lobe * .15,
      )
      ..cubicTo(width * 1.28, r * .15, width * .95, r * .72, neck, end)
      ..cubicTo(
        -neck * .72,
        end * 1.04,
        -width * 1.12,
        r * .55,
        -width * .95,
        0,
      )
      ..cubicTo(
        -width * .9,
        -r * .62,
        -width * .48,
        -r * 1.02,
        0,
        -r * 1.05,
      )
      ..close();
    // Flip geometry, not the highlight. At zero offset the same round bead
    // must keep its light on the upper-left when the scroll reverses.
    final drop = y > 0
        ? silhouette.transform(Matrix4.diagonal3Values(1, -1, 1).storage)
        : silhouette;
    if (fill > 0) {
      final glow = RadialGradient(
        center: const Alignment(-.36, -.48),
        radius: .84,
        colors: [
          Colors.white.withValues(alpha: .48 * fill),
          const Color(0xFFE9D5FF).withValues(alpha: .36 * fill),
          const Color(0xFFA855F7).withValues(alpha: .32 * fill),
          const Color(0xFF4C1D95).withValues(alpha: .22 * fill),
        ],
        stops: const [0, .19, .64, 1],
      );
      canvas.drawPath(
        drop,
        Paint()
          ..shader = glow.createShader(Rect.fromLTRB(
            -width, y > 0 ? -end : -r, width, y > 0 ? r : end,
          )),
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(-r * 0.18, -r * 0.32),
          width: r * 0.72,
          height: r * 0.36,
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.28 * fill),
      );
    }
    canvas.drawPath(
      drop,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = Color.lerp(
          outline.withValues(alpha: .38),
          const Color(0x806D28D9),
          fill,
        )!,
    );
  }

  @override
  bool shouldRepaint(_StatusDrop old) =>
      old.fill != fill || old.outline != outline || old.scroll != scroll;
}
