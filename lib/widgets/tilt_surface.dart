import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The label, icons and chrome share one transform. Never move the face to
/// a separate ImageFilterLayer: viewport clips can lose the entire face.
class TiltSurface extends Transform {
  const TiltSurface({
    super.key,
    required super.transform,
    super.alignment = Alignment.center,
    super.transformHitTests,
    required super.child,
  });

  @override
  RenderTiltSurface createRenderObject(BuildContext context) =>
      RenderTiltSurface(
        transform: transform,
        alignment: alignment,
        textDirection: Directionality.maybeOf(context),
        transformHitTests: transformHitTests,
      );
}

class RenderTiltSurface extends RenderTransform {
  RenderTiltSurface({
    required super.transform,
    super.alignment,
    super.textDirection,
    super.transformHitTests,
  });

  // Painting is synchronous. An icon inside a tilting card must never
  // multiply the size of the parent's intermediate canvas a second time.
  static bool _sampling = false;

  // If a list viewport or rounded panel clips the enlarged source, draw
  // directly instead. A clipped source cannot recover its missing pixels.
  bool _fitsClip(Canvas canvas, Offset offset) {
    final clip = canvas.getLocalClipBounds();
    final expanded = Rect.fromCenter(
      center: size.center(offset),
      width: size.width * 2 + 2,
      height: size.height * 2 + 2,
    );
    return clip.contains(expanded.topLeft) &&
        clip.contains(expanded.bottomRight);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final surface = child;
    if (surface == null) return;
    final pose = Matrix4.identity();
    applyPaintTransform(surface, pose);
    // Keep the actual 3D pose for geometry and perspective artwork. For a
    // flat face (z=0), its exact x/y projection lets the engine antialias
    // the live glyphs on the same canvas as the rest of the control.
    if (MatrixUtils.getAsTranslation(pose) != null ||
        pose.entry(3, 0) != 0 ||
        pose.entry(3, 1) != 0 ||
        pose.entry(3, 2) != 0) {
      super.paint(context, offset);
      return;
    }
    pose
      ..setEntry(0, 2, 0)
      ..setEntry(1, 2, 0)
      ..setEntry(2, 0, 0)
      ..setEntry(2, 1, 0)
      ..setEntry(2, 2, 1)
      ..setEntry(2, 3, 0);
    if (!_sampling &&
        !needsCompositing &&
        !size.isEmpty &&
        size.width <= 360 &&
        size.height <= 96 &&
        _fitsClip(context.canvas, offset)) {
      // A leaf paints synchronously on one canvas. Keep both the source and
      // output centred in the visible control, even far down a scrolled list.
      layer = null;
      final mid = size.center(Offset.zero) - offset;
      final center =
          offset + Offset(mid.dx.roundToDouble(), mid.dy.roundToDouble());
      final source = Matrix4.identity()
        ..translateByDouble(center.dx, center.dy, 0, 1)
        ..scaleByDouble(2, 2, 1, 1)
        ..translateByDouble(-center.dx, -center.dy, 0, 1);
      final sampler = pose.clone()
        ..translateByDouble(center.dx, center.dy, 0, 1)
        ..scaleByDouble(.5, .5, 1, 1)
        ..translateByDouble(-center.dx, -center.dy, 0, 1);
      final canvas = context.canvas;
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      canvas.saveLayer(
        MatrixUtils.transformRect(source, surface.paintBounds).inflate(4),
        Paint()
          ..imageFilter = ui.ImageFilter.matrix(
            sampler.storage,
            filterQuality: FilterQuality.medium,
          ),
      );
      canvas.transform(source.storage);
      _sampling = true;
      try {
        context.paintChild(surface, Offset.zero);
      } finally {
        _sampling = false;
        canvas.restore();
        canvas.restore();
      }
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      pose,
      (ctx, at) => ctx.paintChild(surface, at),
      oldLayer: layer as TransformLayer?,
    );
  }
}
