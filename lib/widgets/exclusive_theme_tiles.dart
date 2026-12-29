import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/cyber_theme.dart';
import '../theme/itshnik_theme.dart';
import '../theme/resident_theme.dart';
import '../utils/motion_prefs.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

/// Две эксклюзивные темы — двумя 3D-карточками в строку.
///
/// «Новый год» из эксклюзивных тем убран, «Cyber psychos» объединён с
/// «Резидентом» в одну карточку «Cyberpsycho Resident». У карточек только
/// название (без описаний), а эмблема, металлическая рамка, блик и наклон
/// при нажатии сделаны в духе 3D-NFT из профиля.
class ExclusiveThemesRow extends StatelessWidget {
  const ExclusiveThemesRow({
    super.key,
    required this.activeKey,
    required this.onSelect,
    this.height = 112,
  });

  /// Ключ включённой эксклюзивной темы либо null. Для объединённой
  /// карточки подходят и [ResidentPalette.key], и [CyberPalette.key].
  final String? activeKey;
  final ValueChanged<String> onSelect;
  final double height;

  @override
  Widget build(BuildContext context) {
    final residentActive =
        activeKey == ResidentPalette.key || activeKey == CyberPalette.key;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 276),
        child: SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _ExclusiveThemeCard(
                  key: const ValueKey('exclusive_tile_itshnik'),
                  title: 'IT-ШНИК',
                  active: activeKey == ItshnikPalette.key,
                  accent: ItshnikPalette.phosphor,
                  accentAlt: ItshnikPalette.pink,
                  base: const [Color(0xFF06110F), Color(0xFF0A201C)],
                  emblem: _EmblemKind.itshnik,
                  serial: '№ 01',
                  onTap: () => onSelect(ItshnikPalette.key),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _ExclusiveThemeCard(
                  key: const ValueKey('exclusive_tile_resident'),
                  title: 'LUCY',
                  active: residentActive,
                  accent: ResidentPalette.blood,
                  accentAlt: CyberPalette.acid,
                  base: const [Color(0xFF10070B), Color(0xFF1B0A1C)],
                  emblem: _EmblemKind.cyberResident,
                  serial: '№ 02',
                  onTap: () => onSelect(ResidentPalette.key),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _EmblemKind { itshnik, cyberResident }

class _ExclusiveThemeCard extends StatefulWidget {
  const _ExclusiveThemeCard({
    super.key,
    required this.title,
    required this.active,
    required this.accent,
    required this.accentAlt,
    required this.base,
    required this.emblem,
    required this.serial,
    required this.onTap,
  });

  final String title;
  final bool active;
  final Color accent;
  final Color accentAlt;
  final List<Color> base;
  final _EmblemKind emblem;
  final String serial;
  final VoidCallback onTap;

  @override
  State<_ExclusiveThemeCard> createState() => _ExclusiveThemeCardState();
}

class _ExclusiveThemeCardState extends State<_ExclusiveThemeCard>
    with TickerProviderStateMixin, MotionAwareRepeat {
  /// Медленный блик, перелив рамки и «дыхание» эмблемы. Крутится всегда,
  /// а видимость плавно проявляет [_activation] — поэтому цикл не
  /// «врубается» рывком в момент включения темы.
  late final AnimationController _pulse;

  /// Плавное включение/выключение декоративных циклов карточки.
  late final AnimationController _activation;

  late final Listenable _ambience;

  @override
  void initState() {
    super.initState();
    _pulse = ambientRepeat(
      AnimationController(
        // 60 fps: перелив рамки и блик идут по кругу, и на 30 fps шаг
        // градиента был заметен как подёргивание.
        vsync: MotionPrefs.capped(this, fps: 60),
        duration: const Duration(seconds: 14),
      ),
    );
    _activation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 810),
      value: widget.active ? 1 : 0,
    );
    _ambience = Listenable.merge(<Listenable>[_pulse, _activation]);
  }

  @override
  void didUpdateWidget(covariant _ExclusiveThemeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (widget.active) {
      _activation.animateTo(
        1,
        duration: const Duration(milliseconds: 620),
        curve: Curves.easeOutCubic,
      );
    } else {
      _activation.animateBack(
        0,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInCubic,
      );
    }
  }

  @override
  void dispose() {
    _activation.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _handleTap() {
    Haptics.select();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final accent = widget.accent;
    return Semantics(
      button: true,
      selected: active,
      label: '${widget.title} — ${active ? 'включена' : 'выключена'}',
      child: PressScale(
        pressedScale: 0.94,
        enableTilt: true,
        artworkPerspective: true,
        maxTiltAngle: .46,
        duration: const Duration(milliseconds: 150),
        releaseDuration: const Duration(milliseconds: 380),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _handleTap,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 760),
              curve: Curves.easeInOutSine,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: widget.base,
                ),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: active ? 0.34 : 0.10),
                    blurRadius: active ? 22 : 10,
                    spreadRadius: -2,
                    offset: const Offset(0, 8),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: _activation,
                            builder: (context, _) => CustomPaint(
                              painter: _CardBackdropPainter(
                                base: widget.base,
                                accent: accent,
                                accentAlt: widget.accentAlt,
                                intensity: _activation.value,
                              ),
                            ),
                          ),
                        ),
                        IgnorePointer(
                          child: AnimatedBuilder(
                            animation: _ambience,
                            builder: (context, _) => CustomPaint(
                              painter: _CardSheenPainter(
                                progress: _pulse.value,
                                accentAlt: widget.accentAlt,
                                intensity: _activation.value,
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: _ExclusivePlaque(color: accent),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  TiltLabel(
                                    stable: true,
                                    child: Text(
                                      widget.serial,
                                      style: TextStyle(
                                        fontSize: 8,
                                        height: 1.15,
                                        shadows: _embossed,
                                        letterSpacing: 0.8,
                                        fontWeight: FontWeight.w700,
                                        color: Color.lerp(
                                          accent,
                                          Colors.white,
                                          .36,
                                        )!.withValues(alpha: .77),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  _StateBadge(active: active, color: accent),
                                ],
                              ),
                              Expanded(
                                child: Center(
                                  child: SizedBox(
                                    width: 51,
                                    height: 51,
                                    child: AnimatedBuilder(
                                      animation: _ambience,
                                      builder: (context, _) => CustomPaint(
                                        painter: _EmblemPainter(
                                          kind: widget.emblem,
                                          accent: accent,
                                          accentAlt: widget.accentAlt,
                                          active: active,
                                          intensity: _activation.value,
                                          phase: _pulse.value,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: double.infinity,
                                height: 17,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.center,
                                  child: TiltLabel(
                                    stable: true,
                                    child: Text(
                                      widget.title,
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        height: 1.15,
                                        letterSpacing: .55,
                                        fontWeight: FontWeight.w700,
                                        // Полупрозрачное стеклянное название: сквозь
                                        // буквы мягко просвечивает фон карточки.
                                        color: Color.alphaBlend(
                                          accent.withValues(
                                            alpha: active ? 0.18 : 0.10,
                                          ),
                                          Colors.white.withValues(
                                            alpha: active ? 0.78 : 0.62,
                                          ),
                                        ),
                                        shadows: [
                                          ..._embossed,
                                          Shadow(
                                            color: accent.withValues(
                                              alpha: active ? 0.46 : 0.22,
                                            ),
                                            blurRadius: active ? 10 : 5,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Рамка лежит ПОВЕРХ скругления, а не внутри него: обводка
                  // идёт по всему периметру одной линией и не срезается
                  // углами карточки.
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _ambience,
                        builder: (context, _) => CustomPaint(
                          painter: _CardFramePainter(
                            accent: accent,
                            accentAlt: widget.accentAlt,
                            active: active,
                            intensity: _activation.value,
                            phase: _pulse.value,
                          ),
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
    );
  }
}

/// Плашка «EXCLUSIVE» в углу карточки.
const _embossed = <Shadow>[
  Shadow(color: Color(0x9a000000), offset: Offset(0, 1.05), blurRadius: 1),
  Shadow(color: Color(0x47ffffff), offset: Offset(0, -.55), blurRadius: .8),
];

class _ExclusivePlaque extends StatelessWidget {
  const _ExclusivePlaque({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1.5),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: 0.22),
            color.withValues(alpha: 0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.55), width: 0.7),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 5),
        ],
      ),
      child: TiltLabel(
        stable: true,
        child: Text(
          'EXCLUSIVE',
          maxLines: 1,
          style: TextStyle(
            fontSize: 6.8,
            height: 1.24,
            shadows: _embossed,
            letterSpacing: 0.75,
            fontWeight: FontWeight.w800,
            color: color.withValues(alpha: 0.98),
          ),
        ),
      ),
    );
  }
}

/// Металлический кружок состояния: галочка и свечение у включённой темы.
class _StateBadge extends StatelessWidget {
  const _StateBadge({required this.active, required this.color});

  final bool active;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: active
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(Colors.white.withValues(alpha: 0.55), color),
                  color,
                ],
              )
            : const LinearGradient(
                colors: [Color(0xFF2A2A30), Color(0xFF111114)],
              ),
        border: Border.all(
          color: color.withValues(alpha: active ? 0.95 : 0.45),
          width: 1.1,
        ),
        boxShadow: active
            ? [BoxShadow(color: color.withValues(alpha: 0.65), blurRadius: 9)]
            : null,
      ),
      child: active
          ? const Icon(Icons.check_rounded, size: 11, color: Colors.black)
          : null,
    );
  }
}

/// Фон карточки: спокойный, почти однотонный градиент из её собственных
/// тёмных тонов, поверх — мягкие цветные пятна (за эмблемой и в нижнем
/// углу), стеклянный блик сверху и глубокая виньетка по краям.
/// [intensity] плавно проявляет цветной свет при включении темы.
class _CardBackdropPainter extends CustomPainter {
  _CardBackdropPainter({
    required this.base,
    required this.accent,
    required this.accentAlt,
    required this.intensity,
  });

  final List<Color> base;
  final Color accent;
  final Color accentAlt;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final i = intensity.clamp(0.0, 1.0);
    final center = Offset(size.width * 0.5, size.height * 0.47);

    // Основа: ровный тёмный градиент своей палитры, без клеток и полос.
    final top = Color.lerp(
      Color.lerp(base.first, Colors.white, 0.05),
      accent,
      0.08 + 0.08 * i,
    )!;
    final mid = Color.lerp(base.last, Colors.black, 0.10);
    final bottom = Color.lerp(base.last, Colors.black, 0.46)!;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, mid!, bottom],
          stops: const [0.0, 0.50, 1.0],
        ).createShader(rect),
    );

    // Основное мягкое свечение за эмблемой — в тон обводки, без второго
    // цвета: фон перестаёт спорить с рамкой и выглядит глубже.
    final glow = Color.lerp(accent, Colors.white, 0.12)!;
    final soft = Color.lerp(accent, Colors.white, 0.40)!;
    canvas.drawRect(
      rect,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                glow.withValues(alpha: 0.26 + 0.20 * i),
                accent.withValues(alpha: 0.10 + 0.10 * i),
                Colors.transparent,
              ],
              stops: const [0.0, 0.48, 1.0],
            ).createShader(
              Rect.fromCircle(center: center, radius: size.width * 0.86),
            ),
    );

    // Нижний угол — тот же accent, только темнее: ровный градиент вместо
    // резкого второго пятна.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.80, 0.95),
          radius: 1.35,
          colors: [
            accent.withValues(alpha: 0.16 + 0.12 * i),
            accent.withValues(alpha: 0.04 + 0.03 * i),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(rect),
    );

    // Мягкая диагональная волна: один прозрачный слой в тон, без чётких
    // границ — только лёгкое движение света по фону.
    final ribbon = Path()
      ..moveTo(size.width * 0.52, 0)
      ..lineTo(size.width * 1.05, 0)
      ..lineTo(size.width * 0.82, size.height)
      ..lineTo(size.width * 0.18, size.height)
      ..close();
    canvas.drawPath(
      ribbon,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            soft.withValues(alpha: 0.12 + 0.09 * i),
            accent.withValues(alpha: 0.05 + 0.05 * i),
            Colors.transparent,
          ],
          stops: const [0.0, 0.50, 1.0],
        ).createShader(rect),
    );

    // Мягкий верхний свет: карточка выглядит стеклянной.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.11),
            Colors.white.withValues(alpha: 0.02),
            Colors.transparent,
          ],
          stops: const [0.0, 0.30, 0.58],
        ).createShader(rect),
    );

    // Глубокие углы, чтобы центр выглядел объёмнее.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.85,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.30 + 0.08 * (1 - i)),
          ],
          stops: const [0.42, 1.0],
        ).createShader(rect.inflate(4)),
    );
  }

  @override
  bool shouldRepaint(covariant _CardBackdropPainter old) =>
      old.base != base ||
      old.accent != accent ||
      old.accentAlt != accentAlt ||
      old.intensity != intensity;
}

/// Голографический блик, медленно скользящий по диагонали. Идёт всегда,
/// но его прозрачность умножается на [intensity]: при включении темы блик
/// проявляется плавно, а не появляется рывком посреди пути.
class _CardSheenPainter extends CustomPainter {
  _CardSheenPainter({
    required this.progress,
    required this.accentAlt,
    required this.intensity,
  });

  final double progress;
  final Color accentAlt;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final k = intensity.clamp(0.0, 1.0) * .46;
    if (k <= 0.001) return;
    // Полоса проходит путь от «до левого края» до «за правым краем».
    final travel = size.width * 1.9;
    final x =
        -size.width * .45 +
        travel * (.5 - .5 * math.cos(2 * math.pi * progress));
    final bandWidth = size.width * 0.34;
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);
    final matrix = Matrix4.skewX(-0.42).storage;
    canvas.transform(matrix);
    final band = Rect.fromLTWH(x, -size.height, bandWidth, size.height * 3);
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.10 * k),
          accentAlt.withValues(alpha: 0.16 * k),
          Colors.white.withValues(alpha: 0.06 * k),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.30, 0.5, 0.70, 1.0],
      ).createShader(band);
    canvas.drawRect(band, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CardSheenPainter old) =>
      old.progress != progress ||
      old.accentAlt != accentAlt ||
      old.intensity != intensity;
}

/// Объёмная эмблема в духе NFT-подарка: толстый металлический обод,
/// внутренняя плита с градиентом, цветной контровой свет и holographic-полосы.
class _EmblemPainter extends CustomPainter {
  _EmblemPainter({
    required this.kind,
    required this.accent,
    required this.accentAlt,
    required this.active,
    this.intensity = 0,
    this.phase = 0,
  });

  final _EmblemKind kind;
  final Color accent;
  final Color accentAlt;
  final bool active;
  final double intensity;
  final double phase;

  Path _octagon(Offset c, double r, {double rotation = math.pi / 8}) {
    final path = Path();
    for (int i = 0; i < 8; i++) {
      final a = rotation + i * math.pi / 4;
      final p = Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide * 0.46;

    // Мягкая тень под эмблемой.
    canvas.drawCircle(
      Offset(c.dx, c.dy + r * 0.28),
      r * 0.92,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );

    // Мягкое цветное сияние вокруг эмблемы — глубина без лишних деталей.
    canvas.drawCircle(
      c,
      r * 0.98,
      Paint()
        ..color = accent.withValues(alpha: 0.16 + 0.12 * intensity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );

    final outer = _octagon(c, r);
    final bevel = _octagon(c, r * 0.82, rotation: math.pi / 8 - 0.08);

    // Толщина медали: тёмная боковая грань уходит вниз, как у объёмного
    // артефакта в профиле; при наклоне карточки она читается как торец.
    for (int i = 5; i >= 1; i--) {
      canvas.drawPath(
        _octagon(c.translate(0, r * 0.035 * i), r),
        Paint()
          ..color = Color.lerp(
            accent,
            Colors.black,
            0.72 - i * 0.05,
          )!.withValues(alpha: 0.90),
      );
    }
    canvas.drawPath(
      _octagon(c.translate(0, r * 0.18), r),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.42)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    // Блик на боковой грани снизу — металл, а не плоская заливка.
    canvas.drawArc(
      Rect.fromCircle(center: c.translate(0, r * 0.135), radius: r * 0.90),
      math.pi * 0.18,
      math.pi * 0.64,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.055
        ..strokeCap = StrokeCap.round
        ..color = accentAlt.withValues(alpha: 0.5 + 0.25 * intensity),
    );

    // Металлический обод: свет сверху-слева, тень снизу-справа.
    canvas.drawPath(
      outer,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(Colors.white.withValues(alpha: 0.72), accent),
            accent.withValues(alpha: 0.95),
            Color.lerp(accent, Colors.black, 0.62)!,
            Color(0xFF101014),
          ],
          stops: const [0.0, 0.32, 0.68, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Тонкий белый блик по верхней грани обода.
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.75),
            Colors.white.withValues(alpha: 0.12),
            Colors.transparent,
            accentAlt.withValues(alpha: 0.4),
          ],
          stops: const [0.0, 0.3, 0.65, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Внутренняя плита: тёмный «материал» под эмблемой.
    canvas.drawPath(
      bevel,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.35),
          colors: [
            Color.lerp(accent, Colors.white, 0.16 + 0.12 * intensity)!,
            Color.lerp(accent, Colors.black, 0.72)!,
            const Color(0xFF07070B),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.9)),
    );

    // Внутренняя фаска: тонкая светлая линия сверху-слева и цветная снизу.
    final innerRim = _octagon(c, r * 0.74, rotation: math.pi / 8 - 0.08);
    canvas.drawPath(
      innerRim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = SweepGradient(
          transform: GradientRotation(math.pi * (.55 + phase * 2)),
          endAngle: math.pi * 1.7,
          // Первый и последний цвет совпадают: при повороте градиента на
          // полный оборот шов не вспыхивает, перелив идёт без рывка.
          colors: [
            Colors.white.withValues(alpha: 0.48),
            accentAlt.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0.04),
            Color.alphaBlend(Colors.white.withValues(alpha: 0.55), accent),
            Colors.white.withValues(alpha: 0.48),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Holographic-полосы поперёк плиты, обрезанные по восьмиугольнику.
    canvas.save();
    canvas.clipPath(bevel);
    final holo = Paint()
      ..strokeWidth = r * 0.085
      ..color = accentAlt.withValues(alpha: 0.16 + 0.08 * intensity);
    final shift = (phase * r * 0.34) % (r * 0.34);
    for (double y = -r - r * 0.34; y < r + r * 0.34; y += r * 0.34) {
      final start = Offset(c.dx - r * 1.4, c.dy + y + shift + r * 0.35);
      canvas.drawLine(start, start + Offset(r * 2.8, -r * 0.7), holo);
    }
    // Блик-стекло в верхней половине.
    final gloss = Path()
      ..moveTo(c.dx - r, c.dy - r * 0.05)
      ..lineTo(c.dx - r * 0.35, c.dy - r * 0.95)
      ..lineTo(c.dx + r * 0.25, c.dy - r * 0.95)
      ..lineTo(c.dx - r * 0.72, c.dy + r * 0.08)
      ..close();
    canvas.drawPath(
      gloss,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.26),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    // Стеклянный купол: мягкий блик сверху-слева, обрезанный по ободу.
    final dome = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.45, -0.55),
        colors: [
          Colors.white.withValues(alpha: 0.22 + 0.08 * intensity),
          Colors.white.withValues(alpha: 0.05),
          Colors.transparent,
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawPath(outer, dome);
    canvas.restore();

    if (kind == _EmblemKind.itshnik) {
      _paintItshnikGlyph(canvas, c, r);
    } else {
      _paintCyberGlyph(canvas, c, r);
    }
  }

  /// Терминал `>_` и дорожки платы для «IT-ШНИКА».
  void _paintItshnikGlyph(Canvas canvas, Offset c, double r) {
    final unit = r * 0.085;
    final glyph = Path()
      ..moveTo(c.dx - .40 * r, c.dy - .245 * r)
      ..lineTo(c.dx - .11 * r, c.dy)
      ..lineTo(c.dx - .4 * r, c.dy + .245 * r)
      ..moveTo(c.dx + .04 * r, c.dy + .245 * r)
      ..lineTo(c.dx + .40 * r, c.dy + .245 * r);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 1.35
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      glyph.shift(Offset(0, unit * .7)),
      pen..color = const Color(0xbb00191b),
    );
    canvas.drawPath(
      glyph,
      pen
        ..color = accent.withValues(alpha: .46)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.8),
    );
    canvas.drawPath(
      glyph,
      pen
        ..maskFilter = null
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white,
            Color.lerp(accent, Colors.white, .47)!,
            accent,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r * .48)),
    );
    // Дорожки платы и контактные площадки по углам.
    final trace = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.34
      ..strokeCap = StrokeCap.round
      ..color = accent.withValues(alpha: 0.55);
    for (final dir in [-1.0, 1.0]) {
      final p = Path()
        ..moveTo(c.dx + dir * r * 0.82, c.dy - r * 0.46)
        ..lineTo(c.dx + dir * r * 0.64, c.dy - r * 0.46)
        ..lineTo(c.dx + dir * r * 0.64, c.dy - r * 0.64)
        ..lineTo(c.dx + dir * r * 0.5, c.dy - r * 0.64);
      canvas.drawPath(p, trace);
    }
    canvas.drawCircle(
      Offset(c.dx + r * 0.5, c.dy + r * 0.58),
      unit * 0.8,
      Paint()..color = accent.withValues(alpha: 0.85),
    );
    canvas.drawCircle(
      Offset(c.dx - r * 0.52, c.dy + r * 0.52),
      unit * 0.65,
      Paint()..color = accentAlt.withValues(alpha: 0.9),
    );
  }

  /// Расколотая кибер-маска для «RECYBERPSYCHOS»: левая половина —
  /// хромированный человеческий череп, правая — тёмный металл с неоновой
  /// оптикой и платами, между ними — рваная трещина и глитч-полосы.
  void _paintCyberGlyph(Canvas canvas, Offset c, double r) {
    final red = accent;
    final acid = Color.lerp(accentAlt, Colors.white, .21)!;

    // Разорванное неоновое кольцо позади маски — «сбой реальности».
    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.085
      ..strokeCap = StrokeCap.round
      ..color = red.withValues(alpha: 0.48 + 0.22 * intensity);
    final haloRect = Rect.fromCircle(center: c, radius: r * 0.84);
    canvas.drawArc(haloRect, -0.28, 0.92, false, halo);
    canvas.drawArc(haloRect, 1.02, 1.12, false, halo);
    canvas.drawArc(haloRect, 2.48, 0.78, false, halo);
    final haloAcid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.055
      ..color = acid.withValues(alpha: 0.55 + 0.25 * intensity);
    canvas.drawArc(haloRect, 3.55, 0.5, false, haloAcid);
    canvas.drawArc(haloRect, 4.72, 0.36, false, haloAcid);

    // Осколки, отколовшиеся от маски.
    void shard(Offset at, double size, Color color) {
      final path = Path()
        ..moveTo(at.dx, at.dy - size)
        ..lineTo(at.dx + size * 0.72, at.dy)
        ..lineTo(at.dx - size * 0.15, at.dy + size * 0.85)
        ..lineTo(at.dx - size * 0.62, at.dy - size * 0.1)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.03
          ..color = Colors.white.withValues(alpha: 0.55),
      );
    }

    shard(
      c.translate(r * 0.72, -r * 0.52),
      r * 0.12,
      red.withValues(alpha: 0.9),
    );
    shard(
      c.translate(r * 0.84, r * 0.20),
      r * 0.09,
      acid.withValues(alpha: 0.85),
    );
    shard(
      c.translate(-r * 0.80, r * 0.34),
      r * 0.10,
      red.withValues(alpha: 0.8),
    );
    shard(
      c.translate(-r * 0.62, -r * 0.66),
      r * 0.07,
      acid.withValues(alpha: 0.7),
    );

    // Силуэт головы: округлый череп, скулы, угловатая челюсть.
    Path headAt(Offset o) => Path()
      ..moveTo(o.dx, o.dy - r * 0.70)
      ..cubicTo(
        o.dx + r * 0.20,
        o.dy - r * 0.80,
        o.dx + r * 0.56,
        o.dy - r * 0.60,
        o.dx + r * 0.58,
        o.dy - r * 0.20,
      )
      ..lineTo(o.dx + r * 0.68, o.dy + r * 0.06)
      ..lineTo(o.dx + r * 0.44, o.dy + r * 0.22)
      ..lineTo(o.dx + r * 0.36, o.dy + r * 0.56)
      ..lineTo(o.dx, o.dy + r * 0.70)
      ..lineTo(o.dx - r * 0.36, o.dy + r * 0.56)
      ..lineTo(o.dx - r * 0.44, o.dy + r * 0.22)
      ..lineTo(o.dx - r * 0.68, o.dy + r * 0.06)
      ..lineTo(o.dx - r * 0.58, o.dy - r * 0.20)
      ..cubicTo(
        o.dx - r * 0.56,
        o.dy - r * 0.60,
        o.dx - r * 0.20,
        o.dy - r * 0.80,
        o.dx,
        o.dy - r * 0.70,
      )
      ..close();
    final head = headAt(c);

    // Толщина и тень: маска приподнята над тарелкой эмблемы.
    canvas.drawPath(
      headAt(c.translate(0, r * 0.12)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(
      headAt(c.translate(0, r * 0.085)),
      Paint()..color = Color.lerp(red, Colors.black, 0.72)!,
    );

    final headRect = Rect.fromCircle(center: c, radius: r * 0.72);
    canvas.save();
    canvas.clipPath(head);

    // Левая половина: холодный хром человека.
    canvas.drawRect(
      headRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: const [
            Color(0xFFF4F5FA),
            Color(0xFFB9BECD),
            Color(0xFF6C7188),
            Color(0xFF2A2D3E),
          ],
          stops: const [0.0, 0.32, 0.66, 1.0],
        ).createShader(headRect),
    );
    // Правая половина: чёрный карбон машины.
    final splitX = c.dx + r * 0.02;
    canvas.drawRect(
      Rect.fromLTRB(splitX, c.dy - r * 0.9, c.dx + r * 0.9, c.dy + r * 0.9),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Color(0xFF20222E),
            Color(0xFF0C0D15),
            Color(0xFF05060A),
          ],
        ).createShader(headRect),
    );
    // Неоновая дорожка-плата на машинной половине.
    final trace = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.045
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = acid.withValues(alpha: 0.7 + 0.25 * intensity);
    canvas.drawPath(
      Path()
        ..moveTo(c.dx + r * 0.14, c.dy + r * 0.30)
        ..lineTo(c.dx + r * 0.34, c.dy + r * 0.30)
        ..lineTo(c.dx + r * 0.42, c.dy + r * 0.42)
        ..lineTo(c.dx + r * 0.58, c.dy + r * 0.42),
      trace,
    );
    canvas.drawPath(
      Path()
        ..moveTo(c.dx + r * 0.16, c.dy + r * 0.50)
        ..lineTo(c.dx + r * 0.28, c.dy + r * 0.50),
      trace,
    );
    for (final dot in [
      Offset(c.dx + r * 0.60, c.dy + r * 0.42),
      Offset(c.dx + r * 0.30, c.dy + r * 0.30),
    ]) {
      canvas.drawCircle(dot, r * 0.05, Paint()..color = acid);
    }

    // Рваная трещина-разлом между человеком и машиной.
    final crack = Path()
      ..moveTo(c.dx + r * 0.08, c.dy - r * 0.76)
      ..lineTo(c.dx - r * 0.03, c.dy - r * 0.46)
      ..lineTo(c.dx + r * 0.07, c.dy - r * 0.34)
      ..lineTo(c.dx - r * 0.05, c.dy - r * 0.08)
      ..lineTo(c.dx + r * 0.06, c.dy + r * 0.06)
      ..lineTo(c.dx - r * 0.04, c.dy + r * 0.34)
      ..lineTo(c.dx + r * 0.05, c.dy + r * 0.50)
      ..lineTo(c.dx, c.dy + r * 0.76);
    canvas.drawPath(
      crack,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.15
        ..strokeJoin = StrokeJoin.miter
        ..color = red.withValues(alpha: 0.85)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      crack,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.065
        ..strokeJoin = StrokeJoin.miter
        ..color = Color.lerp(red, Colors.white, 0.72)!,
    );

    // Левый глаз: узкая человеческая прорезь с алым отсветом.
    final humanEye = Path()
      ..moveTo(c.dx - r * 0.52, c.dy - r * 0.08)
      ..quadraticBezierTo(
        c.dx - r * 0.33,
        c.dy - r * 0.24,
        c.dx - r * 0.14,
        c.dy - r * 0.10,
      )
      ..quadraticBezierTo(
        c.dx - r * 0.32,
        c.dy + r * 0.03,
        c.dx - r * 0.52,
        c.dy - r * 0.08,
      )
      ..close();
    canvas.drawPath(
      humanEye,
      Paint()
        ..color = red.withValues(alpha: 0.65)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(humanEye, Paint()..color = const Color(0xFF120A0E));
    canvas.drawCircle(
      Offset(c.dx - r * 0.33, c.dy - r * 0.10),
      r * 0.075,
      Paint()..color = Color.lerp(red, Colors.white, 0.45)!,
    );
    canvas.drawCircle(
      Offset(c.dx - r * 0.33, c.dy - r * 0.10),
      r * 0.032,
      Paint()..color = Colors.white,
    );

    // Правый глаз: кибернетическая оптика с прицелом.
    final optic = Offset(c.dx + r * 0.33, c.dy - r * 0.10);
    final opticGlow = Paint()
      ..color = red.withValues(alpha: 0.5 + 0.25 * intensity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawCircle(optic, r * 0.24, opticGlow);
    canvas.drawCircle(
      optic,
      r * 0.22,
      Paint()..color = const Color(0xFF06070C),
    );
    canvas.drawCircle(
      optic,
      r * 0.22,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.055
        ..color = red,
    );
    canvas.drawCircle(
      optic,
      r * 0.125,
      Paint()..color = acid.withValues(alpha: 0.95),
    );
    canvas.drawCircle(optic, r * 0.06, Paint()..color = Colors.white);
    final reticle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.04
      ..strokeCap = StrokeCap.round
      ..color = red;
    for (final (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)]) {
      canvas.drawLine(
        optic.translate(dx * r * 0.12, dy * r * 0.12),
        optic.translate(dx * r * 0.30, dy * r * 0.30),
        reticle,
      );
    }

    // Решётка рта: металлические зубы, у машины — с неоновой подсветкой.
    final teeth = Paint()
      ..strokeWidth = r * 0.075
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF8D93AA);
    final teethHot = Paint()
      ..strokeWidth = r * 0.075
      ..strokeCap = StrokeCap.round
      ..color = red.withValues(alpha: 0.7 + 0.25 * intensity);
    for (int i = 0; i < 5; i++) {
      final x = c.dx + (i - 2) * r * 0.125;
      canvas.drawLine(
        Offset(x, c.dy + r * 0.30),
        Offset(x, c.dy + r * 0.48),
        x > splitX ? teethHot : teeth,
      );
    }

    // Глянцевый блик по верхней левой скуле — металл читается объёмным.
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - r * 0.54, c.dy - r * 0.30)
        ..quadraticBezierTo(
          c.dx - r * 0.36,
          c.dy - r * 0.64,
          c.dx - r * 0.06,
          c.dy - r * 0.68,
        )
        ..quadraticBezierTo(
          c.dx - r * 0.34,
          c.dy - r * 0.46,
          c.dx - r * 0.46,
          c.dy - r * 0.20,
        )
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: 0.42),
    );
    canvas.restore();

    // Тонкий светлый контур маски.
    canvas.drawPath(
      head,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.045
        ..strokeJoin = StrokeJoin.round
        ..shader = SweepGradient(
          transform: GradientRotation(phase * 2 * math.pi),
          colors: [
            Colors.white.withValues(alpha: 0.85),
            red.withValues(alpha: 0.75),
            Colors.white.withValues(alpha: 0.25),
            acid.withValues(alpha: 0.75),
            Colors.white.withValues(alpha: 0.85),
          ],
        ).createShader(headRect),
    );

    // Глитч-полосы: цифровой сбой срывает правую половину маски.
    final glitch = Paint()
      ..color = acid.withValues(alpha: 0.4 + 0.15 * intensity);
    final glitchRed = Paint()
      ..color = red.withValues(alpha: 0.45 + 0.15 * intensity);
    canvas.save();
    canvas.clipPath(head);
    canvas.drawRect(
      Rect.fromLTWH(c.dx + r * 0.02, c.dy - r * 0.30, r * 0.86, r * 0.07),
      glitch,
    );
    canvas.drawRect(
      Rect.fromLTWH(c.dx - r * 0.10, c.dy + r * 0.10, r * 0.9, r * 0.055),
      glitchRed,
    );
    canvas.restore();
    canvas.drawRect(
      Rect.fromLTWH(c.dx + r * 0.58, c.dy - r * 0.30, r * 0.22, r * 0.07),
      glitch,
    );
    canvas.drawRect(
      Rect.fromLTWH(c.dx + r * 0.56, c.dy + r * 0.10, r * 0.18, r * 0.055),
      glitchRed,
    );
  }

  @override
  bool shouldRepaint(covariant _EmblemPainter old) =>
      old.kind != kind ||
      old.accent != accent ||
      old.accentAlt != accentAlt ||
      old.active != active ||
      old.intensity != intensity ||
      old.phase != phase;
}

/// Красивая многослойная рамка карточки: мягкий цветной ореол, тонкая
/// металлическая линия с плавным переливом (без резких скачков цвета) и
/// внутренняя стеклянная фаска. Всё идёт по одному замкнутому контуру,
/// поэтому углы не срезаются и стыков нет.
class _CardFramePainter extends CustomPainter {
  _CardFramePainter({
    required this.accent,
    required this.accentAlt,
    required this.active,
    this.intensity = 0,
    this.phase = 0,
  });

  final Color accent;
  final Color accentAlt;
  final bool active;
  final double intensity;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    const stroke = 1.6;
    const inset = stroke / 2 + 1.0;
    final frame = RRect.fromRectAndRadius(
      rect.deflate(inset),
      const Radius.circular(20 - inset),
    );
    final shaderRect = frame.outerRect;
    final i = intensity.clamp(0.0, 1.0);
    final turn = phase * 2 * math.pi;

    // Плавный монохромный перелив: все оттенки — одна и та же краска accent
    // от тёмной к белёсой и обратно. Второй цвет палитры в обводку больше не
    // подмешивается, поэтому половина рамки не перекрашивается в чужой тон.
    // Первый и последний цвет совпадают — шва при вращении нет.
    final deep = Color.lerp(accent, Colors.black, 0.12)!;
    final soft = Color.lerp(accent, Colors.white, 0.10)!;
    final bright = Color.lerp(accent, Colors.white, 0.20)!;
    final sheen = Color.lerp(accent, Colors.white, 0.27)!;
    SweepGradient sweep(double a) => SweepGradient(
      transform: GradientRotation(turn),
      colors: [
        deep.withValues(alpha: (0.78 + 0.14 * i) * a),
        accent.withValues(alpha: (0.88 + 0.10 * i) * a),
        soft.withValues(alpha: (0.92 + 0.08 * i) * a),
        bright.withValues(alpha: (0.94 + 0.06 * i) * a),
        sheen.withValues(alpha: (0.96 + 0.04 * i) * a),
        bright.withValues(alpha: (0.94 + 0.06 * i) * a),
        soft.withValues(alpha: (0.92 + 0.08 * i) * a),
        accent.withValues(alpha: (0.88 + 0.10 * i) * a),
        deep.withValues(alpha: (0.78 + 0.14 * i) * a),
      ],
      stops: const [0.0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875, 1.0],
    );

    // 1. Мягкий ореол вокруг линии: ровное цветное свечение по периметру,
    // при включении темы разгорается плавно.
    canvas.drawRRect(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke + 3.6
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0)
        ..shader = sweep(0.065 + 0.08 * i).createShader(shaderRect),
    );

    // 2. Основная линия рамки.
    canvas.drawRRect(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..shader = sweep(.51 + .12 * i).createShader(shaderRect),
    );

    // 3. Внутренняя стеклянная фаска: тонкий светлый блик сверху, гаснущий
    // книзу — рамка выглядит объёмной, а не плоской обводкой.
    final inner = RRect.fromRectAndRadius(
      rect.deflate(inset + 2.4),
      Radius.circular(20 - inset - 2.4),
    );
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.14 + 0.09 * i),
            soft.withValues(alpha: 0.08 + 0.06 * i),
            Colors.transparent,
          ],
          stops: const [0.0, 0.42, 0.78],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _CardFramePainter old) =>
      old.accent != accent ||
      old.accentAlt != accentAlt ||
      old.active != active ||
      old.intensity != intensity ||
      old.phase != phase;
}
