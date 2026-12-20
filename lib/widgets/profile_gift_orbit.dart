import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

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
        TransformLayer;
import 'package:material_ui/material_ui.dart';

import '../services/prefs.dart';
import '../utils/ambient_loop.dart' show decorFrozenChanges;
import '../utils/motion_prefs.dart';
import '../utils/perf_prefs.dart';

class ProfileOrbitGift {
  const ProfileOrbitGift({required this.id, required this.child});

  final String id;
  final Widget child;
}

/// One bounded, finite orbit around the profile avatar. Depth changes paint
/// order, not a separate fake fade: the rear pass is behind the real avatar.
class ProfileGiftOrbit extends StatefulWidget {
  const ProfileGiftOrbit({
    super.key,
    required this.gifts,
    required this.background,
    required this.content,
    required this.avatarCenterY,
  });

  final List<ProfileOrbitGift> gifts;
  final Widget background;
  final Widget content;
  final double avatarCenterY;

  static const phasePref = 'profile_gift_orbit_v1';

  @override
  State<ProfileGiftOrbit> createState() => _ProfileGiftOrbitState();
}

class _ProfileGiftOrbitState extends State<ProfileGiftOrbit>
    with SingleTickerProviderStateMixin, MotionAwareRepeat {
  static const double _token = 30;
  double get _flight => PerfPrefs.active ? .68 : .84;
  static const double _baseSecondsPerTurn = 22.5;
  final _rearMask = ValueNotifier<int>(0);
  late final AnimationController _orbit;
  late double _goal;
  final _lanes = <String, double>{};
  final _contacts = <int>{};
  String? _lastSaved;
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
    decorFrozenChanges.addListener(onMotionChanged);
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
        globalPrefs.setString(ProfileGiftOrbit.phasePref, value).then<void>(
          (_) {},
          onError: (Object _) {},
        ),
      );
      _lastSaved = value;
    } catch (_) {
      // A missing prefs instance should not interfere with the profile.
    }
  }

  void _syncLanes() {
    final ids = widget.gifts.map((gift) => gift.id).toSet();
    if (ids.isEmpty) return;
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
    _scheduleReconcile();
  }

  @override
  void didUpdateWidget(covariant ProfileGiftOrbit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.gifts.isNotEmpty && oldWidget.gifts.isEmpty) {
      _goal = _orbit.value + _flight;
    }
    _syncLanes();
    _syncDepthOrder();
    _scheduleReconcile();
  }

  void _syncDepthOrder() {
    var mask = 0;
    for (var i = 0; i < widget.gifts.length; i++) {
      final phase = (_orbit.value + _lanes[widget.gifts[i].id]!) % 1;
      if (phase > .5) mask |= 1 << i;
    }
    _rearMask.value = mask;
  }

  @override
  void onMotionChanged() {
    if (motionPaused || decorFrozenChanges.value) {
      _orbit.stop();
      _save();
    } else {
      _scheduleReconcile();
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

  void _syncPlayback() {
    if (motionPaused ||
        decorFrozenChanges.value ||
        _reduceForMedia ||
        widget.gifts.isEmpty) {
      _orbit.stop();
      _save();
      return;
    }
    if (_contacts.isNotEmpty || _orbit.isAnimating) return;
    final remaining = _goal - _orbit.value;
    if (remaining <= .0001) {
      _save();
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
          curve: const _OrbitEase(),
        )
        .then<void>((_) {
          if (mounted) _save();
        });
  }

  void _grab(PointerDownEvent event) {
    _contacts.add(event.pointer);
    // Keep the tap target under the finger while long-press/3D runs.
    _orbit.stop();
  }

  void _release(PointerEvent event) {
    _contacts.remove(event.pointer);
    _syncPlayback();
  }

  @override
  void dispose() {
    _save();
    decorFrozenChanges.removeListener(onMotionChanged);
    _orbit.dispose();
    _rearMask.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final reach = math.max(0.0, math.min(102.0, width / 2 - _token));
      final tokens = [
        for (final gift in widget.gifts)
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
              child: RepaintBoundary(
                child: Listener(
                  onPointerDown: _grab,
                  onPointerUp: _release,
                  onPointerCancel: _release,
                  child: gift.child,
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

class _OrbitEase extends Curve {
  const _OrbitEase();

  @override
  double transformInternal(double t) => _smootherStep(t);
}

class _OrbitProjection extends SingleChildRenderObjectWidget {
  const _OrbitProjection({
    required this.turns,
    required this.lane,
    required this.reach,
    required this.sceneWidth,
    required super.child,
  });

  final Animation<double> turns;
  final double lane;
  final double reach;
  final double sceneWidth;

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
    _config = next;
    _sync();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _config.turns.addListener(_sync);
    _sync();
  }

  @override
  void detach() {
    _config.turns.removeListener(_sync);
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
    // Fade softly at narrow seams. The product avoids the sharp derivative
    // change of max(depth, distance). The normal-width seam stays opaque.
    final seamDistance = _smootherStep(
      (math.sqrt(distanceSquared) - radius) / token,
    );
    final seamDepth = _smootherStep(depth.abs() * 5);
    final seam = 1 - (1 - seamDepth) * (1 - seamDistance);
    final nameFade = _smootherStep((lift - 43) / 29);
    final alpha = (.86 + .13 * depth) * seam * (1 - .52 * nameFade);
    final overPhoto = distanceSquared < (radius + 10) * (radius + 10);
    final overName = lift > 43 && x.abs() < _config.sceneWidth * .31;
    final dx = x - 34;
    final dy = lift - 34;
    final overCamera = dx * dx + dy * dy < 28 * 28;
    final interactive = !(overPhoto || overName || overCamera || alpha < .45);
    final semanticsMoved =
        interactive && WidgetsBinding.instance.platformDispatcher.semanticsEnabled;
    if (_interactive != interactive || semanticsMoved) {
      markNeedsSemanticsUpdate();
    }
    _interactive = interactive;
    final wasVisible = _alpha != 0;
    _alpha = (alpha * 255).round().clamp(0, 255).toInt();
    final centerOffset = token * .5 * (1 - scale);
    _matrix
      ..setIdentity()
      ..translateByDouble(x + centerOffset, lift + centerOffset, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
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
