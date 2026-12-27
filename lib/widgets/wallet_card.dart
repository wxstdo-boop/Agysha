import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import '../services/prefs.dart';
import '../utils/design_tokens.dart';
import 'press_scale.dart';

class WalletFlipCard extends StatefulWidget {
  const WalletFlipCard({super.key, required this.front});
  final Widget front;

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

  void _turn() {
    final back = _flip.status == AnimationStatus.forward || _flip.isCompleted;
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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _turn,
      child: AnimatedBuilder(
        animation: _flip,
        child: RepaintBoundary(child: widget.front),
        builder: (_, front) {
          final t = Curves.easeInOutSine.transform(_flip.value);
          final back = t >= .5;
          final angle = math.pi * (back ? t - 1 : t);
          return Transform(
            alignment: Alignment.center,
            transformHitTests: false,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .00095)
              ..rotateY(angle),
            child: PressScale(
              key: const ValueKey('wallet_metal_card'),
              artworkPerspective: true,
              pressedScale: .956,
              maxTiltAngle: .155,
              duration: const Duration(milliseconds: 390),
              releaseDuration: const Duration(milliseconds: 830),
              curve: Curves.easeInOutSine,
              releaseCurve: Curves.easeInOutSine,
              scrollAxis: Axis.vertical,
              deferToChildPress: true,
              smoothPressOverlay: true,
              reflection: (strength, point) => Padding(
                padding: const EdgeInsets.all(8),
                child: TweenAnimationBuilder<Offset>(
                  tween: Tween<Offset>(
                    begin: Offset.zero,
                    end: point * strength,
                  ),
                  duration: const Duration(milliseconds: 1280),
                  curve: Curves.easeOutSine,
                  builder: (_, light, _) => CustomPaint(
                    painter: _CardLight(
                      strength,
                      light + Offset(math.sin(t * math.pi) * .52, 0),
                    ),
                  ),
                ),
              ),
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  IgnorePointer(
                    ignoring: back || _flip.isAnimating,
                    child: ExcludeSemantics(
                      excluding: back,
                      child: Opacity(opacity: back ? 0 : 1, child: front),
                    ),
                  ),
                  if (back)
                    Positioned.fill(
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
                        child: Text(
                          'AGYЛЁК🦊',
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w900,
                                fontStyle: FontStyle.italic,
                                letterSpacing: 1.5,
                                color: colors.onPrimaryContainer.withValues(
                                  alpha: .48,
                                ),
                                shadows: const [
                                  Shadow(
                                    color: Color(0x74ffffff),
                                    offset: Offset(0, 1),
                                  ),
                                  Shadow(
                                    color: Color(0x35001028),
                                    offset: Offset(0, -1),
                                  ),
                                ],
                              ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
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
  final _labels = <int, Offset>{};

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
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _mark(Offset position) {
    if (_date(widget.clock()) != _day) _load();

    setState(() {
      if (_count == 3) {
        _count = 0;
        _labels.clear();
      } else {
        _labels[++_count] = position;
      }
    });
    unawaited(globalPrefs.setInt(_key, _day * 10 + _count));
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
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      width: width,
                      height: 11,
                      color: colors.onPrimaryContainer.withValues(alpha: .12),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          AnimatedFractionallySizedBox(
                            duration: Duration(
                              milliseconds: reduced ? 0 : 1120,
                            ),
                            curve: Curves.easeInOutSine,
                            alignment: Alignment.centerLeft,
                            widthFactor: _count / 3,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(9),
                                gradient: LinearGradient(
                                  colors: [
                                    colors.primary,
                                    colors.tertiary,
                                    colors.primary,
                                  ],
                                ),
                              ),
                            ),
                          ),
                          for (final step in [1, 2])
                            Positioned(
                              left: width * step / 3 - 1,
                              width: 2,
                              top: 0,
                              bottom: 0,
                              child: ColoredBox(
                                color: colors.primaryContainer.withValues(
                                  alpha: .83,
                                ),
                              ),
                            ),
                        ],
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
                              color: colors.inverseSurface.withValues(
                                alpha: .78,
                              ),
                              borderRadius: BorderRadius.circular(18),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x35000000),
                                  blurRadius: 9,
                                ),
                              ],
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Text(
                                '${entry.key} сделка',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.labelLarge
                                    ?.copyWith(color: colors.onInverseSurface),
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
        Colors.white.withValues(alpha: .035 + strength * .045),
        Colors.transparent,
        Colors.white.withValues(alpha: .035 + strength * .08),
        Colors.transparent,
      ],
      stops: const [0, .24, .42, .62, .96],
    );
    canvas.drawRRect(shape, Paint()..shader = band.createShader(bounds));
    final rim = SweepGradient(
      transform: GradientRotation(axis * .39),
      colors: [
        const Color(0x3078869b),
        Colors.white.withValues(alpha: .42 + .30 * strength),
        const Color(0x287a8298),
        const Color(0x3078869b),
        Colors.white.withValues(alpha: .4 + .32 * strength),
        const Color(0x287a8298),
        const Color(0x3078869b),
      ],
      stops: const [0, .10, .22, .45, .60, .74, 1],
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = rim.createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_CardLight old) =>
      old.strength != strength || old.point != point;
}
