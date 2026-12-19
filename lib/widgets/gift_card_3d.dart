import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/physics.dart';

import '../l10n/translations.dart';
import '../models/profile_gift.dart';
import '../services/haptics.dart';
import '../services/profile_service.dart';
import '../utils/design_tokens.dart';
import '../utils/motion_prefs.dart';
import '../utils/spring_math.dart';
import '../utils/app_sheet_style.dart';
import 'press_scale.dart';

/// Интерактивная 3D-карточка коллекционного NFT-артефакта в стиле Cyberpunk / Telegram Gifts.
///
/// Особенности:
/// - Тактильный 3D-наклон всей карточки вместе с подписями
/// - Кроваво-голографический перелив (specular blood-holo foil shine)
/// - Четкое разделение серийного номера и кровавой звездочки талисмана (без наездов)
/// - Плавное открытие детального окна с отдачей кнопок при нажатии
class GiftCard3D extends StatefulWidget {
  /// Ширина карточки по умолчанию: по ней полоса артефактов задаёт
  /// itemExtent и строит только видимые карточки.
  static const double defaultWidth = 160;

  final ProfileGift gift;
  final double width;
  final double height;
  final VoidCallback? onFavoriteToggled;

  /// Наклон можно погасить снаружи: пока полоса артефактов листается,
  /// каждая карточка иначе ловит палец и качаетcя вместе с прокруткой —
  /// отсюда и бралось дёрганье у краёв.
  final bool tiltEnabled;

  const GiftCard3D({
    super.key,
    required this.gift,
    this.width = defaultWidth,
    this.height = 210,
    this.onFavoriteToggled,
    this.tiltEnabled = true,
  });

  @override
  State<GiftCard3D> createState() => _GiftCard3DState();
}

class _GiftCard3DState extends State<GiftCard3D> with TickerProviderStateMixin {
  Offset _tiltVelocity = Offset.zero;

  Offset _tilt = Offset.zero;
  late final AnimationController _pressController;
  final ValueNotifier<Offset> _tiltNotifier = ValueNotifier<Offset>(
    Offset.zero,
  );

  /// Куда карточка хочет наклониться прямо сейчас. Сам [_tilt] догоняет цель
  /// ПОКАДРОВО, с критическим демпфированием: раньше смешивание шло только
  /// в событиях пальца, и при неравномерном потоке событий (120 Гц, прерывания)
  /// карточка шла рывками.
  Offset _targetTilt = Offset.zero;
  late final Ticker _tiltTicker;
  Duration _lastTiltTick = Duration.zero;

  /// Куда палец лёг на карточку. Наклон считается ещё и от смещения
  /// относительно этой точки: раньше он зависел только от положения
  /// пальца, и нажатие ровно по центру не давало отдачи вовсе.
  Offset? _downPos;
  int? _activePointer;

  @override
  void initState() {
    super.initState();
    _pressController = AnimationController.unbounded(vsync: this);
    _tiltTicker = createTicker(_onTiltTick);
  }

  @override
  void didUpdateWidget(covariant GiftCard3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tiltEnabled && !widget.tiltEnabled) _flattenNow();
  }

  @override
  void dispose() {
    _tiltTicker.dispose();
    _tiltNotifier.dispose();
    _pressController.dispose();
    super.dispose();
  }

  /// Наклон = положение пальца на карточке + «потяг» за пальцем.
  ///
  /// Второе слагаемое и есть та приятная отдача: карточка откликается на
  /// сдвиг в сторону, даже если палец лежит на самой середине.
  void _updateTiltFromPos(Offset localPosition) {
    if (!widget.tiltEnabled ||
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final rawDx = (localPosition.dx / widget.width - 0.5) * 2.0;
    final rawDy = (localPosition.dy / widget.height - 0.5) * 2.0;
    final start = _downPos;
    final dragDx = start == null
        ? 0.0
        : (localPosition.dx - start.dx) / widget.width * 2.0;
    final dragDy = start == null
        ? 0.0
        : (localPosition.dy - start.dy) / widget.height * 2.0;
    _targetTilt = cushionTilt(
      Offset(rawDx * .84 + dragDx * .58, rawDy * .84 + dragDy * .58),
    );
    _followTilt();
  }

  void _followTilt() {
    if (!_tiltTicker.isActive) {
      _lastTiltTick = Duration.zero;
      _tiltTicker.start();
    }
  }

  // Keep the current velocity on release and on a second press mid-rebound.
  void _onTiltTick(Duration elapsed) {
    final dt = ((elapsed - _lastTiltTick).inMicroseconds / 1000000.0).clamp(
      0.0,
      0.05,
    );
    _lastTiltTick = elapsed;
    final omega = _downPos == null ? 15.0 : 16.0;
    final x = criticallyDampedStep(
      value: _tilt.dx,
      velocity: _tiltVelocity.dx,
      target: _targetTilt.dx,
      omega: omega,
      dt: dt,
    );
    final y = criticallyDampedStep(
      value: _tilt.dy,
      velocity: _tiltVelocity.dy,
      target: _targetTilt.dy,
      omega: omega,
      dt: dt,
    );
    _tiltVelocity = Offset(x.velocity, y.velocity);
    final next = Offset(x.value, y.value);
    if ((next - _targetTilt).distance < 0.001 &&
        _tiltVelocity.distance < 0.015) {
      _tiltVelocity = Offset.zero;
      _setTilt(_targetTilt);
      _tiltTicker.stop();
      return;
    }
    _setTilt(next);
  }

  void _setTilt(Offset value) {
    if (value == _tilt) return;
    _tilt = value;
    _tiltNotifier.value = value;
  }

  /// Мгновенно поставить карточку ровно (без анимации возврата).
  void _flattenNow() {
    _pressController.value = 0;
    _tiltVelocity = Offset.zero;
    _downPos = null;
    _activePointer = null;
    _tiltTicker.stop();
    _lastTiltTick = Duration.zero;
    _targetTilt = Offset.zero;
    if (_tilt == Offset.zero) return;
    _tilt = Offset.zero;
    _tiltNotifier.value = Offset.zero;
  }

  // A soft landing on press and one small rebound on release. Preserve
  // velocity when another finger press catches the card mid-return.
  void _springPress(bool down) {
    final spring = SpringDescription.withDampingRatio(
      mass: 1,
      stiffness: down ? 480 : 285,
      ratio: down ? 0.82 : 0.69,
    );
    _pressController.animateWith(
      SpringSimulation(
        spring,
        _pressController.value,
        down ? 1 : 0,
        _pressController.velocity,
        snapToEnd: true,
      ),
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    PressScale.claimContact(context, event.pointer);
    if (_activePointer != null ||
        !widget.tiltEnabled ||
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _activePointer = event.pointer;
    _springPress(true);
    _downPos = event.localPosition;
    _updateTiltFromPos(event.localPosition);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer) return;
    // Наклон ведём и во время листания: карточка тянется за пальцем, как
    // раньше. Отменять его по горизонтальному сдвигу нельзя — обычное
    // нажатие с дрожью пальца гасило наклон, и выходило «не крутится».
    _updateTiltFromPos(event.localPosition);
  }

  void _onPointerUp(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    if (_pressController.value != 0 || _pressController.isAnimating) {
      _springPress(false);
    }
    _downPos = null;
    _targetTilt = Offset.zero;
    if (_tilt != Offset.zero || _tiltVelocity != Offset.zero) _followTilt();
  }

  /// Перелив подложки: сам следит за наклоном, поэтому живёт внутри
  /// карточки и не тянет за собой перестройку содержимого на каждый кадр.
  Widget _foilLayer() {
    return ListenableBuilder(
      listenable: _tiltNotifier,
      builder: (context, _) {
        final tilt = _tilt;
        // Плотность перелива едет ВМЕСТЕ с наклоном, без переключения
        // «стоит/наклонена»: раньше на отпускании альфы прыгали разом, и
        // фон карточки мигал. Теперь это непрерывная величина 0…1.
        final lift = (tilt.dx.abs() + tilt.dy.abs()).clamp(0.0, 1.0);
        return CustomPaint(
          painter: _HoloFoilPainter(
            tilt: tilt,
            glow: lift,
            rarityColor: widget.gift.isFavorite
                ? BrandColors.red
                : widget.gift.rarity.color,
          ),
        );
      },
    );
  }

  void _openDetails(BuildContext context) {
    showGiftDetailsSheet(context, widget.gift, widget.onFavoriteToggled);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final rarity = widget.gift.rarity;

    final radius = BorderRadius.circular(Radii.lg);
    final reduceMotion =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final cardContent = AnimatedBuilder(
      animation: Listenable.merge([_tiltNotifier, _pressController]),
      builder: (context, child) {
        final transform = Matrix4.identity();
        if (!reduceMotion) {
          final press = _pressController.value;
          final depth = 1 - .085 * press;
          final tilt = _tilt;
          // Pressing the centre dips the top edge. A drag smoothly replaces
          // this dip with the tilt and stretch towards the contact point.
          final dip = .16 * press * math.exp(-4 * tilt.distanceSquared);
          applyBubbleTilt(
            transform,
            -tilt.dy * .34 - dip,
            tilt.dx * .36,
            tilt,
            .018 * press,
            roll: .19,
            relief: 11,
          );
          transform.scaleByDouble(depth, depth, 1, 1);
        }
        return Transform(
          key: const ValueKey('gift_tilt_transform'),
          filterQuality: tiltFilter(transform),
          transform: transform,
          alignment: Alignment.center,
          transformHitTests: false,
          child: child,
        );
      },
      child: AnimatedContainer(
        width: widget.width,
        height: widget.height,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeInOutCubic,
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [const Color(0xFF141420), const Color(0xFF0A0A12)]
                : [Colors.white, const Color(0xFFF0F4F8)],
          ),
          border: Border.all(
            color: widget.gift.isFavorite
                ? BrandColors.red.withValues(alpha: 0.85)
                : rarity.color.withValues(alpha: dark ? 0.60 : 0.45),
            width: widget.gift.isFavorite ? 1.8 : 1.3,
          ),
          boxShadow: [
            BoxShadow(
              color: widget.gift.isFavorite
                  ? BrandColors.red.withValues(alpha: dark ? 0.40 : 0.26)
                  : rarity.color.withValues(alpha: dark ? 0.25 : 0.16),
              blurRadius: widget.gift.isFavorite ? 14 : 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(borderRadius: radius, child: _foilLayer()),
            Align(
              alignment: const Alignment(0, -0.14),
              child: ValueListenableBuilder<Offset>(
                valueListenable: _tiltNotifier,
                builder: (_, tilt, emblem) => Transform.translate(
                  offset: reduceMotion ? Offset.zero : tilt * 8,
                  transformHitTests: false,
                  child: emblem,
                ),
                child: ArtifactEmblem(
                  giftId: widget.gift.id,
                  icon: widget.gift.icon,
                  color: rarity.color,
                  isFavorite: widget.gift.isFavorite,
                  size: 68,
                  tilt: reduceMotion ? null : _tiltNotifier,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Spacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Верхний ряд: Редкость и Серийник (плюс звездочка без наезда)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: rarity.color.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(Radii.xs),
                            border: Border.all(
                              color: rarity.color.withValues(alpha: 0.45),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            rarity.labelRu.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: rarity.color,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      // Номер и кровавая звездочка рядом
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.gift.isFavorite) ...[
                            const Icon(
                              Icons.star_rounded,
                              size: 14,
                              color: BrandColors.red,
                            ),
                            const SizedBox(width: 2),
                          ],
                          Text(
                            '#${widget.gift.serialNumber.toString().padLeft(4, '0')}',
                            style: TextStyle(
                              fontSize: 10,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              color: widget.gift.isFavorite
                                  ? BrandColors.red
                                  : theme.colorScheme.onSurface.withValues(
                                      alpha: 0.60,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const Spacer(),
                  // Название артефакта
                  Text(
                    Translations.t(
                      'giftTitle_${widget.gift.id}',
                      context,
                      widget.gift.title,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // Бафф/эффект
                  Text(
                    Translations.t(
                      'giftBuff_${widget.gift.id}',
                      context,
                      widget.gift.buffText,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: widget.gift.isFavorite
                          ? BrandColors.red
                          : theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerUp,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openDetails(context),
        child: cardContent,
      ),
    );
  }
}

/// Роскошная многослойная 3D-эмблема NFT артефакта с драгоценным сиянием и острым векторным кристаллом
class ArtifactEmblem extends StatelessWidget {
  final String giftId;
  final IconData icon;
  final Color color;
  final bool isFavorite;
  final double size;
  final Color? activeColorOverride;
  final ValueNotifier<Offset>? tilt;

  const ArtifactEmblem({
    super.key,
    this.giftId = '',
    required this.icon,
    required this.color,
    required this.isFavorite,
    required this.size,
    this.activeColorOverride,
    this.tilt,
  });

  // Keep the frame on the card. Only the raised central relief rotates
  // a little farther, following the same spring with no delayed ticker.
  Widget _raisedMark(Widget mark) {
    final motion = tilt;
    if (motion == null) return mark;
    return ValueListenableBuilder<Offset>(
      valueListenable: motion,
      child: mark,
      builder: (_, angle, child) {
        final pose = Matrix4.identity();
        if (angle != Offset.zero) {
          pose
            ..setEntry(3, 2, .002)
            ..rotateY(angle.dx * .20)
            ..rotateX(-angle.dy * .20);
        }
        return Transform(
          key: const ValueKey('gift_raised_mark'),
          alignment: Alignment.center,
          transformHitTests: false,
          transform: pose,
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final targetColor =
        activeColorOverride ?? (isFavorite ? BrandColors.red : color);

    return TweenAnimationBuilder<Color?>(
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeInOutCubic,
      tween: ColorTween(end: targetColor),
      builder: (context, animColor, _) {
        final activeColor = animColor ?? targetColor;
        return SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Внешняя радиальная неоновая аура
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      activeColor.withValues(alpha: 0.38),
                      activeColor.withValues(alpha: 0.10),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
              // Своя оправа у каждой серии: форма читается раньше цвета.
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: ArtifactFramePainter(
                      giftId: giftId,
                      color: activeColor,
                    ),
                  ),
                ),
              ),
              // Камень-медальон: свет сверху-слева, цветное тело, тёмная
              // оправа снизу. Радиальный градиент даёт объём без размытий.
              Container(
                width: size * 0.74,
                height: size * 0.74,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-0.34, -0.40),
                    radius: 0.98,
                    colors: [
                      Colors.white.withValues(alpha: 0.26),
                      activeColor.withValues(alpha: 0.30),
                      const Color(0xFF0B0D17),
                    ],
                    stops: const [0.0, 0.46, 1.0],
                  ),
                  border: Border.all(
                    color: activeColor.withValues(alpha: 0.78),
                    width: 1.25,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: activeColor.withValues(alpha: 0.34),
                      blurRadius: 10,
                      spreadRadius: -2,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
              // Металлический кант, верхний блик и нижний отсвет: один дешёвый
              // painter вместо десятка вложенных контейнеров.
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _EmblemBevelPainter(color: activeColor),
                  ),
                ),
              ),
              // Острый геометрический векторный артефакт
              _raisedMark(
                SizedBox(
                  width: size * 0.60,
                  height: size * 0.60,
                  child: CustomPaint(
                    painter: SharpArtifactPainter(
                      giftId: giftId,
                      color: activeColor,
                      isFavorite: isFavorite,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: const _MatteMedallion()),
                ),
              ),
              // Искра на верхней кромке — читается даже на 25–30 px.
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _EmblemSparklePainter(color: activeColor),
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

// Two reusable batches of tiny fibres. No texture generation during tilt.
class _MatteMedallion extends CustomPainter {
  const _MatteMedallion();
  static final _grain = List.generate(2, (layer) {
    final random = math.Random(41 + layer);
    final points = Float32List(4 * 950);
    for (var i = 0; i < points.length; i += 4) {
      final r = 34 * math.sqrt(random.nextDouble());
      final angle = 2 * math.pi * random.nextDouble();
      final x = 50 + r * math.cos(angle);
      final y = 50 + r * math.sin(angle);
      final fibre = .6 + .6 * math.sin(y * .25) + random.nextDouble() - .5;
      final length = .5 + 1.8 * random.nextDouble();
      points[i] = x;
      points[i + 1] = y;
      points[i + 2] = x + length * math.cos(fibre);
      points[i + 3] = y + length * math.sin(fibre);
    }
    return points;
  });
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final paint = Paint()
      ..strokeWidth = .82
      ..strokeCap = StrokeCap.round;
    canvas.drawRawPoints(
      ui.PointMode.lines,
      _grain[0],
      paint..color = const Color(0x35030A19),
    );
    canvas.drawRawPoints(
      ui.PointMode.lines,
      _grain[1],
      paint..color = const Color(0x2BFFFBF4),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MatteMedallion oldDelegate) => false;
}

/// Тонкий металлический кант медальона: разнотонное кольцо, блик сверху-слева
/// и цветной отсвет снизу. Всё — линии и дуги, без `MaskFilter` и `saveLayer`.
class _EmblemBevelPainter extends CustomPainter {
  final Color color;

  const _EmblemBevelPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;

    final ringRect = Rect.fromCircle(center: c, radius: r * 0.70);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.7, r * 0.035)
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: [
          Colors.white.withValues(alpha: 0.42),
          color.withValues(alpha: 0.50),
          Colors.white.withValues(alpha: 0.10),
          color.withValues(alpha: 0.62),
          Colors.white.withValues(alpha: 0.42),
        ],
        stops: const [0.0, 0.28, 0.55, 0.78, 1.0],
      ).createShader(ringRect);
    canvas.drawCircle(c, r * 0.70, ring);

    final highlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(0.8, r * 0.030)
      ..color = Colors.white.withValues(alpha: 0.58);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.57),
      math.pi * 1.06,
      math.pi * 0.38,
      false,
      highlight,
    );

    final lower = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(0.8, r * 0.030)
      ..color = color.withValues(alpha: 0.52);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.57),
      math.pi * 0.10,
      math.pi * 0.30,
      false,
      lower,
    );
  }

  @override
  bool shouldRepaint(covariant _EmblemBevelPainter old) => old.color != color;
}

/// Четырёхлучевая искра на верхней кромке медальона.
class _EmblemSparklePainter extends CustomPainter {
  final Color color;

  const _EmblemSparklePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final at = c + Offset(r * 0.27, -r * 0.31);
    final s = math.max(1.2, r * 0.095);
    final star = Path()
      ..moveTo(at.dx, at.dy - s)
      ..quadraticBezierTo(at.dx + s * 0.18, at.dy - s * 0.18, at.dx + s, at.dy)
      ..quadraticBezierTo(at.dx + s * 0.18, at.dy + s * 0.18, at.dx, at.dy + s)
      ..quadraticBezierTo(at.dx - s * 0.18, at.dy + s * 0.18, at.dx - s, at.dy)
      ..quadraticBezierTo(at.dx - s * 0.18, at.dy - s * 0.18, at.dx, at.dy - s)
      ..close();
    canvas.drawPath(
      star,
      Paint()..color = Colors.white.withValues(alpha: 0.88),
    );
    canvas.drawCircle(
      at,
      s * 0.20,
      Paint()..color = color.withValues(alpha: 0.90),
    );
  }

  @override
  bool shouldRepaint(covariant _EmblemSparklePainter old) => old.color != color;
}

/// Оправа вокруг эмблемы артефакта. У каждой серии своя форма: шестигранный
/// безель с часовыми насечками, лепестки сакуры, спицы лотоса, лавровый венец,
/// орбита с узлами и гранёный клинок самурая. Без этого все шесть значков
/// читались как один круг в разных цветах.
class ArtifactFramePainter extends CustomPainter {
  final String giftId;
  final Color color;

  const ArtifactFramePainter({required this.giftId, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(size.width, size.height) / 2;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, r * 0.075)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color.withValues(alpha: 0.88);
    final soft = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.7, r * 0.040)
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.38);
    final glint = Paint()..color = Colors.white.withValues(alpha: 0.9);

    switch (giftId) {
      case 'chrono_crystal':
        final hex = Path();
        for (var i = 0; i < 6; i++) {
          final a = -math.pi / 2 + i * math.pi / 3;
          final p = Offset(
            cx + math.cos(a) * r * 0.97,
            cy + math.sin(a) * r * 0.97,
          );
          i == 0 ? hex.moveTo(p.dx, p.dy) : hex.lineTo(p.dx, p.dy);
        }
        hex.close();
        canvas.drawPath(hex, line);
        // Двенадцать насечек как у безеля часов: серия про время.
        for (var i = 0; i < 12; i++) {
          final a = -math.pi / 2 + i * math.pi / 6;
          final inner = i % 3 == 0 ? r * 0.74 : r * 0.80;
          canvas.drawLine(
            Offset(cx + math.cos(a) * inner, cy + math.sin(a) * inner),
            Offset(cx + math.cos(a) * r * 0.88, cy + math.sin(a) * r * 0.88),
            soft,
          );
        }
        break;
      case 'cyber_sakura':
        // Пять лепестков: тонкие эллипсы, повёрнутые вокруг центра.
        for (var i = 0; i < 5; i++) {
          final a = -math.pi / 2 + i * 2 * math.pi / 5;
          canvas.save();
          canvas.translate(
            cx + math.cos(a) * r * 0.74,
            cy + math.sin(a) * r * 0.74,
          );
          canvas.rotate(a + math.pi / 2);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: r * 0.36,
              height: r * 0.62,
            ),
            line,
          );
          canvas.restore();
        }
        canvas.drawCircle(Offset(cx, cy), r * 0.97, soft);
        break;
      case 'neon_lotus':
        for (var i = 0; i < 8; i++) {
          final a = -math.pi / 2 + i * math.pi / 4;
          canvas.drawLine(
            Offset(cx + math.cos(a) * r * 0.80, cy + math.sin(a) * r * 0.80),
            Offset(cx + math.cos(a) * r * 0.99, cy + math.sin(a) * r * 0.99),
            line,
          );
        }
        canvas.drawCircle(Offset(cx, cy), r * 0.80, soft);
        break;
      case 'golden_bell':
        // Лавровый венец: две дуги расходятся от низа к вершине.
        canvas.drawArc(
          Rect.fromCircle(center: Offset(cx, cy), radius: r * 0.90),
          math.pi * 0.62,
          math.pi * 0.62,
          false,
          line,
        );
        canvas.drawArc(
          Rect.fromCircle(center: Offset(cx, cy), radius: r * 0.90),
          math.pi * 1.76,
          math.pi * 0.62,
          false,
          line,
        );
        for (var i = 0; i < 3; i++) {
          final x = cx + (i - 1) * r * 0.34;
          final y = cy - r * 0.86 + (i == 1 ? -r * 0.06 : 0);
          final gem = Path()
            ..moveTo(x, y - r * 0.10)
            ..lineTo(x + r * 0.09, y)
            ..lineTo(x, y + r * 0.10)
            ..lineTo(x - r * 0.09, y)
            ..close();
          canvas.drawPath(gem, line);
        }
        break;
      case 'ada_neural_shard':
        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(-0.38);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: r * 1.96,
            height: r * 0.94,
          ),
          line,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: r * 1.96,
            height: r * 0.94,
          ),
          soft,
        );
        for (var i = 0; i < 3; i++) {
          final a = i * 2 * math.pi / 3;
          canvas.drawCircle(
            Offset(math.cos(a) * r * 0.97, math.sin(a) * r * 0.47),
            r * 0.085,
            glint,
          );
        }
        canvas.restore();
        break;
      case 'samurai_visor':
        final oct = Path();
        for (var i = 0; i < 8; i++) {
          final a = -math.pi / 2 + math.pi / 8 + i * math.pi / 4;
          final p = Offset(
            cx + math.cos(a) * r * 0.97,
            cy + math.sin(a) * r * 0.97,
          );
          i == 0 ? oct.moveTo(p.dx, p.dy) : oct.lineTo(p.dx, p.dy);
        }
        oct.close();
        canvas.drawPath(oct, line);
        // Два косых удара клинка по нижним граням.
        canvas.drawLine(
          Offset(cx - r * 0.62, cy + r * 0.66),
          Offset(cx - r * 0.18, cy + r * 0.90),
          soft,
        );
        canvas.drawLine(
          Offset(cx + r * 0.18, cy + r * 0.90),
          Offset(cx + r * 0.62, cy + r * 0.66),
          soft,
        );
        break;
      default:
        canvas.drawCircle(Offset(cx, cy), r * 0.95, soft);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant ArtifactFramePainter oldDelegate) =>
      oldDelegate.giftId != giftId || oldDelegate.color != color;
}

/// Острые, высокодетализированные геометрические векторные значки NFT артефактов
class SharpArtifactPainter extends CustomPainter {
  final String giftId;
  final Color color;
  final bool isFavorite;

  const SharpArtifactPainter({
    required this.giftId,
    required this.color,
    required this.isFavorite,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;
    final r = math.min(w, h) / 2;

    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.miter;

    switch (giftId) {
      case 'chrono_crystal':
        _drawChronoCrystal(canvas, cx, cy, r, fill, stroke);
        break;
      case 'cyber_sakura':
        _drawCyberSakura(canvas, cx, cy, r, fill, stroke);
        break;
      case 'neon_lotus':
        _drawNeonLotus(canvas, cx, cy, r, fill, stroke);
        break;
      case 'golden_bell':
        _drawGoldenBell(canvas, cx, cy, r, fill, stroke);
        break;
      case 'ada_neural_shard':
        _drawAdaNeuralShard(canvas, cx, cy, r, fill, stroke);
        break;
      case 'samurai_visor':
        _drawSamuraiVisor(canvas, cx, cy, r, fill, stroke);
        break;
      default:
        _drawDefaultSharpCrystal(canvas, cx, cy, r, fill, stroke);
        break;
    }
  }

  void _drawChronoCrystal(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    Paint fill,
    Paint stroke,
  ) {
    // Внешняя кристаллическая аура
    final glow = Paint()
      ..color = color.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawCircle(Offset(cx, cy), r * 0.80, glow);

    final top = Offset(cx, cy - r * 0.98);
    final bot = Offset(cx, cy + r * 0.98);
    final left = Offset(cx - r * 0.82, cy - r * 0.20);
    final right = Offset(cx + r * 0.82, cy - r * 0.20);
    final tLeft = Offset(cx - r * 0.44, cy - r * 0.55);
    final tRight = Offset(cx + r * 0.44, cy - r * 0.55);
    final mLeft = Offset(cx - r * 0.36, cy + r * 0.24);
    final mRight = Offset(cx + r * 0.36, cy + r * 0.24);

    // Верхние фасеты (чистый неон + прозрачные кристаллы)
    final tablePath = Path()
      ..moveTo(tLeft.dx, tLeft.dy)
      ..lineTo(tRight.dx, tRight.dy)
      ..lineTo(top.dx, top.dy)
      ..close();
    fill.color = color.withValues(alpha: 0.92);
    canvas.drawPath(tablePath, fill);

    final fLt = Path()
      ..moveTo(top.dx, top.dy)
      ..lineTo(tLeft.dx, tLeft.dy)
      ..lineTo(left.dx, left.dy)
      ..close();
    fill.color = color.withValues(alpha: 0.38);
    canvas.drawPath(fLt, fill);

    final fRt = Path()
      ..moveTo(top.dx, top.dy)
      ..lineTo(tRight.dx, tRight.dy)
      ..lineTo(right.dx, right.dy)
      ..close();
    fill.color = color.withValues(alpha: 0.80);
    canvas.drawPath(fRt, fill);

    // Центральное плато с белым спекулярным отблеском
    final fCenter = Path()
      ..moveTo(tLeft.dx, tLeft.dy)
      ..lineTo(tRight.dx, tRight.dy)
      ..lineTo(mRight.dx, mRight.dy)
      ..lineTo(mLeft.dx, mLeft.dy)
      ..close();
    fill.color = Colors.white.withValues(alpha: 0.65);
    canvas.drawPath(fCenter, fill);

    // Боковые фасеты
    final fCl = Path()
      ..moveTo(tLeft.dx, tLeft.dy)
      ..lineTo(left.dx, left.dy)
      ..lineTo(mLeft.dx, mLeft.dy)
      ..close();
    fill.color = color.withValues(alpha: 0.28);
    canvas.drawPath(fCl, fill);

    final fCr = Path()
      ..moveTo(tRight.dx, tRight.dy)
      ..lineTo(right.dx, right.dy)
      ..lineTo(mRight.dx, mRight.dy)
      ..close();
    fill.color = color.withValues(alpha: 0.70);
    canvas.drawPath(fCr, fill);

    // Нижние кинжальные грани
    final fBc = Path()
      ..moveTo(mLeft.dx, mLeft.dy)
      ..lineTo(mRight.dx, mRight.dy)
      ..lineTo(bot.dx, bot.dy)
      ..close();
    fill.color = color.withValues(alpha: 0.95);
    canvas.drawPath(fBc, fill);

    final fBl = Path()
      ..moveTo(left.dx, left.dy)
      ..lineTo(mLeft.dx, mLeft.dy)
      ..lineTo(bot.dx, bot.dy)
      ..close();
    fill.color = color.withValues(alpha: 0.22);
    canvas.drawPath(fBl, fill);

    final fBr = Path()
      ..moveTo(right.dx, right.dy)
      ..lineTo(mRight.dx, mRight.dy)
      ..lineTo(bot.dx, bot.dy)
      ..close();
    fill.color = color.withValues(alpha: 0.75);
    canvas.drawPath(fBr, fill);

    // Брутальная центральная темпоральная трещина (кровавый лазерный разлом)
    final rift = Path()
      ..moveTo(cx, cy - r * 0.75)
      ..lineTo(cx + r * 0.12, cy - r * 0.28)
      ..lineTo(cx - r * 0.10, cy + r * 0.15)
      ..lineTo(cx + r * 0.08, cy + r * 0.55)
      ..lineTo(cx, cy + r * 0.90);
    stroke.color = Colors.white;
    stroke.strokeWidth = 1.8;
    canvas.drawPath(rift, stroke);

    // Острый контур и кристаллическая сетка
    stroke.color = Colors.white.withValues(alpha: 0.95);
    stroke.strokeWidth = 1.5;
    final outline = Path()
      ..moveTo(top.dx, top.dy)
      ..lineTo(right.dx, right.dy)
      ..lineTo(bot.dx, bot.dy)
      ..lineTo(left.dx, left.dy)
      ..close();
    canvas.drawPath(outline, stroke);

    stroke.color = color.withValues(alpha: 0.85);
    stroke.strokeWidth = 1.2;
    canvas.drawLine(tLeft, tRight, stroke);
    canvas.drawLine(mLeft, mRight, stroke);
    canvas.drawLine(tLeft, mLeft, stroke);
    canvas.drawLine(tRight, mRight, stroke);
    canvas.drawLine(tLeft, left, stroke);
    canvas.drawLine(tRight, right, stroke);
    canvas.drawLine(mLeft, bot, stroke);
    canvas.drawLine(mRight, bot, stroke);
  }

  void _drawCyberSakura(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    Paint fill,
    Paint stroke,
  ) {
    const n = 5;
    // Брутальные лезвия-сюрикены в форме сакуры
    for (int i = 0; i < n; i++) {
      final angle = -math.pi / 2 + i * (2 * math.pi / n);
      final tip = Offset(
        cx + math.cos(angle) * r * 0.95,
        cy + math.sin(angle) * r * 0.95,
      );
      final wLeft = Offset(
        cx + math.cos(angle - 0.35) * r * 0.52,
        cy + math.sin(angle - 0.35) * r * 0.52,
      );
      final wRight = Offset(
        cx + math.cos(angle + 0.35) * r * 0.52,
        cy + math.sin(angle + 0.35) * r * 0.52,
      );
      final base = Offset(
        cx + math.cos(angle) * r * 0.18,
        cy + math.sin(angle) * r * 0.18,
      );

      final petal = Path()
        ..moveTo(base.dx, base.dy)
        ..lineTo(wLeft.dx, wLeft.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(wRight.dx, wRight.dy)
        ..close();
      fill.color = color.withValues(alpha: 0.70 + 0.22 * math.sin(i * 1.5));
      canvas.drawPath(petal, fill);

      // Неоновый лазерный желоб по центру каждого лезвия
      final groove = Path()
        ..moveTo(base.dx, base.dy)
        ..lineTo(tip.dx, tip.dy);
      stroke.color = Colors.white.withValues(alpha: 0.95);
      stroke.strokeWidth = 1.4;
      canvas.drawPath(groove, stroke);

      stroke.color = Colors.white.withValues(alpha: 0.80);
      stroke.strokeWidth = 1.1;
      canvas.drawPath(petal, stroke);
    }
    // Центральный квантовый сердечник
    final core = Path();
    for (int i = 0; i < n; i++) {
      final angle = -math.pi / 2 + i * (2 * math.pi / n);
      final p = Offset(
        cx + math.cos(angle) * r * 0.26,
        cy + math.sin(angle) * r * 0.26,
      );
      if (i == 0) {
        core.moveTo(p.dx, p.dy);
      } else {
        core.lineTo(p.dx, p.dy);
      }
    }
    core.close();
    fill.color = Colors.white;
    canvas.drawPath(core, fill);
    stroke.color = color;
    stroke.strokeWidth = 1.2;
    canvas.drawPath(core, stroke);
  }

  void _drawNeonLotus(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    Paint fill,
    Paint stroke,
  ) {
    // Центральный боевой клинок-пика
    final spire = Path()
      ..moveTo(cx, cy - r * 0.98)
      ..lineTo(cx + r * 0.26, cy - r * 0.22)
      ..lineTo(cx + r * 0.15, cy + r * 0.42)
      ..lineTo(cx - r * 0.15, cy + r * 0.42)
      ..lineTo(cx - r * 0.26, cy - r * 0.22)
      ..close();
    fill.color = color.withValues(alpha: 0.92);
    canvas.drawPath(spire, fill);
    stroke.color = Colors.white;
    stroke.strokeWidth = 1.4;
    canvas.drawPath(spire, stroke);

    // Левый и правый серповидные боевые закрылки
    final pL = Path()
      ..moveTo(cx - r * 0.86, cy - r * 0.38)
      ..lineTo(cx - r * 0.28, cy - r * 0.12)
      ..lineTo(cx - r * 0.16, cy + r * 0.48)
      ..lineTo(cx - r * 0.60, cy + r * 0.22)
      ..close();
    fill.color = color.withValues(alpha: 0.65);
    canvas.drawPath(pL, fill);
    stroke.color = Colors.white.withValues(alpha: 0.85);
    canvas.drawPath(pL, stroke);

    final pR = Path()
      ..moveTo(cx + r * 0.86, cy - r * 0.38)
      ..lineTo(cx + r * 0.28, cy - r * 0.12)
      ..lineTo(cx + r * 0.16, cy + r * 0.48)
      ..lineTo(cx + r * 0.60, cy + r * 0.22)
      ..close();
    fill.color = color.withValues(alpha: 0.65);
    canvas.drawPath(pR, fill);
    canvas.drawPath(pR, stroke);

    // Неоновая режущая основа
    final base = Path()
      ..moveTo(cx - r * 0.65, cy + r * 0.54)
      ..lineTo(cx + r * 0.65, cy + r * 0.54)
      ..lineTo(cx + r * 0.42, cy + r * 0.88)
      ..lineTo(cx - r * 0.42, cy + r * 0.88)
      ..close();
    fill.color = Colors.white.withValues(alpha: 0.35);
    canvas.drawPath(base, fill);
    canvas.drawPath(base, stroke);

    // Центральный лазерный фокус
    stroke.color = Colors.white;
    stroke.strokeWidth = 1.8;
    canvas.drawLine(
      Offset(cx, cy - r * 0.75),
      Offset(cx, cy + r * 0.35),
      stroke,
    );
  }

  void _drawGoldenBell(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    Paint fill,
    Paint stroke,
  ) {
    // Массивный колокол-титан с рогатой они-короной
    final bell = Path()
      ..moveTo(cx - r * 0.32, cy - r * 0.68)
      ..lineTo(cx + r * 0.32, cy - r * 0.68)
      ..lineTo(cx + r * 0.74, cy + r * 0.30)
      ..lineTo(cx + r * 0.84, cy + r * 0.52)
      ..lineTo(cx - r * 0.84, cy + r * 0.52)
      ..lineTo(cx - r * 0.74, cy + r * 0.30)
      ..close();
    fill.color = color.withValues(alpha: 0.82);
    canvas.drawPath(bell, fill);
    stroke.color = Colors.white;
    stroke.strokeWidth = 1.5;
    canvas.drawPath(bell, stroke);

    // Рогатая корона демона-стража
    final crown = Path()
      ..moveTo(cx - r * 0.35, cy - r * 0.68)
      ..lineTo(cx - r * 0.20, cy - r * 0.98)
      ..lineTo(cx, cy - r * 0.76)
      ..lineTo(cx + r * 0.20, cy - r * 0.98)
      ..lineTo(cx + r * 0.35, cy - r * 0.68)
      ..close();
    fill.color = Colors.white;
    canvas.drawPath(crown, fill);
    stroke.color = color;
    stroke.strokeWidth = 1.2;
    canvas.drawPath(crown, stroke);

    // Рунический язык колокола
    final clapper = Path()
      ..moveTo(cx - r * 0.20, cy + r * 0.54)
      ..lineTo(cx + r * 0.20, cy + r * 0.54)
      ..lineTo(cx, cy + r * 0.92)
      ..close();
    fill.color = Colors.white;
    canvas.drawPath(clapper, fill);

    // Акустические звуковые лезвия по бокам
    stroke.color = color.withValues(alpha: 0.95);
    stroke.strokeWidth = 2.0;
    final arcL = Path()
      ..moveTo(cx - r * 0.92, cy - r * 0.18)
      ..lineTo(cx - r * 1.04, cy + r * 0.15)
      ..lineTo(cx - r * 0.92, cy + r * 0.48);
    final arcR = Path()
      ..moveTo(cx + r * 0.92, cy - r * 0.18)
      ..lineTo(cx + r * 1.04, cy + r * 0.15)
      ..lineTo(cx + r * 0.92, cy + r * 0.48);
    canvas.drawPath(arcL, stroke);
    canvas.drawPath(arcR, stroke);
  }

  void _drawAdaNeuralShard(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    Paint fill,
    Paint stroke,
  ) {
    // Внешняя гексагональная микросхема процессора
    final hex = Path();
    const n = 6;
    final pts = <Offset>[];
    for (int i = 0; i < n; i++) {
      final angle = i * math.pi / 3;
      final p = Offset(
        cx + math.cos(angle) * r * 0.90,
        cy + math.sin(angle) * r * 0.90,
      );
      pts.add(p);
      if (i == 0) {
        hex.moveTo(p.dx, p.dy);
      } else {
        hex.lineTo(p.dx, p.dy);
      }
    }
    hex.close();
    fill.color = color.withValues(alpha: 0.45);
    canvas.drawPath(hex, fill);

    stroke.color = Colors.white;
    stroke.strokeWidth = 1.6;
    canvas.drawPath(hex, stroke);

    // Дорожки нейро-платы
    stroke.color = Colors.white.withValues(alpha: 0.65);
    stroke.strokeWidth = 1.1;
    for (final p in pts) {
      canvas.drawLine(Offset(cx, cy), p, stroke);
    }

    // Режущий кристаллический ромб процессора
    final core = Path()
      ..moveTo(cx, cy - r * 0.42)
      ..lineTo(cx + r * 0.42, cy)
      ..lineTo(cx, cy + r * 0.42)
      ..lineTo(cx - r * 0.42, cy)
      ..close();
    fill.color = isFavorite ? BrandColors.red : color;
    canvas.drawPath(core, fill);
    stroke.color = Colors.white;
    stroke.strokeWidth = 1.8;
    canvas.drawPath(core, stroke);

    // Центральный квантовый глаз
    canvas.drawCircle(Offset(cx, cy), r * 0.14, Paint()..color = Colors.white);
  }

  void _drawSamuraiVisor(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    Paint fill,
    Paint stroke,
  ) {
    // Скрещенные кибер-катаны за шлемом
    stroke.color = color.withValues(alpha: 0.85);
    stroke.strokeWidth = 2.4;
    canvas.drawLine(
      Offset(cx - r * 0.90, cy - r * 0.90),
      Offset(cx + r * 0.90, cy + r * 0.90),
      stroke,
    );
    canvas.drawLine(
      Offset(cx + r * 0.90, cy - r * 0.90),
      Offset(cx - r * 0.90, cy + r * 0.90),
      stroke,
    );

    // Белые острые лезвия катан по центру
    stroke.color = Colors.white;
    stroke.strokeWidth = 1.2;
    canvas.drawLine(
      Offset(cx - r * 0.86, cy - r * 0.86),
      Offset(cx + r * 0.86, cy + r * 0.86),
      stroke,
    );
    canvas.drawLine(
      Offset(cx + r * 0.86, cy - r * 0.86),
      Offset(cx - r * 0.86, cy + r * 0.86),
      stroke,
    );

    // Рога Кабуто (демонический полумесяц Они в неоновой оправе)
    final horns = Path()
      ..moveTo(cx, cy - r * 0.32)
      ..lineTo(cx - r * 0.86, cy - r * 1.02)
      ..lineTo(cx - r * 0.60, cy - r * 1.02)
      ..lineTo(cx, cy - r * 0.52)
      ..lineTo(cx + r * 0.60, cy - r * 1.02)
      ..lineTo(cx + r * 0.86, cy - r * 1.02)
      ..close();
    fill.color = const Color(0xFF0C0E1A);
    canvas.drawPath(horns, fill);
    stroke.color = color;
    stroke.strokeWidth = 1.6;
    canvas.drawPath(horns, stroke);

    // Броня Мэмпо (обсидиановая маска демона-самурая с белым лазерным контуром)
    final mask = Path()
      ..moveTo(cx - r * 0.72, cy - r * 0.28)
      ..lineTo(cx + r * 0.72, cy - r * 0.28)
      ..lineTo(cx + r * 0.62, cy + r * 0.40)
      ..lineTo(cx, cy + r * 1.00)
      ..lineTo(cx - r * 0.62, cy + r * 0.40)
      ..close();
    fill.color = const Color(0xFF101322);
    canvas.drawPath(mask, fill);
    stroke.color = Colors.white.withValues(alpha: 0.95);
    stroke.strokeWidth = 1.6;
    canvas.drawPath(mask, stroke);

    // Неоновые боевые полосы на броне щек
    stroke.color = color;
    stroke.strokeWidth = 2.0;
    canvas.drawLine(
      Offset(cx - r * 0.50, cy + r * 0.10),
      Offset(cx - r * 0.25, cy + r * 0.48),
      stroke,
    );
    canvas.drawLine(
      Offset(cx + r * 0.50, cy + r * 0.10),
      Offset(cx + r * 0.25, cy + r * 0.48),
      stroke,
    );

    // Лазерный оптический разрез глаз / визор
    fill.color = color;
    final eyeL = Path()
      ..moveTo(cx - r * 0.56, cy - r * 0.04)
      ..lineTo(cx - r * 0.12, cy + r * 0.08)
      ..lineTo(cx - r * 0.12, cy + r * 0.18)
      ..lineTo(cx - r * 0.56, cy + r * 0.08)
      ..close();
    final eyeR = Path()
      ..moveTo(cx + r * 0.56, cy - r * 0.04)
      ..lineTo(cx + r * 0.12, cy + r * 0.08)
      ..lineTo(cx + r * 0.12, cy + r * 0.18)
      ..lineTo(cx + r * 0.56, cy + r * 0.08)
      ..close();
    canvas.drawPath(eyeL, fill);
    canvas.drawPath(eyeR, fill);

    final eyeCenter = Paint()..color = Colors.white;
    canvas.drawCircle(
      Offset(cx - r * 0.34, cy + r * 0.06),
      r * 0.04,
      eyeCenter,
    );
    canvas.drawCircle(
      Offset(cx + r * 0.34, cy + r * 0.06),
      r * 0.04,
      eyeCenter,
    );
  }

  void _drawDefaultSharpCrystal(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    Paint fill,
    Paint stroke,
  ) {
    final p = Path()
      ..moveTo(cx, cy - r * 0.95)
      ..lineTo(cx + r * 0.85, cy)
      ..lineTo(cx, cy + r * 0.95)
      ..lineTo(cx - r * 0.85, cy)
      ..close();
    fill.color = color.withValues(alpha: 0.75);
    canvas.drawPath(p, fill);
    stroke.color = Colors.white;
    stroke.strokeWidth = 1.6;
    canvas.drawPath(p, stroke);
  }

  @override
  bool shouldRepaint(covariant SharpArtifactPainter oldDelegate) {
    return oldDelegate.giftId != giftId ||
        oldDelegate.color != color ||
        oldDelegate.isFavorite != isFavorite;
  }
}

/// Художественный шейдер голографического блика (фольги) с мягким спекулярным переливом
class _HoloFoilPainter extends CustomPainter {
  final Offset tilt;
  final Color rarityColor;

  /// Насколько карточка отклонена (0 — ровно, 1 — под самым краем). Перелив
  /// плавно перетекает между двумя плотностями, без скачка на отпускании.
  final double glow;

  _HoloFoilPainter({
    required this.tilt,
    required this.rarityColor,
    this.glow = 0.0,
  });

  static double _mix(double resting, double tilted, double t) =>
      resting + (tilted - resting) * t;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * (0.5 + tilt.dx * 0.40);
    final cy = size.height * (0.45 + tilt.dy * 0.40);

    final gradient = RadialGradient(
      center: Alignment(
        (cx / size.width - 0.5) * 2.0,
        (cy / size.height - 0.5) * 2.0,
      ),
      radius: 0.95,
      colors: [
        Colors.white.withValues(alpha: _mix(0.24, 0.16, glow)),
        rarityColor.withValues(alpha: _mix(0.17, 0.12, glow)),
        BrandColors.red.withValues(alpha: _mix(0.12, 0.08, glow)),
        Colors.transparent,
      ],
      stops: const [0.0, 0.35, 0.65, 1.0],
    );

    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = gradient.createShader(rect)
      ..blendMode = BlendMode.screen;

    canvas.drawRect(rect, paint);

    // Диагональные голографические полосы перелива фольги (мягкий specular sheen)
    final stripeOffset = (tilt.dx + tilt.dy) * 0.25;
    final stripeGradient = LinearGradient(
      begin: Alignment(-1.1 + stripeOffset, -1.1 + stripeOffset),
      end: Alignment(1.1 + stripeOffset, 1.1 + stripeOffset),
      colors: [
        Colors.transparent,
        rarityColor.withValues(alpha: 0.06),
        Colors.white.withValues(alpha: 0.05),
        BrandColors.red.withValues(alpha: 0.07),
        rarityColor.withValues(alpha: 0.06),
        Colors.transparent,
      ],
      stops: const [0.0, 0.25, 0.50, 0.68, 0.85, 1.0],
    );
    final stripePaint = Paint()
      ..shader = stripeGradient.createShader(rect)
      ..blendMode = BlendMode.screen;
    canvas.drawRect(rect, stripePaint);

    // The raised edge catches light opposite the pressed side. Both strokes
    // are clipped to the existing face, leaving its silhouette unchanged.
    if (tilt.distanceSquared > .0001) {
      final normal = tilt / tilt.distance;
      final side = Alignment(normal.dx, normal.dy);
      final rim = RRect.fromRectAndRadius(
        rect,
        const Radius.circular(Radii.lg),
      );
      for (final width in [7.0, 2.0]) {
        final strength = tilt.distance * (width == 7 ? .09 : .32);
        final edge = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..shader = LinearGradient(
            begin: -side,
            end: side,
            colors: [
              Colors.white.withValues(alpha: strength),
              Colors.transparent,
              Colors.black.withValues(alpha: strength),
            ],
          ).createShader(rect);
        canvas.drawRRect(rim.deflate(width / 2), edge);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HoloFoilPainter oldDelegate) {
    return oldDelegate.tilt != tilt ||
        oldDelegate.rarityColor != rarityColor ||
        oldDelegate.glow != glow;
  }
}

/// Открыть модальное окно деталей и примерки артефакта
void showGiftDetailsSheet(
  BuildContext context,
  ProfileGift gift,
  VoidCallback? onFavoriteToggled,
) {
  Haptics.select();
  // Листаем ВСЮ подборку, а не один артефакт: внутри окна соседние карточки
  // крутятся «кубом». Порядок тот же, что в полосе профиля.
  final all = ProfileService().gifts;
  final at = all.indexWhere((g) => g.id == gift.id);
  final gifts = all.isEmpty ? <ProfileGift>[gift] : all;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    // Окно обрезает своё содержимое по скруглённому контуру: даже если
    // внутри что-то окажется шире листа, оно не вылезет на фон под окном.
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    sheetAnimationStyle: appSheetStyle(),
    builder: (ctx) => _GiftDetailsSheet(
      gifts: gifts,
      initialIndex: at < 0 ? 0 : at,
      onFavoriteToggled: onFavoriteToggled,
    ),
  ).then((_) => onFavoriteToggled?.call());
}

/// Модальный лист детального осмотра артефакта в стиле киберпанк.
///
/// Внутри окна артефакты листаются влево/вправо «кубом»: страница
/// поворачивается вокруг вертикальной оси и уходит в глубину. Коллекцию
/// можно смотреть, не закрывая окно.
class _GiftDetailsSheet extends StatefulWidget {
  const _GiftDetailsSheet({
    required this.gifts,
    required this.initialIndex,
    this.onFavoriteToggled,
  });

  final List<ProfileGift> gifts;
  final int initialIndex;
  final VoidCallback? onFavoriteToggled;

  @override
  State<_GiftDetailsSheet> createState() => _GiftDetailsSheetState();
}

class _GiftDetailsSheetState extends State<_GiftDetailsSheet> {
  /// Высота страницы считается по её содержимому: раньше стояла общая
  /// константа (356), и под коротким описанием оставалась пустая полоса в
  /// рамке и под ней. Теперь лист ровно по тексту, а высота между соседними
  /// артефактами перетекает вместе с пальцем, поэтому куб не дёргается.
  static const double _emblem = 92;
  static const double _gaps = 12 + 6 + 16;
  static const double _panelPad = 15;
  static const double _panelInner = 8;
  static const double _buffIcon = 16;
  static const double _buffGap = 6;

  /// Высота текста на заданной ширине тем же шрифтом, что и в рендере:
  /// метрики берём из `DefaultTextStyle`, поэтому измерение совпадает с
  /// фактической раскладкой (включая масштаб текста из настроек системы).
  static double _textHeight(
    BuildContext context,
    String text,
    double width, {
    required double fontSize,
    FontWeight weight = FontWeight.w400,
    double? lineHeight,
    int? maxLines,
  }) {
    // `lineHeight == null` — как у `Text` без явного `height`: интерлиньяж
    // берётся из `DefaultTextStyle`, иначе замер разойдётся с раскладкой.
    final base = DefaultTextStyle.of(context).style;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: base.copyWith(
          fontSize: fontSize,
          fontWeight: weight,
          height: lineHeight,
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: width);
    final h = painter.height;
    painter.dispose();
    return h;
  }

  /// Высота строки «редкость + номер». Раньше здесь стояла константа 24, и
  /// при крупном системном шрифте настоящая строка была выше — страница
  /// переполнялась, а плашка вылезала за лист.
  static double _rarityRowHeight(BuildContext context, double width) {
    final pill =
        _textHeight(
          context,
          'x',
          width,
          fontSize: 11,
          weight: FontWeight.bold,
          maxLines: 1,
        ) +
        3 * 2 +
        2;
    final serial = _textHeight(
      context,
      'x',
      width,
      fontSize: 12,
      weight: FontWeight.w700,
      maxLines: 1,
    );
    return pill > serial ? pill : serial;
  }

  /// Воздух НАД страницей карусели: повёрнутая «кубом» страница не
  /// должна упираться верхней кромкой в полоску-ручку и обрезаться о фон.
  static const double _cubePad = 10;

  /// Высота одной страницы-артефакта при ширине листа [width].
  double _pageHeightFor(BuildContext context, ProfileGift gift, double width) {
    final title = _textHeight(
      context,
      Translations.t('giftTitle_${gift.id}', context, gift.title),
      width,
      fontSize: 20,
      weight: FontWeight.bold,
      maxLines: 2,
    );
    final panelW = width - _panelPad * 2;
    final desc = _textHeight(
      context,
      Translations.t('giftDesc_${gift.id}', context, gift.description),
      panelW,
      fontSize: 13,
      lineHeight: 1.4,
    );
    final buff = _textHeight(
      context,
      Translations.t('giftBuff_${gift.id}', context, gift.buffText),
      panelW - _buffIcon - _buffGap,
      fontSize: 12,
      weight: FontWeight.w600,
    );
    final panel =
        _panelPad * 2 +
        desc +
        _panelInner +
        (buff > _buffIcon ? buff : _buffIcon);
    return _emblem +
        _gaps +
        title +
        _rarityRowHeight(context, width) +
        panel +
        // Только сверху: снизу страница обязана совпадать с рамкой
        // описания, иначе под ней остаётся пустая полоса.
        _cubePad;
  }

  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  late bool _fav = widget.gifts[widget.initialIndex].isFavorite;

  ProfileGift get _gift => widget.gifts[_index];

  bool get _multiple => widget.gifts.length > 1;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _onPageChanged(int i) {
    if (i == _index) return;
    Haptics.select();
    setState(() {
      _index = i;
      _fav = widget.gifts[i].isFavorite;
    });
  }

  Future<void> _toggleFavorite() async {
    final id = _gift.id;
    final was = _fav;
    await Haptics.select();
    await ProfileService().toggleGiftFavorite(id);
    if (!mounted) return;
    final fresh = ProfileService().gifts.where((g) => g.id == id).firstOrNull;
    setState(() => _fav = fresh?.isFavorite ?? !was);
    widget.onFavoriteToggled?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final accent = _fav ? BrandColors.red : _gift.rarity.color;

    // Рамка листа перекрашивается ЖИВЫМ смещением карусели: пока карточки
    // кубом идут за пальцем, акцент перетекает между цветами редкости без
    // скачка на смене страницы.
    return AnimatedBuilder(
      animation: _pages,
      builder: (context, _) => AnimatedContainer(
        duration: Duration.zero,
        // Отступы окна: сверху воздух под ручку, снизу — ровно под кнопки.
        // Точки-индикаторы убраны, их высоту держать больше не нужно — от
        // этого под кнопками и висела лишняя полоса.
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF12121C) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(
            color: _liveAccent(accent).withValues(alpha: _fav ? 0.50 : 0.35),
            width: 1.2,
          ),
        ),
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, box) {
              // Ширина содержимого листа: по ней меряем текст под каждым
              // артефактом, чтобы высота страницы была ровно по содержимому.
              final contentW = box.maxWidth;
              final heights = [
                for (final g in widget.gifts)
                  _pageHeightFor(context, g, contentW),
              ];
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Верхняя полоска драга
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.22,
                        ),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Builder(
                    builder: (context) {
                      final page =
                          _pages.hasClients && _pages.position.haveDimensions
                          ? (_pages.page ?? _index.toDouble())
                          : _index.toDouble();
                      final lo = page.floor().clamp(0, heights.length - 1);
                      final hi = page.ceil().clamp(0, heights.length - 1);
                      final f = (page - lo).clamp(0.0, 1.0);
                      final h = heights[lo] + (heights[hi] - heights[lo]) * f;
                      return SizedBox(
                        height: h,
                        child: PageView.builder(
                          controller: _pages,
                          itemCount: widget.gifts.length,
                          physics: _multiple
                              ? const PageScrollPhysics()
                              : const NeverScrollableScrollPhysics(),
                          onPageChanged: _onPageChanged,
                          itemBuilder: (context, i) => _cube(
                            context,
                            i,
                            contentW,
                            heights[i] - _cubePad,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: PressScale(
                          pressedScale: 0.94,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _toggleFavorite,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 320),
                              curve: Curves.easeInOutCubic,
                              padding: const EdgeInsets.symmetric(
                                vertical: 14,
                                horizontal: 16,
                              ),
                              decoration: BoxDecoration(
                                color: _fav
                                    ? BrandColors.red
                                    : theme.colorScheme.primary,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        (_fav
                                                ? BrandColors.red
                                                : theme.colorScheme.primary)
                                            .withValues(alpha: 0.40),
                                    blurRadius: _fav ? 14 : 8,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 260),
                                    child: Icon(
                                      _fav
                                          ? Icons.star_rounded
                                          : Icons.star_outline_rounded,
                                      key: ValueKey(_fav),
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  // Длинный перевод (французский, крупный
                                  // системный шрифт) не должен разрывать
                                  // кнопку — текст ужимается, а не вылезает.
                                  Flexible(
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 260,
                                      ),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder: (child, anim) =>
                                          FadeTransition(
                                            opacity: anim,
                                            child: ScaleTransition(
                                              scale: Tween<double>(
                                                begin: 0.90,
                                                end: 1.0,
                                              ).animate(anim),
                                              child: child,
                                            ),
                                          ),
                                      child: Text(
                                        _fav
                                            ? Translations.t(
                                                'giftFavOn',
                                                context,
                                                'В избранном (до 5)',
                                              )
                                            : Translations.t(
                                                'giftFavOff',
                                                context,
                                                'В избранное (до 5)',
                                              ),
                                        key: ValueKey(_fav),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      PressScale(
                        pressedScale: 0.92,
                        child: IconButton.filledTonal(
                          style: IconButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            padding: const EdgeInsets.all(14),
                          ),
                          onPressed: () {
                            Haptics.light();
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Акцент «на сейчас»: цвет текущей карточки, перетекающий в соседнюю
  /// ровно настолько, насколько карусель ушла от середины.
  Color _liveAccent(Color fallback) {
    if (!_multiple || !_pages.hasClients) return fallback;
    final raw = _pages.page;
    if (raw == null) return fallback;
    final lower = raw.floor().clamp(0, widget.gifts.length - 1);
    final upper = (lower + 1).clamp(0, widget.gifts.length - 1);
    final t = (raw - lower).clamp(0.0, 1.0);
    final a = _accentOf(lower);
    final b = _accentOf(upper);
    return Color.lerp(a, b, t) ?? fallback;
  }

  Color _accentOf(int i) {
    final gift = widget.gifts[i];
    return gift.id == _gift.id && _fav ? BrandColors.red : gift.rarity.color;
  }

  Widget _cube(BuildContext context, int index, double width, double height) =>
      RepaintBoundary(
        child: Padding(
          padding: const EdgeInsets.only(top: _cubePad),
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: 0,
            maxHeight: double.infinity,
            child: AnimatedBuilder(
              animation: _pages,
              child: _page(context, widget.gifts[index]),
              builder: (context, child) {
                final page = _pages.hasClients && _pages.position.haveDimensions
                    ? (_pages.page ?? _index.toDouble())
                    : _index.toDouble();
                final t =
                    MotionPrefs.shouldReduceMotion ||
                        MediaQuery.disableAnimationsOf(context)
                    ? 0.0
                    : (page - index).clamp(-1.0, 1.0);
                final transform = Matrix4.identity();
                if (t != 0) {
                  final flex = math.sin(math.pi * t.abs());
                  applySurfaceTilt(transform, -.10 * flex, t * .60);
                  applyPressStretch(transform, Offset(t.sign, 0), .055 * flex);
                  // Keep the tilted corners inside the page without adding
                  // vertical space when the carousel is settled.
                  final projectedHeight =
                      height + width * transform.entry(1, 0).abs();
                  final depth = math.min(
                    1 - t.abs() * 0.08,
                    height / projectedHeight,
                  );
                  transform.scaleByDouble(depth, depth, 1, 1);
                }
                return Transform(
                  key: const ValueKey('gift_details_page_tilt'),
                  filterQuality: tiltFilter(transform),
                  alignment: Alignment.center,
                  transform: transform,
                  transformHitTests: false,
                  child: child,
                );
              },
            ),
          ),
        ),
      );

  Widget _page(BuildContext context, ProfileGift gift) {
    final theme = Theme.of(context);
    final rarity = gift.rarity;
    final fav = gift.id == _gift.id ? _fav : gift.isFavorite;
    final accent = fav ? BrandColors.red : rarity.color;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Сам значок в окне артефакта живой, как и карточка в списке:
        // мягко уходит под палец и слегка наклоняется вслед за ним.
        PressScale(
          pressedScale: 0.94,
          enableTilt: true,
          artworkPerspective: true,
          maxTiltAngle: .48,
          softTilt: true,
          tiltDepthOnly: false,
          duration: const Duration(milliseconds: 210),
          releaseDuration: const Duration(milliseconds: 430),
          child: TweenAnimationBuilder<Color?>(
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeInOutCubic,
            tween: ColorTween(end: accent),
            builder: (context, animColor, _) => ArtifactEmblem(
              giftId: gift.id,
              icon: gift.icon,
              color: rarity.color,
              isFavorite: fav,
              activeColorOverride: animColor,
              size: 92,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          Translations.t('giftTitle_${gift.id}', context, gift.title),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        // Плашка редкости и номер не должны вылезать за окно: при крупном
        // системном шрифте строка шире листа и её край оказывался поверх
        // затемнённого фона снаружи. Поэтому строка по содержимому, а номер
        // ужимается многоточием вместо переполнения.
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: accent.withValues(alpha: 0.5)),
              ),
              child: Text(
                rarity.labelRu,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                Translations.t(
                  'giftArtifact',
                  context,
                  'Артефакт #{n}',
                ).replaceAll(
                  '{n}',
                  gift.serialNumber.toString().padLeft(4, '0'),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  color: accent.withValues(alpha: 0.75),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Рамка описания обнимает текст: раньше здесь стоял `Expanded`, и у
        // коротких артефактов внутри рамки оставалась пустая полоса.
        SizedBox(
          key: const ValueKey('gift_details_description'),
          width: double.infinity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.18)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(_panelPad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    Translations.t(
                      'giftDesc_${gift.id}',
                      context,
                      gift.description,
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.88,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.bolt_rounded, size: 16, color: accent),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          Translations.t(
                            'giftBuff_${gift.id}',
                            context,
                            gift.buffText,
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
