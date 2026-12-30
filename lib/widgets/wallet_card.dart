import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data' show Float32List;
import 'dart:ui' show PointMode;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/prefs.dart';
import '../services/profile_service.dart';
import '../utils/design_tokens.dart';
import '../utils/name_text.dart';
import '../utils/motion_prefs.dart';
import 'gift_card_3d.dart';
import 'press_scale.dart';
import 'rename_item_dialog.dart';
import 'tilt_surface.dart';

// All three surfaces use the same projection. Keep the near corners
// within the card's vertical padding even around a quarter turn.
const _cardPerspective = .00062;
double _cardHeight(double sine) => 1 - .064 * sine * sine;

// Acceleration only at the ends. Both faces and the rim pass through the
// narrowest part of the turn at the same constant angular speed.
double _cardTurn(double t) {
  const ramp = .16;
  const speed = 1 / (1 - ramp);
  if (t < ramp) return speed * t * t / (2 * ramp);
  if (t > 1 - ramp) return 1 - speed * (1 - t) * (1 - t) / (2 * ramp);
  return speed * (t - ramp / 2);
}

class WalletFlipCard extends StatefulWidget {
  const WalletFlipCard({
    super.key,
    required this.front,
    this.garland,
    this.motion,
    this.onShake,
    this.owner,
    this.accountFade,
  });
  final Animation<double>? garland;
  final Stream<dynamic>? motion;
  final VoidCallback? onShake;
  final Widget front;
  final String? owner;
  final Animation<double>? accountFade;

  @override
  State<WalletFlipCard> createState() => _WalletFlipCardState();
}

class _WalletFlipCardState extends State<WalletFlipCard>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final _flip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1290),
  );

  @override
  bool get wantKeepAlive => true;

  double _direction = 1;
  bool _back = false;
  bool _preparedBack = false;
  String _goal = 'AGYЛЁК🦊';
  bool _editing = false;
  String get _id => sha256.convert(utf8.encode(widget.owner!)).toString();

  void _restoreFace({bool switching = false}) {
    if (widget.owner == null) return;
    _goal = globalPrefs.getString('wallet_goal_$_id') ?? 'AGYЛЁК🦊';
    final target = globalPrefs.getBool('wallet_back_$_id') ?? false;
    // Never set the angle abruptly on an account change. If the destination
    // remembers the other face, use the same turn as a normal tap.
    if (_flip.isAnimating || (switching && target != _back)) {
      _preparedBack = true;
      if (target != _flip.isForwardOrCompleted) {
        // Match the angular speed at the handoff. A negative initial
        // tangent lets the card coast briefly before returning to the face.
        final distance = target ? 1 - _flip.value : _flip.value;
        final duration = Duration(
          milliseconds: (680 + 1080 * distance).round(),
        );
        final velocity = _flip.velocity * (target ? 1 : -1);
        final slope = distance < .001
            ? 0.0
            : (velocity * duration.inMilliseconds / (1000 * distance)).clamp(
                -math.min(2.2, (1 - distance) / (.22 * distance)),
                2.2,
              );
        final curve = Cubic(.22, .22 * slope, .54, 1);
        if (target) {
          _flip.animateTo(1, duration: duration, curve: curve);
        } else {
          _flip.animateBack(0, duration: duration, curve: curve);
        }
      }
      return;
    }
    _back = target;
    _preparedBack = _back;
    _flip.value = _back ? 1 : 0;
  }

  @override
  void didUpdateWidget(covariant WalletFlipCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.owner != widget.owner) {
      _restoreFace(
        switching:
            oldWidget.owner != null && !MediaQuery.disableAnimationsOf(context),
      );
    }
  }

  Future<void> _editGoal() async {
    if (_editing || _flip.isAnimating) return;
    _editing = true;
    final id = _id;
    try {
      final next = await showRenameItemDialog(
        context,
        value: _goal,
        title: 'Цель накопления',
        label: 'Название цели',
        maxLength: 25,
        showCounter: false,
        waitForExit: true,
      );
      if (!mounted ||
          widget.owner == null ||
          _id != id ||
          next == null ||
          next.isEmpty ||
          next.characters.length > 25) {
        return;
      }
      setState(() => _goal = next);
      await globalPrefs.setString('wallet_goal_$id', next);
    } finally {
      _editing = false;
    }
  }

  Widget _engraving() {
    final text = _goal.characters;
    final middle = (text.length + 1) ~/ 2;
    var split = middle;
    for (var i = middle - 2; i <= middle + 2 && i < text.length; i++) {
      if (i > 0 &&
          text.elementAt(i) == ' ' &&
          (split == middle || (i - middle).abs() < (split - middle).abs())) {
        split = i;
      }
    }
    final name = text.length <= 12
        ? _goal
        : '${text.take(split).toString().trimRight()}\n${text.skip(split).toString().trimLeft()}';
    return Center(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.owner == null ? null : _editGoal,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedSwitcher(
              layoutBuilder: (current, old) => AnimatedSize(
                duration: const Duration(milliseconds: 520),
                curve: Curves.easeInOutSine,
                clipBehavior: Clip.none,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (old.isNotEmpty)
                      Positioned.fill(child: FittedBox(fit: BoxFit.scaleDown, child: old.last)),
                    ?current,
                  ],
                ),
              ),
              duration: const Duration(milliseconds: 620),
              switchInCurve: Curves.easeInOutSine,
              switchOutCurve: Curves.easeInOutSine,
              child: RepaintBoundary(
                key: ValueKey(name),
                child: _EngravedName(name),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _restoreFace();
    _flip.addListener(() {
      final back = _flip.value >= .5;
      if (_back != back) setState(() => _back = back);
    });
  }

  bool _left = false;
  void _turn() {
    if (_flip.isAnimating) return;
    final back = _flip.isCompleted;
    if (widget.owner != null) {
      unawaited(globalPrefs.setBool('wallet_back_$_id', !back));
    }
    setState(() {
      _direction = _left != back ? -1 : 1;
      _preparedBack = true;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _flip.value = back ? 0 : 1;
    } else if (back) {
      _flip.reverse();
    } else {
      _flip.forward();
    }
  }

  @override
  void dispose() {
    _flip.dispose();
    super.dispose();
  }

  Matrix4 _facePose() {
    final turns = _cardTurn(_flip.value);
    final sine = math.sin(math.pi * turns);
    return Matrix4.identity()
      ..setEntry(3, 2, _cardPerspective)
      ..rotateY(math.pi * (turns - (_back ? 1 : 0)) * _direction)
      // Project onto the same plane as the rim before applying the outer
      // phone/press tilt. Otherwise the face moves again in the parent's Z.
      ..setEntry(1, 1, _cardHeight(sine))
      ..setEntry(2, 0, 0);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = Theme.of(context).colorScheme;
    final back = _back;
    final warming = !back && _flip.isForwardOrCompleted;
    return _GravityTilt(
      motion: widget.motion,
      onShake: widget.onShake,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (event) =>
            _left = event.localPosition.dx < context.size!.width / 2,
        onTap: _turn,
        child: PressScale(
          key: const ValueKey('wallet_metal_card'),
          artworkPerspective: true,
          pressedScale: .956,
          maxTiltAngle: .155,
          duration: const Duration(milliseconds: 390),
          releaseDuration: const Duration(milliseconds: 1120),
          curve: Curves.easeInOutSine,
          releaseCurve: Curves.easeInOutSine,
          scrollAxis: Axis.vertical,
          deferToChildPress: true,
          smoothPressOverlay: true,
          reflection: (strength, point) => AnimatedBuilder(
            animation: _flip,
            builder: (_, surface) => Transform(
              alignment: Alignment.center,
              transform: _facePose(),
              child: surface,
            ),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: TweenAnimationBuilder<Offset>(
                tween: Tween(end: point),
                duration: const Duration(milliseconds: 185),
                curve: Curves.easeOutCubic,
                builder: (_, position, _) => RepaintBoundary(
                  child: CustomPaint(painter: _CardLight(strength, position)),
                ),
              ),
            ),
          ),
          child: Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _CardEdge(_flip, _direction)),
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: _flip,
                builder: (_, face) {
                  return Transform(
                    key: const ValueKey('wallet_flip'),
                    alignment: Alignment.center,
                    transformHitTests: false,
                    transform: _facePose(),
                    child: IgnorePointer(
                      ignoring: _flip.isAnimating,
                      // The solid rim covers the face at grazing incidence.
                      // Skip rasterising a near-singular texture here.
                      child: Opacity(
                        opacity: math.cos(math.pi * _cardTurn(_flip.value)).abs() < .008
                            ? 0 : 1,
                        child: face,
                      ),
                    ),
                  );
                },
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    IgnorePointer(
                      ignoring: back,
                      child: ExcludeSemantics(
                        excluding: back,
                        child: Opacity(
                          opacity: back ? 0 : 1,
                          child: RepaintBoundary(child: widget.front),
                        ),
                      ),
                    ),
                    if (_preparedBack)
                      Positioned.fill(
                        child: Offstage(
                          offstage: !back,
                          child: RepaintBoundary(
                            key: const ValueKey('wallet_printed_back'),
                            child: Container(
                              margin: const EdgeInsets.all(8),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(Radii.lg),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    colors.secondaryContainer,
                                    Color.lerp(
                                      colors.primaryContainer,
                                      const Color(0xff8793a7),
                                      .34,
                                    )!,
                                    colors.primaryContainer,
                                    Color.lerp(
                                      colors.secondaryContainer,
                                      Colors.black,
                                      .14,
                                    )!,
                                  ],
                                  stops: const [0, .35, .63, 1],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_preparedBack)
                      Positioned.fill(
                        child: Offstage(
                          offstage: !back && !warming,
                          child: ExcludeSemantics(
                            excluding: !back,
                            child: ClipRect(
                              clipper: warming ? const _WarmPrint() : null,
                              clipBehavior: warming ? Clip.hardEdge : Clip.none,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  const IgnorePointer(
                                    child: Padding(
                                      padding: EdgeInsets.all(8),
                                      child: _CardGifts(),
                                    ),
                                  ),
                                  FadeTransition(
                                    opacity:
                                        widget.accountFade ??
                                        kAlwaysCompleteAnimation,
                                    child: KeyedSubtree(
                                      key: ValueKey(widget.owner),
                                      child: _engraving(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Positioned.fill(
                      key: ValueKey('wallet_grain'),
                      child: IgnorePointer(
                        child: Padding(
                          padding: EdgeInsets.all(8),
                          child: RepaintBoundary(
                            child: _CardInk(
                              child: CustomPaint(painter: _SatinGrain()),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.garland != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('wallet_lights'),
                        painter: _WalletLights(
                          widget.garland!,
                          _flip,
                          _direction,
                          colors,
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

class _CardEdge extends CustomPainter {
  _CardEdge(this.flip, this.direction) : super(repaint: flip);
  final Animation<double> flip;
  final double direction;
  @override
  void paint(Canvas canvas, Size size) {
    final angle = math.pi * _cardTurn(flip.value);
    final sin = math.sin(angle);
    if (sin < .001) return;
    final halfWidth = size.width / 2 - 8;
    final halfHeight = size.height / 2 - 8;
    if (halfWidth <= 0 || halfHeight <= 0) return;
    final radius = math.min(Radii.lg, math.min(halfWidth, halfHeight));
    final extent = 7.6 * sin;
    final dx = direction * math.cos(angle);
    // Project the same rounded shoulder as the face. The near side
    // passes continuously through the centre when the face changes.
    Offset project(double x, double y) {
      final depth = 1 - _cardPerspective * sin * x;
      return Offset(dx * x / depth, y * _cardHeight(sin) / depth);
    }
    final start = project(halfWidth - radius, -halfHeight);
    final top = project(halfWidth, -halfHeight + radius);
    final bottom = project(halfWidth, halfHeight - radius);
    final end = project(halfWidth - radius, halfHeight);
    final control = project(halfWidth, -halfHeight);
    const k = .55228475;
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(start.dx + k * (control.dx - start.dx), start.dy,
          top.dx, top.dy + k * (control.dy - top.dy), top.dx, top.dy)
      ..lineTo(bottom.dx, bottom.dy)
      ..cubicTo(bottom.dx, bottom.dy + k * (-control.dy - bottom.dy),
          end.dx + k * (control.dx - end.dx), end.dy, end.dx, end.dy);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = extent
      ..shader = _metal.createShader(Rect.fromCenter(
        center: Offset(top.dx, 0), width: extent, height: 1,
      )));
    canvas.restore();
  }

  static const _metal = LinearGradient(
    colors: [
      Color(0xff525969),
      Color(0xffdbdee5),
      Color(0xffa4acb9),
      Color(0xff626975),
    ],
    stops: [0, .23, .57, 1],
  );

  @override
  bool shouldRepaint(_CardEdge old) =>
      flip != old.flip || old.direction != direction;
}

class _WalletLights extends CustomPainter {
  _WalletLights(this.clock, this.flip, this.direction, this.colors)
    : super(repaint: Listenable.merge([clock, flip]));
  final Animation<double> clock, flip;
  final double direction;
  final ColorScheme colors;
  Size? _size;
  final _points = <Offset>[];
  static const _count = 32;
  static const _ice = [
    Color(0xff84eaff),
    Color(0xffb3bcff),
    Color(0xffffb3ca),
    Color(0xffffe2a1),
    Color(0xff8ef5dd),
    Color(0xffd5efff),
    Color(0xffd6b7ff),
    Color(0xff93ceff),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide <= 8) return;
    final center = size.center(Offset.zero);
    if (_size != size) {
      _size = size;
      final path = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            (Offset.zero & size).deflate(4),
            const Radius.circular(Radii.lg),
          ),
        );
      final metric = path.computeMetrics().first;
      _points.clear();
      for (var i = 0; i < _count; i++) {
        _points.add(
          metric.getTangentForOffset(metric.length * i / _count)!.position -
              center,
        );
      }
    }
    final turn = _cardTurn(flip.value);
    final angle = turn * math.pi * direction;
    final dx = math.cos(angle);
    final depth = math.sin(angle);
    // As the top and bottom bulbs converge, blend into one rim glow.
    // The projected positions remain continuous through both directions.
    final spread = (dx.abs() / .52).clamp(0.0, 1.0);
    final separate = spread * spread * (3 - 2 * spread);
    final height = _cardHeight(depth);
    final wave = clock.value * 2 * math.pi;
    final paint = Paint();
    final night = colors.brightness == Brightness.dark;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (separate < 1) {
      final half = size.width / 2 - 8;
      final near = 1 / (1 - _cardPerspective * depth.abs() * half);
      final x = dx * direction * half * near;
      final h = (size.height / 2 - Radii.lg) * near * height;
      final intensity = (1 - separate) * (.93 + .07 * math.cos(wave));
      final line = Paint()
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            for (final c in const [0xff92dfff, 0xffc7bfff, 0xffffe2bf, 0xff83ede0])
              Color(c).withValues(alpha: .32 * intensity),
          ],
        ).createShader(Rect.fromLTRB(x - 1, -h, x + 1, h));
      canvas.drawLine(Offset(x, -h), Offset(x, h), line..strokeWidth = 5);
    }
    for (final (i, p) in _points.indexed) {
      final side = (p.dx.abs() / (size.width / 2)).clamp(0.0, 1.0);
      final glow = separate + (1 - separate) * .32 * side * side * side;
      if (glow < .015) continue;
      final z = 1 / (1 - _cardPerspective * depth * p.dx);
      final dot = Offset(p.dx * dx, p.dy * height) * z;
      final light =
          .5 +
          .32 * math.sin(wave - 4 * math.pi * i / _count) +
          .18 * math.cos(wave * 2 + i * .79);
      final radius = (1.45 + .72 * light) * z;
      final tint = Color.lerp(
        _ice[i % _ice.length],
        night ? Colors.white : const Color(0xff375286),
        night ? .24 * light : .27 - .14 * light,
      )!;
      canvas.drawCircle(
        dot,
        radius * 2.7,
        paint..color = tint.withValues(alpha: glow * (.035 + .038 * light)),
      );
      canvas.drawCircle(
        dot,
        radius * 1.65,
        paint..color = tint.withValues(alpha: glow * (.09 + .06 * light)),
      );
      canvas.drawCircle(
        dot,
        radius,
        paint..color = tint.withValues(alpha: glow * (.51 + .29 * light)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WalletLights old) =>
      old.clock != clock ||
      old.flip != flip ||
      old.direction != direction ||
      old.colors != colors;
}

/// Manual, local tally only. It never submits or approves a payment.
class DailyDeals extends StatefulWidget {
  const DailyDeals({super.key, required this.owner, this.clock = DateTime.now});
  final String owner;
  final DateTime Function() clock;

  @override
  State<DailyDeals> createState() => _DailyDealsState();
}

class _DailyDealsState extends State<DailyDeals> with WidgetsBindingObserver {
  late String _key;
  late int _day;
  late int _count;
  Timer? _midnight;
  Timer? _tapLock;
  final _labels = <int, Offset>{};
  final _bursts = <int, ({int step, Offset origin})>{};
  int _serial = 0;

  int _date(DateTime now) => now.year * 10000 + now.month * 100 + now.day;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didUpdateWidget(DailyDeals oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.owner != widget.owner) _load();
  }

  void _load() {
    final now = widget.clock();
    _day = _date(now);
    _key = 'daily_deals_${sha256.convert(utf8.encode(widget.owner))}';
    final stored = globalPrefs.getInt(_key) ?? 0;
    _count = stored ~/ 10 == _day ? (stored % 10).clamp(0, 3).toInt() : 0;
    _labels.clear();
    _bursts.clear();
    _tapLock?.cancel();
    _midnight?.cancel();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), () => setState(_load));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(_load);
  }

  @override
  void dispose() {
    _tapLock?.cancel();
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _mark(Offset position) {
    if (_date(widget.clock()) != _day) _load();

    if (_tapLock?.isActive ?? false) return;
    _tapLock = Timer(const Duration(milliseconds: 420), () {});
    setState(() {
      _labels.clear();
      _count = (_count + 1) % 4;
      if (_count != 0) _labels[_count] = position;
      if (!MotionPrefs.shouldReduceMotion &&
          !MediaQuery.disableAnimationsOf(context)) {
        _bursts[++_serial] = (step: _count, origin: position);
      }
    });
    unawaited(globalPrefs.setInt(_key, _day * 10 + _count));
  }

  Widget _spark(int step, int i, double phase, Offset origin, double width) {
    const sets = [
      ['🎆', '🪩', '🥂', '🎇', '🏆'],
      ['🌟', '🎈', '✨', '🫧'],
      ['🎁', '💫', '🪅', '🎀'],
      ['🎊', '🥳', '🎉', '👑', '🔥'],
    ];
    final symbols = sets[step];
    final t = ((phase - .022 * (i % 4)) / .93).clamp(0.0, 1.0);
    final drift = Curves.easeOutCubic.transform(t);
    final x =
        origin.dx +
        (12 + (width - 24) * ((i * 7 + step * 3) % 10) / 9 - origin.dx) * drift;
    final y = origin.dy - (265 + 36.0 * (i % 4)) * t + 246 * t * t;
    return Positioned(
      left: x - 11,
      top: y - 11,
      child: Opacity(
        opacity: .73 * math.sin(math.pi * t),
        child: Transform.rotate(
          angle: (i.isEven ? 1 : -1) * (.18 + .65 * t),
          child: Transform.scale(
            scale: .58 + .46 * drift,
            child: Text(
              symbols[i % symbols.length],
              textScaler: TextScaler.noScaling,
              style: const TextStyle(fontSize: 20, height: 1.1),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (_, constraints) {
        final width = constraints.maxWidth;
        return Semantics(
          label: _count == 3 ? 'Сбросить сделки' : 'Отметить сделку за сегодня',
          value: '$_count из 3',
          button: true,
          onTap: () => _mark(Offset(width / 2, 24)),
          child: GestureDetector(
            key: const ValueKey('deals_strip'),
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (details) => _mark(details.localPosition),
            child: SizedBox(
              height: 48,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: width,
                      height: 25,
                      color: colors.onPrimaryContainer.withValues(alpha: .12),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          AnimatedFractionallySizedBox(
                            duration: Duration(milliseconds: reduced ? 0 : 940),
                            curve: Curves.easeInOutSine,
                            alignment: Alignment.centerLeft,
                            widthFactor: _count / 3,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                color: const Color(0xdc09090c),
                              ),
                            ),
                          ),
                          Row(
                            children: [
                              for (var i = 1; i <= 3; i++)
                                Expanded(
                                  child: Center(
                                    child: AnimatedOpacity(
                                      duration: Duration(
                                        milliseconds: reduced ? 0 : 480,
                                      ),
                                      curve: Curves.easeInOutSine,
                                      opacity: i <= _count ? 1 : 0,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          child: TiltLabel(
                                            stable: true,
                                            child: Text(
                                              '$i сделка',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelMedium
                                                  ?.copyWith(
                                                    color: const Color(
                                                      0xcaffffff,
                                                    ),
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          for (final step in [1, 2])
                            Positioned(
                              left: width * step / 3 - .6,
                              width: 1.2,
                              top: 0,
                              bottom: 0,
                              child: ColoredBox(
                                color: colors.primaryContainer.withValues(
                                  alpha: .55,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  for (final burst in _bursts.entries)
                    Positioned.fill(
                      key: ValueKey((_day, burst.key, 'spark')),
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(
                              burst.value.step == 0
                                  ? 'deal_reset_celebration'
                                  : 'deal_celebration_${burst.value.step}',
                            ),
                            tween: Tween(begin: 0, end: 1),
                            duration: const Duration(milliseconds: 1600),
                            onEnd: () =>
                                setState(() => _bursts.remove(burst.key)),
                            builder: (_, t, _) => Stack(
                              clipBehavior: Clip.none,
                              children: [
                                for (
                                  int i = 0;
                                  i <
                                      (burst.value.step == 0
                                          ? 10
                                          : 4 + burst.value.step);
                                  i++
                                )
                                  _spark(
                                    burst.value.step,
                                    i,
                                    t,
                                    burst.value.origin,
                                    width,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  for (final entry in _labels.entries)
                    Positioned(
                      key: ValueKey((_day, entry.key)),
                      left: (entry.value.dx - 48).clamp(
                        0.0,
                        math.max(0.0, width - 96),
                      ),
                      width: 96,
                      top: entry.value.dy - 14,
                      child: IgnorePointer(
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: 1),
                          duration: const Duration(milliseconds: 1350),
                          onEnd: () =>
                              setState(() => _labels.remove(entry.key)),
                          builder: (_, t, child) => Opacity(
                            opacity:
                                Curves.easeOutSine.transform(
                                  (t * 5).clamp(0, 1),
                                ) *
                                (1 -
                                    Curves.easeInOut.transform(
                                      ((t - .61) / .39).clamp(0, 1),
                                    )),
                            child: Transform.translate(
                              offset: Offset(
                                0,
                                reduced
                                    ? -38
                                    : -44 * Curves.easeOutBack.transform(t),
                              ),
                              child: Transform.scale(
                                scale: reduced
                                    ? 1
                                    : .55 +
                                          .45 *
                                              Curves.easeOutBack.transform(
                                                (t * 3).clamp(0, 1),
                                              ),
                                child: child,
                              ),
                            ),
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xdc09090c),
                              border: Border.all(
                                color: colors.primary.withValues(alpha: .25),
                              ),
                              borderRadius: BorderRadius.circular(99),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x35000000),
                                  blurRadius: 9,
                                ),
                              ],
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: TiltLabel(
                                stable: true,
                                child: Text(
                                  '${entry.key} сделка',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(
                                        color: const Color(0xcaffffff),
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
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
      },
    );
  }
}

class _CardLight extends CustomPainter {
  const _CardLight(this.strength, this.point);
  final double strength;
  final Offset point;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(
      bounds.deflate(.8),
      const Radius.circular(Radii.lg),
    );
    final axis = point.dx * .36 + point.dy * .23;
    final band = LinearGradient(
      begin: Alignment(-1.6 + axis, -1),
      end: Alignment(1.6 + axis, 1),
      colors: [
        Colors.transparent,
        Colors.white.withValues(alpha: .030 + strength * .044),
        Colors.transparent,
        Colors.white.withValues(alpha: .032 + strength * .061),
        Colors.transparent,
      ],
      stops: const [0, .24, .42, .62, .96],
    );
    canvas.drawRRect(shape, Paint()..shader = band.createShader(bounds));
    final rim = SweepGradient(
      transform: GradientRotation(axis * .39),
      colors: [
        const Color(0x3078869b),
        Colors.white.withValues(alpha: .24 + .16 * strength),
        const Color(0x287a8298),
        const Color(0x3078869b),
        Colors.white.withValues(alpha: .23 + .16 * strength),
        const Color(0x287a8298),
        const Color(0x3078869b),
      ],
      stops: const [0, .10, .22, .45, .60, .74, 1],
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = rim.createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_CardLight old) =>
      old.strength != strength || old.point != point;
}

// Let the static artwork paint into its own caches before the edge.
// A zero clip keeps even transparent fronts completely free of reverse ink.
class _WarmPrint extends CustomClipper<Rect> {
  const _WarmPrint();
  @override
  Rect getClip(Size size) => Rect.zero;
  @override
  bool shouldReclip(_WarmPrint oldClipper) => false;
}

// Only transparent, static ink is cached. The live gradient, rim, reflections,
// sensor transform and user data never enter this texture.
class _CardInk extends StatefulWidget {
  const _CardInk({super.key, required this.child});
  final Widget child;
  @override
  State<_CardInk> createState() => _CardInkState();
}

class _CardInkState extends State<_CardInk> {
  final _ink = SnapshotController(allowSnapshotting: true);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Theme.of(context);
    MediaQuery.textScalerOf(context);
    MediaQuery.devicePixelRatioOf(context);
    _ink.clear();
  }

  @override
  void dispose() {
    _ink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SnapshotWidget(controller: _ink, autoresize: true, child: widget.child);
}

class _CardGifts extends StatelessWidget {
  const _CardGifts();

  @override
  Widget build(BuildContext context) {
    final profile = ProfileService();
    return ListenableBuilder(
      listenable: profile,
      builder: (_, _) {
        final gifts = profile.favoriteGifts
            .take(ProfileService.maxFavoriteGifts)
            .toList();
        if (gifts.isEmpty) return const SizedBox.shrink();
        return ExcludeSemantics(
          child: _CardInk(
            key: ValueKey(gifts.map((g) => (g.id, g.icon, g.rarity)).join('|')),
            child: Opacity(
              opacity: .80,
              child: Stack(
                children: [
                  for (final (i, gift) in gifts.indexed)
                    Align(
                      key: ValueKey('wallet_artifact_${gift.id}'),
                      alignment: _spots[i].$1,
                      child: Transform.rotate(
                        angle: _spots[i].$2,
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: _cuts[i],
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xff74808b),
                                Color(0xffedf0ee),
                                Color(0xff909eaa),
                                Color(0xfffaf9f4),
                              ],
                              stops: [0, .28, .66, 1],
                            ),
                            shadows: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: .15),
                                offset: const Offset(0, 1),
                                blurRadius: 1.4,
                              ),
                            ],
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(2.2),
                            child: ArtifactEmblem(
                              giftId: gift.id,
                              icon: gift.icon,
                              color: gift.rarity.color,
                              activeColorOverride: gift.rarity.color,
                              isFavorite: false,
                              size: _spots[i].$3,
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
      },
    );
  }

  static const _cuts = <ShapeBorder>[
    StarBorder.polygon(sides: 6, pointRounding: .42),
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
    StarBorder(
      points: 8,
      innerRadiusRatio: .87,
      pointRounding: .55,
      valleyRounding: .44,
    ),
    StarBorder.polygon(sides: 5, pointRounding: .52),
    ContinuousRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(30)),
    ),
  ];
  static const _spots = [
    (Alignment(-.81, -.77), -.30, 40.0),
    (Alignment(.65, .87), .24, 39.0),
    (Alignment(.90, -.59), .39, 34.0),
    (Alignment(-.54, .75), -.17, 33.0),
    (Alignment(.16, -.90), -.09, 36.0),
  ];
}

class _SatinGrain extends CustomPainter {
  const _SatinGrain();

  // Two batches of independent lines. No path tessellation at each new
  // projection scale and no random generation in the paint loop.
  static final _grain = List.generate(2, (layer) {
    final rand = math.Random(654 + layer);
    final points = Float32List(800 * 4);
    for (var i = 0; i < points.length; i += 4) {
      points[i] = rand.nextDouble();
      points[i + 1] = rand.nextDouble();
      points[i + 2] = points[i] + (1 + rand.nextDouble() * 7) / 340;
      points[i + 3] = points[i + 1] - .35 / 190;
    }
    return points;
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final ink = Paint()..style = PaintingStyle.stroke;
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(Radii.lg),
      ),
    );
    canvas.scale(size.width, size.height);
    ink.strokeWidth = .55 / size.height;
    canvas.drawRawPoints(
      PointMode.lines,
      _grain[0],
      ink..color = const Color(0x10ffffff),
    );
    canvas.drawRawPoints(
      PointMode.lines,
      _grain[1],
      ink..color = const Color(0x0d152238),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SatinGrain oldDelegate) => false;
}

class _GravityTilt extends StatefulWidget {
  const _GravityTilt({required this.child, required this.motion, this.onShake});
  final VoidCallback? onShake;
  final Widget child;
  final Stream<dynamic>? motion;
  @override
  State<_GravityTilt> createState() => _GravityTiltState();
}

class _GravityTiltState extends State<_GravityTilt>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _channel = EventChannel('agysha/wallet_gravity');
  StreamSubscription<dynamic>? _stream;
  final _pose = ValueNotifier(Offset.zero);
  Offset _goal = Offset.zero;
  late final Ticker _frames;
  Duration _last = Duration.zero;
  bool _enabled = false;
  bool _covered = false;
  bool _inactive = false;

  @override
  void initState() {
    super.initState();
    _frames = createTicker(_step);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        (widget.motion != null || (!kIsWeb && Platform.isAndroid)) &&
        !MediaQuery.disableAnimationsOf(context);
    // Keep the sensor reference across wallet dialogs. Native registration
    // restarts only after a real background transition or leaving the route.
    _covered =
        !(ModalRoute.isCurrentOf(context) ?? true) ||
        !TickerMode.valuesOf(context).enabled;
    _sync(WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync(state);

  void _sync(AppLifecycleState? state) {
    _inactive = state != AppLifecycleState.resumed;
    if ((!_enabled && widget.onShake == null) ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_stream?.cancel());
      _stream = null;
      _frames.stop();
      _pose.value = _goal = Offset.zero;
      return;
    }
    if (_covered || _inactive) {
      _frames.stop();
      return;
    }
    _stream ??= (widget.motion ?? _channel.receiveBroadcastStream()).listen(
      _sample,
      onError: (Object _) {},
    );
  }

  void _sample(dynamic data) {
    if (!mounted || _covered || _inactive) return;
    if (data == 'shake') {
      widget.onShake?.call();
      return;
    }
    if (!_enabled ||
        data is! List ||
        data.length != 2 ||
        !data.every((v) => v is num && v.isFinite)) {
      return;
    }
    // Fast response near neutral, continuous roll-off at strong angles.
    double tilt(num value, double limit, double gain) =>
        limit * math.atan(value * gain) * 2 / math.pi;
    final next = Offset(
      tilt(data[0] as num, .39, 5.7),
      tilt(data[1] as num, .48, 6.3),
    );
    if ((next - _goal).distanceSquared < .000012 &&
        (_frames.isActive || (next - _pose.value).distanceSquared < .000012)) {
      return;
    }
    _goal = next;
    if (!_frames.isActive) {
      _last = Duration.zero;
      _frames.start();
    }
  }

  // One continuous low-pass filter. A new sensor packet never restarts easing.
  void _step(Duration time) {
    final dt = (time - _last).inMicroseconds.clamp(0, 50000);
    _last = time;
    final delta = _goal - _pose.value;
    if (delta.distanceSquared < .000001) {
      _frames.stop();
      _pose.value = _goal;
    } else {
      _pose.value += delta * (1 - math.exp(-dt / 78000));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_stream?.cancel());
    _frames.dispose();
    _pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Offset>(
    valueListenable: _pose,
    child: RepaintBoundary(child: widget.child),
    builder: (_, p, child) => Transform(
      key: const ValueKey('wallet_motion'),
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..setEntry(3, 2, .001)
        ..rotateX(p.dy)
        ..rotateY(-p.dx),
      child: child,
    ),
  );
}

// Rasterize just the metal lettering, never the wallet or its contents.
// All bevels and foil share one sampling grid at every angle.
class _EngravedName extends StatelessWidget {
  const _EngravedName(this.name);
  final String name;

  @override
  Widget build(BuildContext context) {
    final face = Theme.of(context).textTheme.headlineMedium!.copyWith(
      fontWeight: FontWeight.w900,
      fontStyle: FontStyle.italic,
      letterSpacing: 1.6,
      fontFamilyFallback: const ['Noto Color Emoji'],
      color: Colors.white,
    );
    return _CardInk(
      // Bake the translucent bevel into the cached ink. Applying opacity
      // outside the texture made the GPU blend another layer on every tilt.
      child: Opacity(
        opacity: .87,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Stack(
            children: [
              ExcludeSemantics(
                child: RichText(
                  textAlign: TextAlign.center,
                  textScaler: MediaQuery.textScalerOf(context),
                  text: nameSpan(
                    name,
                    face.copyWith(
                      color: Colors.transparent,
                      shadows: const [
                        Shadow(
                          color: Color(0x70041121),
                          offset: Offset(.6, 2.8),
                          blurRadius: 2.5,
                        ),
                        Shadow(
                          color: Color(0xb22a3443),
                          offset: Offset(.4, 1.8),
                        ),
                        Shadow(
                          color: Color(0xd94e5b6d),
                          offset: Offset(.2, 1.0),
                        ),
                        Shadow(
                          color: Color(0xdcffffff),
                          offset: Offset(-.4, -.85),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              ShaderMask(
                blendMode: BlendMode.modulate,
                shaderCallback: (rect) => LinearGradient(
                  begin: const Alignment(-.35, -1),
                  end: const Alignment(.35, 1),
                  colors: Theme.of(context).brightness == Brightness.dark
                      ? const [
                          Color(0xee273343),
                          Color(0xbb96a2b3),
                          Color(0xddedf2fa),
                          Color(0xff737e8c),
                          Color(0xcfd9e0ea),
                        ]
                      : const [
                          Color(0xdd344156),
                          Color(0xcc798391),
                          Color(0xdd26354c),
                          Color(0xaa546271),
                          Color(0xdd8c99a9),
                        ],
                  stops: const [0, .38, .51, .64, 1],
                ).createShader(rect),
                child: Text.rich(nameSpan(name, face), textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
