import 'package:material_ui/material_ui.dart';

/// Native bouncing edges with direct tracking after a pause and bounded
/// release momentum. In particular, the inherited iOS 3.5dp threshold does
/// not discard the first small finger movement after a pause; this is
/// independent of overscroll stretch and animation duration.
class SteadyScrollPhysics extends BouncingScrollPhysics {
  const SteadyScrollPhysics({super.parent});

  @override
  SteadyScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      SteadyScrollPhysics(parent: buildParent(ancestor));

  @override
  double get dragStartDistanceMotionThreshold => 0;

  @override
  double get maxFlingVelocity => 2600;

  // Consecutive flicks shouldn't compound the velocity beyond the cap.
  // Never slow down the finger-following part of the gesture.
  @override
  double carriedMomentum(double existingVelocity) =>
      super.carriedMomentum(existingVelocity).clamp(-450.0, 450.0).toDouble();
}
