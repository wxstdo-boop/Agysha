import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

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
  static const double _avatarRadius = 48;
  double get _flight => PerfPrefs.active ? .68 : .84;
  static const double _baseSecondsPerTurn = 14;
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
    _scheduleReconcile();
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
        .clamp(550, 17000)
        .toInt();
    _orbit
        .animateTo(
          _goal,
          duration: Duration(milliseconds: millis),
          curve: Curves.easeInOutSine,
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final reach = math.max(0.0, math.min(102.0, width / 2 - _token));
      return AnimatedBuilder(
        animation: _orbit,
        child: SizedBox(
          key: const ValueKey('profile_gift_orbit_subject'),
          width: width,
          child: widget.content,
        ),
        builder: (_, child) {
          final back = <Widget>[];
          final front = <Widget>[];
          for (final gift in widget.gifts) {
            final phase = (_orbit.value + _lanes[gift.id]!) * 2 * math.pi;
            final depth = math.sin(phase);
            final x = reach * math.cos(phase);
            // The orbit is slanted and dips farther at the front. It passes
            // over the name near the bottom, but across the real photo behind.
            final z = depth * depth;
            final frontDip = depth > 0 ? 24 * z : 0.0;
            final lift = 44 * depth + 12 * z + frontDip + x * .11;
            final scale = .94 + .16 * depth;
            final distance = Offset(x, lift).distance;
            // Put the z seam beyond the avatar silhouette. In extremely
            // narrow layouts, overlap at the seam fades to zero instead.
            final seam = math.min(
              1.0,
              math.max(depth.abs() * 5, (distance - _avatarRadius) / _token),
            ).clamp(0.0, 1.0).toDouble();
            final nameFade = ((lift - 47) / 11).clamp(0.0, 1.0).toDouble();
            final alpha = ((.86 + .13 * depth) * seam * (1 - .52 * nameFade))
                .clamp(0.0, 1.0).toDouble();
            final overPhoto = distance < _avatarRadius + 10;
            final overName = lift > 43 && x.abs() < width * .31;
            // The camera edit affordance lies at the bottom right of the
            // photo. These targets and the name retain pointer priority.
            final overCamera = (Offset(x, lift) - const Offset(34, 34))
                .distance < 28;
            (depth < 0 ? back : front).add(
              Positioned(
                key: ValueKey('orbit_bubble_${gift.id}'),
                left: width / 2 - _token / 2,
                top: widget.avatarCenterY - _token / 2,
                width: _token,
                height: _token,
                child: Transform.translate(
                  offset: Offset(x, lift),
                  child: Transform.scale(
                    scale: scale,
                    child: IgnorePointer(
                      ignoring: overPhoto || overName || overCamera ||
                          alpha < .45,
                      child: Opacity(
                        opacity: alpha,
                        child: Listener(
                          onPointerDown: _grab,
                          onPointerUp: _release,
                          onPointerCancel: _release,
                          child: gift.child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
          return Stack(
            key: const ValueKey('profile_gift_orbit_scene'),
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              Positioned.fill(child: widget.background),
              ...back,
              child!,
              ...front,
            ],
          );
        },
      );
    },
  );
}
