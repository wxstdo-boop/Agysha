import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Render text and its backing together, with a fixed source grid during motion.
/// Layout, hit tests and semantics still use the original Transform matrix.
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
        pixelRatio: View.of(context).devicePixelRatio,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTiltSurface renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.pixelRatio = View.of(context).devicePixelRatio;
  }
}

class RenderTiltSurface extends RenderTransform {
  RenderTiltSurface({
    required super.transform,
    super.alignment,
    super.textDirection,
    super.transformHitTests,
    required this._pixelRatio,
  }) : _moving = _samples(transform);

  // The perspective branch is reserved for artwork without labels.
  static bool _samples(Matrix4 pose) =>
      MatrixUtils.getAsTranslation(pose) == null && pose.entry(3, 2) == 0;

  bool _moving;

  @override
  bool get alwaysNeedsCompositing => _moving && child != null;

  @override
  set transform(Matrix4 value) {
    final moving = _samples(value);
    if (_moving != moving) {
      _moving = moving;
      markNeedsCompositingBitsUpdate();
    }
    super.transform = value;
  }

  double _pixelRatio;
  set pixelRatio(double value) {
    if (_pixelRatio == value) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  // Never vary resolution with the angle or pressure. Limit the cost for
  // full-screen panels, where a 2x source would require a very large texture.
  double get _resolution {
    final pixels = size.width * size.height * _pixelRatio * _pixelRatio;
    final longest = size.longestSide * _pixelRatio;
    if (pixels <= 400000 && longest <= 1920) return 2;
    if (pixels <= 700000 && longest <= 2560) return 1.5;
    return 1;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final surface = child;
    if (surface == null || !_moving || size.isEmpty) {
      super.paint(context, offset);
      return;
    }

    final resolution = _resolution;
    final source = Matrix4.diagonal3Values(resolution, resolution, 1);
    final pose = Matrix4.identity();
    applyPaintTransform(surface, pose);
    // The source is flat. Only the projected x/y coordinates belong in the
    // image sampler. Keeping z rotation here can force a 3D sampling path.
    final sampler = Matrix4.identity();
    for (final row in const [0, 1, 3]) {
      sampler.setEntry(row, 0, pose.entry(row, 0) / resolution);
      sampler.setEntry(row, 1, pose.entry(row, 1) / resolution);
      sampler.setEntry(row, 3, pose.entry(row, 3));
    }
    final filter = layer is ImageFilterLayer
        ? layer! as ImageFilterLayer
        : ImageFilterLayer();
    filter
      ..offset = offset
      ..imageFilter = ui.ImageFilter.matrix(
        sampler.storage,
        filterQuality: FilterQuality.medium,
      );
    layer = filter;
    // Keep glyph positions local to the same origin even at fractional
    // offsets. Apply motion and downsampling in one pass over the whole word.
    context.pushLayer(
      filter,
      (inner, origin) {
        inner.pushTransform(
          surface.needsCompositing,
          origin,
          source,
          (ctx, at) => ctx.paintChild(surface, at),
        );
      },
      Offset.zero,
      childPaintBounds: MatrixUtils.transformRect(source, surface.paintBounds),
    );
  }
}
