import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        LayerHandle,
        OpacityLayer,
        PaintingContext,
        PipelineOwner,
        RenderObject,
        RenderObjectVisitor,
        RenderProxyBox,
        RenderRepaintBoundary,
        TransformLayer;
import 'package:material_ui/material_ui.dart';

import '../services/prefs.dart';
import '../utils/motion_prefs.dart';
import '../utils/perf_prefs.dart';
import 'online_dot.dart' show statusDropFlow;

/// Small, bounded displacement shared by the avatar and each NFT sprite.
/// The easing is analytic (no delayed animation), so reversing the scroll
/// never causes a catch-up frame. Reduced motion keeps the original layout.
double _profileScrollFloatOffset(ScrollController? scroll) {
  if (scroll == null ||
      scroll.positions.length != 1 ||
      MotionPrefs.shouldReduceMotion) {
    return 0;
  }
  final y = scroll.offset;
  return 18 * y / math.sqrt(120 * 120 + y * y);
}

/// Signed, continuous deformation of the avatar. The magnitude is shared
/// by its blur so the outline and content cannot fall out of phase.
/// Unlike NFT and status drops, the avatar never repeats a scroll cycle.
double profileAvatarDropAmount(double offset) =>
    offset / math.sqrt(106 * 106 + offset * offset);

/// A curved mask draws the sides
/// inward and the coloured rim flows past the image into a liquid tip.
class ProfileDrop extends StatelessWidget {
  const ProfileDrop({
    super.key,
    required this.scroll,
    required this.child,
    required this.color,
    this.photoRadius,
    this.downwardOnPositiveScroll = false,
  });
  final double? photoRadius;

  /// The avatar stretches down on forward scroll; NFT drops retain the
  /// original upward-facing tip.
  final bool downwardOnPositiveScroll;
  final ScrollController scroll;
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedBuilder(
      animation: Listenable.merge([scroll, MotionPrefs.enabled]),
      child: RepaintBoundary(child: child),
      builder: (_, child) {
        final y =
            !disabled &&
                !MotionPrefs.shouldReduceMotion &&
                scroll.positions.length == 1
            ? scroll.offset
            : 0.0;
        // Аватар остаётся вытянутым до обратной прокрутки. У NFT свой цикл.
        final amount = downwardOnPositiveScroll
            ? profileAvatarDropAmount(y)
            : -y.sign * statusDropFlow(y);
        final radius = photoRadius;
        final shape = _LiquidOutline(amount, downwardOnPositiveScroll);
        // Fill the tip with actual photo pixels. Keep the centre pinned
        // and the upper edge nearly stationary as the lower edge flows.
        final t = amount.abs();
        final image = radius == null
            ? child
            : Transform(
                alignment: Alignment.center,
                transform:
                    Matrix4.diagonal3Values(
                      1 + .06 * t,
                      1 + (downwardOnPositiveScroll ? .30 : .21) * t,
                      1,
                    )..setEntry(
                      3,
                      1,
                      -(downwardOnPositiveScroll ? .30 : .195) *
                          amount /
                          radius,
                    ),
                child: child,
              );
        return CustomPaint(
          foregroundPainter: _LiquidRim(shape, color, photo: radius != null),
          child: ClipPath(
            clipper: shape,
            // The orbit emblem extends outside its circular rim. Even a
            // subpixel scroll during a hold used to crop the petals.
            clipBehavior: radius == null || amount == 0 ? Clip.none : Clip.antiAlias,
            child: image,
          ),
        );
      },
    );
  }
}

class _LiquidOutline extends CustomClipper<Path> {
  const _LiquidOutline(this.amount, this.avatar);
  final bool avatar;
  final double amount;

  @override
  Path getClip(Size size) {
    final t = amount.abs();
    final r = size.shortestSide / 2;
    // Плечо сначала расплывается, затем образуется округлое утолщение.
    // Две кубические кривые стыкуются по общей касательной.
    final wave = math.sin(math.pi * t);
    final w = r * (1 - .10 * t + .055 * wave);
    final end = r * (1 + (avatar ? .8 : .49) * t);
    final lobe = r * (.7071 - .27 * t + .035 * wave);
    final middle = end * (.7071 + .014 * t);
    final dx = r * (.1875 - .27 * t);
    final dy = r * (.1875 - .045 * t);
    final path = Path()
      ..moveTo(0, -r)
      ..cubicTo(.552 * w, -r, w, -.552 * r, w, 0)
      ..cubicTo(w, r * (.265 + .43 * t), lobe + dx, middle - dy, lobe, middle)
      ..cubicTo(lobe - dx, middle + dy, r * (.265 + .035 * t), end, 0, end)
      ..cubicTo(
        -r * (.265 + .035 * t),
        end,
        -lobe + dx,
        middle + dy,
        -lobe,
        middle,
      )
      ..cubicTo(-lobe - dx, middle - dy, -w, r * (.265 + .43 * t), -w, 0)
      ..cubicTo(-w, -.552 * r, -.552 * w, -r, 0, -r)
      ..close();
    return path.transform(
      (Matrix4.identity()
            ..translateByDouble(size.width / 2, size.height / 2, 0, 1)
            ..scaleByDouble(1, amount < 0 ? -1 : 1, 1, 1))
          .storage,
    );
  }

  @override
  bool shouldReclip(_LiquidOutline old) =>
      amount != old.amount || avatar != old.avatar;
}

class _LiquidRim extends CustomPainter {
  const _LiquidRim(this.shape, this.color, {required this.photo});
  final bool photo;
  final _LiquidOutline shape;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = shape.amount.abs();
    if (t == 0) return;
    final path = shape.getClip(size);
    final down = shape.amount > 0;
    final tint = LinearGradient(
      begin: down ? Alignment.topCenter : Alignment.bottomCenter,
      end: down ? Alignment.bottomCenter : Alignment.topCenter,
      colors: [
        color.withValues(alpha: 0),
        color.withValues(alpha: .08 * t),
        color.withValues(alpha: (photo ? .20 : .9) * t),
        Color.lerp(
          color,
          Colors.white,
          .38,
        )!.withValues(alpha: (photo ? .34 : .58) * t),
      ],
      stops: const [0, .62, .80, 1],
    );
    canvas.drawPath(
      path,
      Paint()..shader = tint.createShader(path.getBounds()),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Color.lerp(
          color,
          Colors.white,
          .52,
        )!.withValues(alpha: .8 * t),
    );
  }

  @override
  bool shouldRepaint(_LiquidRim old) =>
      photo != old.photo ||
      shape.amount != old.shape.amount ||
      color != old.color;
}

/// Paint-only transform of the profile avatar, aura and camera as one
/// cached child. It does not rebuild or lay out their subtree on scroll.
class ProfileScrollFloat extends StatelessWidget {
  const ProfileScrollFloat({
    super.key,
    required this.scroll,
    required this.child,
  });

  final ScrollController? scroll;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final controller = scroll;
    if (controller == null ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return child;
    }
    return AnimatedBuilder(
      animation: Listenable.merge([controller, MotionPrefs.enabled]),
      child: child,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, _profileScrollFloatOffset(controller)),
        child: child,
      ),
    );
  }
}

class ProfileOrbitGift {
  const ProfileOrbitGift({required this.id, required this.child});

  final String id;
  final Widget child;
}

/// The orbit moves and fades an already-composited image of the decal. In
/// particular the 1,900 grain fibres and blurred shadow aren't rasterized
/// again whenever a moving transform misses the renderer's raster cache.
/// The live press/tilt and hit target stay outside this artwork widget.
class ProfileOrbitArtwork extends StatefulWidget {
  const ProfileOrbitArtwork({super.key, required this.child});

  final Widget child;

  @override
  State<ProfileOrbitArtwork> createState() => _ProfileOrbitArtworkState();
}

class _ProfileOrbitArtworkState extends State<ProfileOrbitArtwork> {
  // 30 dp token + 16 dp on every edge for the unchanged shadow. At 6x
  // a sprite is at most 372 x 372 (541 KiB); the profile has at most five.
  static const _extent = 62.0;
  static Future<void> _captureQueue = Future<void>.value();
  ui.Image? _image;
  double _ratio = 0;
  int _revision = 0;
  bool _queued = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Headroom for the existing orbit's maximum 1.10x scale. Align the
    // requested dimensions to device pixels without cropping a fuzzy edge.
    final ratio = (MediaQuery.devicePixelRatioOf(context) * 1.56).clamp(
      1.0,
      6.0,
    );
    final targetRatio = (_extent * ratio).ceil() / _extent;
    if (_ratio == targetRatio) return;
    _ratio = targetRatio;
    _revision++;
    _queued = false;
    final old = _image;
    _image = null;
    if (old != null) {
      // The old RawImage still exists until this build is committed.
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  void _recognizePaint(RenderRepaintBoundary boundary) {
    if (_queued || _image != null) return;
    _queued = true;
    final revision = _revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Several gifts can become visible the same frame. Keep at most one
      // raster request in flight so they don't burst on profile entry.
      _captureQueue = _captureQueue.then<void>((_) async {
        if (!mounted || revision != _revision || !boundary.attached) return;
        try {
          final image = await boundary.toImage(pixelRatio: _ratio);
          if (!mounted || revision != _revision) {
            image.dispose();
            return;
          }
          setState(() => _image = image);
        } catch (_) {
          // A platform with no snapshot support still has the original
          // vector artwork; do not retry an expensive failing capture.
        }
      });
    });
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: OverflowBox(
          minWidth: _extent,
          maxWidth: _extent,
          minHeight: _extent,
          maxHeight: _extent,
          child: image == null
              ? _OrbitArtworkBoundary(
                  onPainted: _recognizePaint,
                  child: Center(child: widget.child),
                )
              : RawImage(
                  image: image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                  isAntiAlias: true,
                ),
        ),
      ),
    );
  }
}

/// Ask for a snapshot only once the decal has really painted. A rear decal
/// can begin outside the viewport or fully transparent on a narrow screen.
class _OrbitArtworkBoundary extends SingleChildRenderObjectWidget {
  const _OrbitArtworkBoundary({required this.onPainted, required super.child});

  final ValueChanged<RenderRepaintBoundary> onPainted;

  @override
  _RenderOrbitArtworkBoundary createRenderObject(BuildContext context) =>
      _RenderOrbitArtworkBoundary(onPainted);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderOrbitArtworkBoundary renderObject,
  ) {
    renderObject.onPainted = onPainted;
  }
}

class _RenderOrbitArtworkBoundary extends RenderRepaintBoundary {
  _RenderOrbitArtworkBoundary(this.onPainted);

  ValueChanged<RenderRepaintBoundary> onPainted;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    onPainted(this);
  }
}

/// Smooth flights separated by idle rests around the profile avatar.
/// Depth changes paint
/// order, not a separate fake fade: the rear pass is behind the real avatar.
class ProfileGiftOrbit extends StatefulWidget {
  const ProfileGiftOrbit({
    super.key,
    required this.gifts,
    required this.background,
    required this.content,
    required this.avatarCenterY,
    this.scroll,
  });

  final List<ProfileOrbitGift> gifts;
  final Widget background;
  final Widget content;
  final double avatarCenterY;
  final ScrollController? scroll;

  static const phasePref = 'profile_gift_orbit_v1';

  @override
  State<ProfileGiftOrbit> createState() => _ProfileGiftOrbitState();
}

class _ProfileGiftOrbitState extends State<ProfileGiftOrbit>
    with SingleTickerProviderStateMixin, MotionAwareRepeat {
  static const double _token = 30;
  double get _flight => PerfPrefs.active ? .68 : .84;
  static const double _baseSecondsPerTurn = 22.5;
  static const _restDuration = Duration(seconds: 6);
  final _rearMask = ValueNotifier<int>(0);
  late final AnimationController _orbit;
  late double _goal;
  final _lanes = <String, double>{};
  final _departing = <String, ProfileOrbitGift>{};
  final _arriving = <String>{};
  List<ProfileOrbitGift> get _scene => [...widget.gifts, ..._departing.values];
  final _contacts = <int>{};
  String? _lastSaved;
  Timer? _restTimer;
  bool _routeVisible = true;
  bool _reduceForMedia = false;
  bool _reconcileScheduled = false;

  @override
  void initState() {
    super.initState();
    final initial = _restore();
    _orbit = AnimationController.unbounded(
      value: initial,
      // A bounded transition finishes and goes idle. The shared decorative
      // clock's idle cut-off would strand it at full speed halfway through.
      vsync: this,
    );
    _goal = initial + _flight;
    _syncLanes();
    _syncDepthOrder();
    _orbit.addListener(_syncDepthOrder);
    watchMotion();
  }

  double _restore() {
    try {
      final stored = globalPrefs.getString(ProfileGiftOrbit.phasePref);
      if (stored == null) return 0;
      final data = jsonDecode(stored);
      if (data is! List || data.length != 2) return 0;
      final turns = data[0];
      final lanes = data[1];
      if (lanes is Map) {
        for (final entry in lanes.entries) {
          final id = entry.key;
          final value = entry.value;
          if (id is String && value is num && value.isFinite) {
            _lanes[id] = value.toDouble() % 1;
          }
        }
      }
      return turns is num && turns.isFinite ? turns.toDouble() % 1 : 0;
    } catch (_) {
      // The preference is optional (e.g. before app bootstrap in previews).
      return 0;
    }
  }

  void _save() {
    if (widget.gifts.isEmpty) return;
    final value = jsonEncode([_orbit.value % 1, _lanes]);
    if (value == _lastSaved) return;
    try {
      unawaited(
        globalPrefs
            .setString(ProfileGiftOrbit.phasePref, value)
            .then<void>((_) {}, onError: (Object _) {}),
      );
      _lastSaved = value;
    } catch (_) {
      // A missing prefs instance should not interfere with the profile.
    }
  }

  void _syncLanes() {
    final ids = _scene.map((gift) => gift.id).toSet();
    if (ids.isEmpty) {
      _lanes.clear();
      return;
    }
    _lanes.removeWhere((id, _) => !ids.contains(id));
    for (final id in ids) {
      if (_lanes.containsKey(id)) continue;
      _lanes[id] = _nextLane();
    }
  }

  double _nextLane() {
    if (_lanes.isEmpty) return .035;
    // Keep occupied lanes fixed. A newly favorited NFT takes the largest
    // gap rather than bumping every existing bubble along the orbit.
    final spots = _lanes.values.toList()..sort();
    var maxGap = 0.0;
    var midpoint = 0.0;
    for (var i = 0; i < spots.length; i++) {
      final next = i + 1 == spots.length ? spots.first + 1 : spots[i + 1];
      final gap = next - spots[i];
      if (gap > maxGap) {
        maxGap = gap;
        midpoint = spots[i] + gap / 2;
      }
    }
    return midpoint % 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceForMedia = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _routeVisible = ModalRoute.isCurrentOf(context) ?? true;
    onMotionChanged();
  }

  @override
  void didUpdateWidget(covariant ProfileGiftOrbit oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.gifts.map((g) => g.id).toSet();
    final prior = oldWidget.gifts.map((g) => g.id).toSet();
    _arriving.retainAll(next);
    _arriving.addAll(next.difference(prior));
    _departing.removeWhere((id, _) => next.contains(id));
    for (final gift in oldWidget.gifts) {
      if (!next.contains(gift.id)) _departing[gift.id] = gift;
    }
    if (_reduceForMedia || MotionPrefs.shouldReduceMotion) {
      _departing.clear();
      _arriving.clear();
    }
    if (widget.gifts.isEmpty) {
      _contacts.clear();
      _pausePlayback();
    } else if (oldWidget.gifts.isEmpty) {
      _goal = _orbit.value + _flight;
    }
    _syncLanes();
    _syncDepthOrder();
    _scheduleReconcile();
  }

  void _syncDepthOrder() {
    var mask = 0;
    final scene = _departing.isEmpty ? widget.gifts : _scene;
    for (var i = 0; i < scene.length; i++) {
      final phase = (_orbit.value + _lanes[scene[i].id]!) % 1;
      if (phase > .5) mask |= 1 << i;
    }
    _rearMask.value = mask;
  }

  // Finite NFT flights are profile content, not ambient background. The
  // background freeze and its idle clock must not cancel the next flight.
  bool get _playbackAllowed =>
      !motionPaused &&
      !_reduceForMedia &&
      _routeVisible &&
      widget.gifts.isNotEmpty;

  void _cancelRest() {
    _restTimer?.cancel();
    _restTimer = null;
  }

  void _pausePlayback() {
    _cancelRest();
    _orbit.stop();
  }

  @override
  void onMotionChanged() {
    if (_playbackAllowed) {
      _scheduleReconcile();
    } else {
      _pausePlayback();
      _save();
    }
  }

  void _scheduleReconcile() {
    if (_reconcileScheduled) return;
    _reconcileScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reconcileScheduled = false;
      if (mounted) _syncPlayback();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _syncPlayback({double initialSpeed = 0}) {
    if (!_playbackAllowed) {
      _pausePlayback();
      _save();
      return;
    }
    if (_orbit.isAnimating || _restTimer != null) return;
    if (_contacts.isNotEmpty) {
      _orbit.animateWith(_HeldOrbit(_orbit.value, initialSpeed));
      return;
    }
    final remaining = _goal - _orbit.value;
    if (remaining <= .0001) {
      _save();
      // A real idle period: no ticker, and no elapsed time to catch up on
      // after a route change, pointer hold or return from the background.
      _restTimer = Timer(_restDuration, () {
        _restTimer = null;
        if (!mounted || !_playbackAllowed || _contacts.isNotEmpty) return;
        _goal = _orbit.value + _flight;
        _syncPlayback();
      });
      return;
    }
    final millis = (remaining * _baseSecondsPerTurn * 1000)
        .round()
        .clamp(750, 23000)
        .toInt();
    _orbit
        .animateTo(
          _goal,
          duration: Duration(milliseconds: millis),
          curve: _OrbitEase(
            (initialSpeed * millis / (1000 * remaining)).clamp(0.0, 2.0),
          ),
        )
        .then<void>((_) {
          if (mounted) _syncPlayback();
        });
  }

  void _grab(PointerDownEvent event) {
    _contacts.add(event.pointer);
    if (_contacts.length != 1) return;
    final speed = _orbit.velocity;
    _pausePlayback();
    _syncPlayback(initialSpeed: speed);
  }

  void _release(PointerEvent event) {
    if (!_contacts.remove(event.pointer) || _contacts.isNotEmpty) return;
    final speed = _orbit.velocity;
    _orbit.stop();
    if (_goal - _orbit.value < .04) _goal = _orbit.value + _flight;
    _syncPlayback(initialSpeed: speed);
  }

  @override
  void dispose() {
    _cancelRest();
    _save();
    _orbit.dispose();
    _rearMask.dispose();
    super.dispose();
  }

  Widget _visibility(ProfileOrbitGift gift) {
    final id = gift.id;
    final leaving = _departing.containsKey(id);
    return IgnorePointer(
      ignoring: leaving,
      child: TweenAnimationBuilder<double>(
        tween: Tween(
          begin: _arriving.contains(id) ? 0 : 1,
          end: leaving ? 0 : 1,
        ),
        duration: Duration(milliseconds: leaving ? 380 : 510),
        curve: Curves.easeInOutSine,
        onEnd: () {
          _arriving.remove(id);
          if (!mounted || !_departing.containsKey(id)) return;
          setState(() {
            _departing.remove(id);
            _lanes.remove(id);
            _syncDepthOrder();
          });
        },
        child: gift.child,
        builder: (_, progress, child) => Opacity(
          opacity: progress,
          child: Transform.scale(
            scale: .58 + .42 * progress + .1 * math.sin(progress * math.pi),
            child: child,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final reach = math.max(0.0, math.min(102.0, width / 2 - _token));
      final tokens = [
        for (final gift in _scene)
          Positioned(
            key: ValueKey('orbit_bubble_${gift.id}'),
            left: width / 2 - _token / 2,
            top: widget.avatarCenterY - _token / 2,
            width: _token,
            height: _token,
            child: _OrbitProjection(
              turns: _orbit,
              lane: _lanes[gift.id]!,
              reach: reach,
              sceneWidth: width,
              scroll: _reduceForMedia ? null : widget.scroll,
              child: RepaintBoundary(
                child: Listener(
                  onPointerDown: _grab,
                  onPointerUp: _release,
                  onPointerCancel: _release,
                  child: _visibility(gift),
                ),
              ),
            ),
          ),
      ];
      final background = Positioned.fill(child: widget.background);
      return ValueListenableBuilder<int>(
        valueListenable: _rearMask,
        child: SizedBox(
          key: const ValueKey('profile_gift_orbit_subject'),
          width: width,
          child: RepaintBoundary(child: widget.content),
        ),
        builder: (_, rear, child) => Stack(
          key: const ValueKey('profile_gift_orbit_scene'),
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            background,
            for (var i = 0; i < tokens.length; i++)
              if ((rear & (1 << i)) != 0) tokens[i],
            child!,
            for (var i = 0; i < tokens.length; i++)
              if ((rear & (1 << i)) == 0) tokens[i],
          ],
        ),
      );
    },
  );
}

// Zero speed and acceleration at both ends, including a resumed flight.
double _smootherStep(double value) {
  final t = value.clamp(0.0, 1.0).toDouble();
  return t * t * t * (10 + t * (-15 + 6 * t));
}

class _HeldOrbit extends Simulation {
  _HeldOrbit(this.start, this.speed);
  final double start, speed;
  static const drift = .006;
  static const decay = 6.0;

  @override
  double x(double time) =>
      start +
      drift * time +
      (speed - drift) * (1 - math.exp(-decay * time)) / decay;
  @override
  double dx(double time) => drift + (speed - drift) * math.exp(-decay * time);
  @override
  bool isDone(double time) => false;
}

class _OrbitEase extends Curve {
  const _OrbitEase(this.slope);
  final double slope;
  @override
  double transformInternal(double t) {
    final u = 1 - t;
    return _smootherStep(t) + slope * t * u * u * u * (1 + 3 * t);
  }
}

class _OrbitProjection extends SingleChildRenderObjectWidget {
  const _OrbitProjection({
    required this.turns,
    required this.lane,
    required this.reach,
    required this.sceneWidth,
    required this.scroll,
    required super.child,
  });

  final Animation<double> turns;
  final double lane;
  final double reach;
  final double sceneWidth;
  final ScrollController? scroll;

  @override
  _RenderOrbitProjection createRenderObject(BuildContext context) =>
      _RenderOrbitProjection(this);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderOrbitProjection renderObject,
  ) => renderObject.configure(this);
}

/// At each frame only this 30 dp sprite's transform and alpha are changed.
/// The avatar, title, background and emblem subtrees do not rebuild or lay
/// out. The scene stack reorders keyed children only when a sprite crosses
/// the depth seam, and retained sprite layers keep the artwork paint cached.
class _RenderOrbitProjection extends RenderProxyBox {
  _RenderOrbitProjection(this._config) {
    _sync();
  }

  _OrbitProjection _config;
  final _matrix = Matrix4.identity();
  // TransformLayer compares matrices in its setter. Keep two independent
  // matrices so we never mutate the object currently owned by the layer.
  Matrix4 _paintMatrix = Matrix4.identity();
  Offset _paintOrigin = Offset.zero;
  final _transformLayer = LayerHandle<TransformLayer>();
  final _opacityLayer = LayerHandle<OpacityLayer>();
  int _alpha = 0;
  bool _interactive = false;

  void configure(_OrbitProjection next) {
    if (attached && next.turns != _config.turns) {
      _config.turns.removeListener(_sync);
      next.turns.addListener(_sync);
    }
    if (attached && next.scroll != _config.scroll) {
      _config.scroll?.removeListener(_sync);
      next.scroll?.addListener(_sync);
    }
    _config = next;
    _sync();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _config.turns.addListener(_sync);
    _config.scroll?.addListener(_sync);
    MotionPrefs.enabled.addListener(_sync);
    _sync();
  }

  @override
  void detach() {
    _config.turns.removeListener(_sync);
    _config.scroll?.removeListener(_sync);
    MotionPrefs.enabled.removeListener(_sync);
    super.detach();
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    _opacityLayer.layer = null;
    super.dispose();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  // The retained transform can move a gift outside its original 30px
  // slot without triggering layout. Reserve the entire swept paint area.
  @override
  Rect get paintBounds => Rect.fromLTRB(
    -_config.reach - 8, -66, size.width + _config.reach + 8, size.height + 120,
  );

  void _sync() {
    const radius = 48.0;
    const token = 30.0;
    final phase = (_config.turns.value + _config.lane) * 2 * math.pi;
    final depth = math.sin(phase);
    final x = _config.reach * math.cos(phase);
    final z = depth * depth;
    final frontDip = depth > 0 ? 24 * z : 0.0;
    final lift = 44 * depth + 12 * z + frontDip + x * .11;
    final scale = .94 + .16 * depth;
    final distanceSquared = x * x + lift * lift;
    // Changing depth must never hide a token for a single frame on
    // narrow headers. Occlusion is provided by the actual avatar layer.
    final scrollLift = _profileScrollFloatOffset(_config.scroll);
    // The name remains on the layout plane; only avatar and NFT artwork
    // drift together. Keep the existing fade and fade relative to
    // the name's actual location rather than the translated avatar plane.
    final nameFade = _smootherStep((lift + scrollLift - 43) / 29);
    // A tilted/pressed avatar exposes a few pixels of the rear sprite.
    // Fade it under the resting silhouette using orbital distance alone,
    // independently of the gesture and without removing its retained layer.
    final rear = _smootherStep(-depth * 3);
    final reveal = _smootherStep((math.sqrt(distanceSquared) - 40) / 28);
    final coverage = 1 - .995 * rear * (1 - reveal);
    final alpha = (.89 + .08 * depth) * (1 - .24 * nameFade) * coverage;
    final overPhoto = distanceSquared < (radius + 10) * (radius + 10);
    final dx = x - 34;
    final dy = lift - 34;
    final overCamera = dx * dx + dy * dy < 28 * 28;
    final interactive =
        !((depth < 0 && (overPhoto || overCamera)) || alpha < .45);
    final semanticsMoved =
        interactive &&
        WidgetsBinding.instance.platformDispatcher.semanticsEnabled;
    if (_interactive != interactive || semanticsMoved) {
      markNeedsSemanticsUpdate();
    }
    _interactive = interactive;
    final wasVisible = _alpha != 0;
    _alpha = (alpha * 255).round().clamp(0, 255).toInt();
    final center = token * .5;
    _matrix
      ..setIdentity()
      ..translateByDouble(x + center, lift + scrollLift + center, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-center, -center, 0, 1);
    if (wasVisible != (_alpha != 0)) {
      // Only a fully hidden/visible edge can change the layer tree.
      markNeedsPaint();
      return;
    }
    if (_alpha == 0) return;
    final transformLayer = _transformLayer.layer;
    final opacityLayer = _opacityLayer.layer;
    if (transformLayer == null || opacityLayer == null) {
      markNeedsPaint();
      return;
    }
    // The animation ticker already schedules the frame. Updating retained
    // layer properties lets the compositor reuse the display lists instead
    // of repainting the full profile card alongside the live music ring.
    final previous = transformLayer.transform!;
    // Same pivot as PaintingContext.pushTransform, which receives the
    // origin of this render box in its nearest repaint boundary.
    _paintMatrix
      ..setIdentity()
      ..translateByDouble(_paintOrigin.dx, _paintOrigin.dy, 0, 1)
      ..multiply(_matrix)
      ..translateByDouble(-_paintOrigin.dx, -_paintOrigin.dy, 0, 1);
    if (_paintMatrix != previous) {
      transformLayer.transform = _paintMatrix;
      _paintMatrix = previous;
    }
    opacityLayer.alpha = _alpha;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || _alpha == 0) return;
    _paintOrigin = offset;
    _transformLayer.layer = context.pushTransform(
      true,
      offset,
      _matrix,
      _paintAlpha,
      oldLayer: _transformLayer.layer,
    );
  }

  void _paintAlpha(PaintingContext context, Offset offset) {
    _opacityLayer.layer = context.pushOpacity(
      offset,
      _alpha,
      super.paint,
      oldLayer: _opacityLayer.layer,
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!_interactive) return false;
    return result.addWithPaintTransform(
      transform: _matrix,
      position: position,
      hitTest: (result, point) => super.hitTest(result, position: point),
    );
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    transform.multiply(_matrix);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_interactive) super.visitChildrenForSemantics(visitor);
  }
}
