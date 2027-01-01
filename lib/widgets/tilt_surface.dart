import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The label, icons and chrome share one transform. Never move the face to
/// a separate ImageFilterLayer: viewport clips can lose the entire face.
class TiltSurface extends Transform {
  const TiltSurface({
    super.key,
    required super.transform,
    this.sharedPress = false,
    this.liquid = false,
    this.samplingQuality = FilterQuality.medium,
    super.alignment = Alignment.center,
    super.transformHitTests,
    required super.child,
  });

  final bool sharedPress;
  final bool liquid;
  final FilterQuality samplingQuality;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTiltSurface renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.sharedPress = sharedPress;
    renderObject.liquid = liquid;
    if (renderObject.samplingQuality != samplingQuality) {
      renderObject.samplingQuality = samplingQuality;
      renderObject.markNeedsPaint();
    }
  }

  @override
  RenderTiltSurface createRenderObject(BuildContext context) =>
      RenderTiltSurface(
        transform: transform,
        sharedPress: sharedPress,
        liquid: liquid,
        samplingQuality: samplingQuality,
        alignment: alignment,
        textDirection: Directionality.maybeOf(context),
        transformHitTests: transformHitTests,
      );
}

class RenderTiltSurface extends RenderTransform {
  bool sharedPress;
  bool liquid;
  Matrix4? _paintingPose;
  FilterQuality samplingQuality;

  RenderTiltSurface({
    this.liquid = false,
    this.sharedPress = false,
    this.samplingQuality = FilterQuality.medium,
    required super.transform,
    super.alignment,
    super.textDirection,
    super.transformHitTests,
  });

  // Painting is synchronous. An icon inside a tilting card must never
  // multiply the size of the parent's intermediate canvas a second time.
  static bool _sampling = false;

  int _protectedLabels = 0;
  int _cachedLabels = 0;

  // One sample for the entire control at native resolution. Enlarging the
  // source would clip the top of an app bar or the edge of a list viewport.
  bool _fitsClip(Canvas canvas, Offset offset) {
    final clip = canvas.getLocalClipBounds();
    if (!sharedPress) {
      final expanded = Rect.fromCenter(
        center: size.center(offset),
        width: size.width * 2 + 2,
        height: size.height * 2 + 2,
      );
      return clip.contains(expanded.topLeft) &&
          clip.contains(expanded.bottomRight);
    }
    final rect = offset & size;
    return clip.left <= rect.left &&
        clip.top <= rect.top &&
        clip.right >= rect.right &&
        clip.bottom >= rect.bottom;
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
    final translation = MatrixUtils.getAsTranslation(pose);
    if (translation != null) {
      // The overwhelming majority of cards are at rest. Reuse the resolved
      // alignment instead of asking RenderTransform for a second matrix.
      layer = null;
      context.paintChild(surface, offset + translation);
      return;
    }
    if (pose.entry(3, 0) != 0 ||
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
    // A cached paragraph already has its own supersampled source. Filtering
    // the whole surface a second time softens it only while pressed.
    if (_cachedLabels == 0 &&
        (sharedPress || _protectedLabels == 0) &&
        !_sampling &&
        !needsCompositing &&
        !size.isEmpty &&
        (sharedPress
            ? size.width <= 560 &&
                  size.height <= 240 &&
                  size.width * size.height <= 64000
            : size.width <= 360 && size.height <= 96) &&
        _fitsClip(context.canvas, offset)) {
      // A leaf paints synchronously on one canvas. Keep both the source and
      // output centred in the visible control, even far down a scrolled list.
      layer = null;
      if (sharedPress) {
        _paintSampled(
          context,
          surface,
          offset,
          pose,
          Offset.zero,
          1,
          quality: samplingQuality,
        );
      } else {
        final mid = size.center(Offset.zero) - offset;
        final center =
            offset + Offset(mid.dx.roundToDouble(), mid.dy.roundToDouble());
        _paintSampled(context, surface, offset, pose, center, 2);
      }
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      pose,
      (ctx, at) {
        // Use the local card transform, never the outer route or display scale.
        if (liquid) _paintingPose = pose;
        try {
          ctx.paintChild(surface, at);
        } finally {
          _paintingPose = null;
        }
      },
      oldLayer: layer as TransformLayer?,
    );
  }

  static void _paintSampled(
    PaintingContext context,
    RenderBox surface,
    Offset offset,
    Matrix4 pose,
    Offset center,
    double ratio, {
    FilterQuality quality = FilterQuality.medium,
  }) {
    final source = Matrix4.identity();
    final sampler = pose.clone();
    if (ratio != 1) {
      source
        ..translateByDouble(center.dx, center.dy, 0, 1)
        ..scaleByDouble(ratio, ratio, 1, 1)
        ..translateByDouble(-center.dx, -center.dy, 0, 1);
      sampler
        ..translateByDouble(center.dx, center.dy, 0, 1)
        ..scaleByDouble(1 / ratio, 1 / ratio, 1, 1)
        ..translateByDouble(-center.dx, -center.dy, 0, 1);
    }
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.saveLayer(
      MatrixUtils.transformRect(source, surface.paintBounds).inflate(4),
      Paint()
        ..imageFilter = ui.ImageFilter.matrix(
          sampler.storage,
          // Use mipmap filtering for the shrinking native face as well.
          // Re-sampling the same resting glyphs avoids per-frame hinting.
          filterQuality: quality,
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
  }
}

/// Buttons and key labels share their full press matrix. The elastic panel
/// and perspective artwork can still compensate for extra distortion.
class TiltLabel extends SingleChildRenderObjectWidget {
  const TiltLabel({
    super.key,
    this.keepSize = true,
    this.stable = false,
    this.doubleSample = false,
    required super.child,
  });

  /// Also stabilize short labels that move outside a press (page slides, flips).
  /// Keep live input and per-frame counters on the native paragraph path.
  final bool stable;
  final bool doubleSample;

  static Object? debugInk(RenderObject label) =>
      (label as _RenderTiltLabel)._ink;

  final bool keepSize;
  // Only short, static paragraph leaves of a shared press need an image.
  bool get _paragraph => child is Text || child is RichText;

  @override
  RenderProxyBox createRenderObject(BuildContext context) {
    if (_paragraph) DefaultTextStyle.of(context);
    return _RenderTiltLabel(keepSize)
      ..stable = stable
      ..doubleSample = doubleSample
      ..pixelRatio = _paragraph
          ? MediaQuery.maybeDevicePixelRatioOf(context) ??
                View.of(context).devicePixelRatio
          : null;
  }

  @override
  void updateRenderObject(BuildContext context, RenderProxyBox renderObject) {
    // A cached paragraph bypasses paintChild. RenderParagraph can therefore
    // stay dirty and miss subsequent colour-only invalidations. Track inherited
    // ink too, and repaint the mask with the current tint on every update.
    if (_paragraph) {
      DefaultTextStyle.of(context);
      renderObject.markNeedsPaint();
    }
    (renderObject as _RenderTiltLabel)
      ..stable = stable
      ..doubleSample = doubleSample
      ..keepSize = keepSize
      ..pixelRatio = _paragraph
          ? MediaQuery.maybeDevicePixelRatioOf(context) ??
                View.of(context).devicePixelRatio
          : null;
  }
}

class _RenderTiltLabel extends RenderProxyBox {
  static const _ratios = [2.0, 1.5, 1.25];

  _RenderTiltLabel(this._keepSize);

  bool _doubleSample = false;
  set doubleSample(bool value) {
    if (_doubleSample == value) return;
    _doubleSample = value;
    _dropInk();
    markNeedsPaint();
  }

  bool _stable = false;
  set stable(bool value) {
    if (_stable == value) return;
    _stable = value;
    _dropInk();
    markNeedsPaint();
  }

  ui.Image? _ink;
  Object? _inkKey;
  InlineSpan? _lastSpan;
  InlineSpan? _preparedSpan;
  ColorFilter? _tint;
  final _glyphPaint = Paint()..filterQuality = FilterQuality.medium;

  // InlineSpan is immutable. Repainting an unchanged title while a surface
  // moves should not scan Unicode or allocate a white style on each frame.
  void _prepareSpan(InlineSpan span) {
    final style = span.style;
    final color = style?.color;
    final mask =
        span is TextSpan &&
        span.children == null &&
        style != null &&
        color != null &&
        color.a > 0 &&
        style.foreground == null &&
        style.background == null &&
        style.backgroundColor == null &&
        (style.shadows?.isEmpty ?? true) &&
        (style.decoration == null || style.decoration == TextDecoration.none) &&
        !(span.text?.runes.any(
              (r) => r >= 0x2000 && r != 0x2026 && r != 0x2013 && r != 0x2014,
            ) ??
            false);
    final source = mask
        ? TextSpan(
            text: span.text,
            style: style.copyWith(color: const Color(0xffffffff)),
          )
        : span;
    _lastSpan = span;
    _preparedSpan = source;
    _tint = mask ? ColorFilter.mode(color, BlendMode.srcIn) : null;
  }

  double? _pixelRatio;
  set pixelRatio(double? value) {
    if (_pixelRatio == value) return;
    for (final face in _faces) {
      if (!face.sharedPress) continue;
      face._cachedLabels +=
          (value == null ? 0 : 1) - (_pixelRatio == null ? 0 : 1);
    }
    _pixelRatio = value;
    _dropInk();
    markNeedsPaint();
  }

  void _dropInk() {
    _ink?.dispose();
    _ink = null;
    _inkKey = null;
  }

  @override
  void dispose() {
    _dropInk();
    super.dispose();
  }

  // The same texture at rest, during tilt and on release. The paragraph
  // still owns layout, accessibility, hit testing and ellipsis.
  bool _paintParagraph(Canvas canvas, Offset offset, RenderParagraph line) {
    if (size.isEmpty ||
        line.childCount != 0 ||
        line.registrar != null ||
        line.overflow == TextOverflow.fade) {
      return false;
    }
    // Fit wider labels on dense displays without falling back mid-press.
    // Keep at least native resolution and cap storage per paragraph.
    final ratio = math.min(
      // Dense panels already provide three or more physical samples per
      // logical pixel. Limit oversampling there to bound texture uploads.
      _pixelRatio! * (!_doubleSample && _pixelRatio! >= 2.5 ? 1.5 : 2),
      math.sqrt(550000 / (size.width * size.height)),
    );
    if (ratio < _pixelRatio! ||
        size.width * ratio > 4096 ||
        size.height * ratio > 768) {
      return false;
    }
    // Store single-colour glyphs as a white coverage mask. Apply the
    // current ink at draw time so a theme switch can't reuse stale pixels.
    // Rich spans, emoji and shadows keep their original colours.
    final span = line.text;
    if (!identical(_lastSpan, span)) _prepareSpan(span);
    final source = _preparedSpan!;
    final key = (
      source,
      line.maxLines,
      line.overflow,
      line.softWrap,
      line.constraints,
      size,
      line.textDirection,
      line.textAlign,
      line.textScaler,
      line.locale,
      line.strutStyle,
      line.textHeightBehavior,
      line.textWidthBasis,
      ratio,
    );
    const pad = 3.0;
    if (key != _inkKey) {
      _dropInk();
      final painter = TextPainter(
        text: source,
        textDirection: line.textDirection,
        textAlign: line.textAlign,
        textScaler: line.textScaler,
        locale: line.locale,
        strutStyle: line.strutStyle,
        textHeightBehavior: line.textHeightBehavior,
        textWidthBasis: line.textWidthBasis,
        maxLines: line.maxLines,
        ellipsis: line.overflow == TextOverflow.ellipsis ? '…' : null,
      );
      try {
        painter.layout(
          minWidth: line.constraints.minWidth,
          maxWidth: line.softWrap || line.overflow == TextOverflow.ellipsis
              ? line.constraints.maxWidth
              : double.infinity,
        );
        if (line.overflow != TextOverflow.visible &&
            (painter.width > size.width || painter.height > size.height)) {
          _inkKey = key;
          return false;
        }
        final recorder = ui.PictureRecorder();
        final target = Canvas(recorder)..scale(ratio);
        painter.paint(target, const Offset(pad, pad));
        final picture = recorder.endRecording();
        try {
          _ink = picture.toImageSync(
            ((size.width + pad * 2) * ratio).ceil(),
            ((size.height + pad * 2) * ratio).ceil(),
          );
        } finally {
          picture.dispose();
        }
      } on UnsupportedError {
        // Some web renderers do not support synchronous rasterization.
      } finally {
        painter.dispose();
      }
      _inkKey = key;
    }
    final image = _ink;
    if (image == null) return false;
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final dest = (offset - const Offset(pad, pad)) & (src.size / ratio);
    // Remove directional compression around the moving line centre.
    // The ink follows the card, retaining its angle and uniform scale.
    for (final face in _faces) {
      final m = face._paintingPose?.storage;
      if (m == null) continue;
      final a = m[0], b = m[1], c = m[4], d = m[5];
      final det = a*d - b*c;
      if (det > .0001 && m[3] == 0 && m[7] == 0 &&
          ((a-d).abs() + (b+c).abs()) > .00001) {
        final x = (a+d)*.5, y = (b-c)*.5;
        final center = size.center(offset);
        final correction = Matrix4.identity()
          ..setEntry(0,0,(d*x-c*y)/det)
          ..setEntry(0,1,(-d*y-c*x)/det)
          ..setEntry(1,0,(a*y-b*x)/det)
          ..setEntry(1,1,(a*x+b*y)/det);
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.transform(correction.storage);
        canvas.translate(-center.dx, -center.dy);
        canvas.drawImageRect(image, src, dest, _glyphPaint..colorFilter = _tint);
        canvas.restore();
        return true;
      }
    }
    canvas.drawImageRect(image, src, dest, _glyphPaint..colorFilter = _tint);
    return true;
  }

  bool _keepSize;
  final _faces = <RenderTiltSurface>[];

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    for (RenderObject? node = parent; node != null; node = node.parent) {
      if (node is RenderTiltSurface) {
        _faces.add(node);
        if (_pixelRatio != null && node.sharedPress) node._cachedLabels++;
        if (_keepSize) node._protectedLabels++;
      }
    }
  }

  @override
  void detach() {
    if (_keepSize) {
      for (final face in _faces) {
        face._protectedLabels--;
      }
    }
    if (_pixelRatio != null) {
      for (final face in _faces) {
        if (face.sharedPress) face._cachedLabels--;
      }
      _dropInk();
    }
    _faces.clear();
    super.detach();
  }

  set keepSize(bool value) {
    if (value == _keepSize) return;
    for (final face in _faces) {
      face._protectedLabels += value ? 1 : -1;
    }
    _keepSize = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  Matrix4? _inkPose() {
    if (!_keepSize || !hasSize || size.isEmpty) return null;
    Matrix4? combined;
    for (final node in _faces) {
      if (node.sharedPress) continue;
      final face = node.child;
      if (face == null) continue;
      final pose = Matrix4.identity();
      node.applyPaintTransform(face, pose);
      if (MatrixUtils.getAsTranslation(pose) != null) continue;
      if (pose.entry(3, 0) != 0 ||
          pose.entry(3, 1) != 0 ||
          pose.entry(3, 2) != 0) {
        // Projective artwork keeps its full depth; text alone is unwarped.
        // Fall back for nested moving faces with a projective ancestor.
        return combined == null ? _perspectiveInk(face, pose) : null;
      }
      // Only the 2-D face matters. Multiplying the 3-D matrices would
      // reintroduce depth between nested surfaces already painted flat.
      final flat = Matrix4.identity()
        ..setEntry(0, 0, pose.entry(0, 0))
        ..setEntry(0, 1, pose.entry(0, 1))
        ..setEntry(1, 0, pose.entry(1, 0))
        ..setEntry(1, 1, pose.entry(1, 1));
      if (combined != null) flat.multiply(combined);
      combined = flat;
    }
    if (combined == null) return null;
    final a = combined.entry(0, 0);
    final b = combined.entry(0, 1);
    final c = combined.entry(1, 0);
    final d = combined.entry(1, 1);
    final det = a * d - b * c;
    final x = a + d;
    final y = c - b;
    final length = math.sqrt(x * x + y * y);
    if (!det.isFinite || det < .45 || !length.isFinite || length == 0) {
      return null;
    }
    // Polar decomposition of the affine 2-D face: A * (A^-1 * R) = R.
    // Keep the rotation R and the label center; remove just scale/shear.
    final cos = x / length;
    final sin = y / length;
    final center = size.center(Offset.zero);
    final correction = Matrix4.identity()
      ..setEntry(0, 0, (d * cos - b * sin) / det)
      ..setEntry(0, 1, (-d * sin - b * cos) / det)
      ..setEntry(1, 0, (-c * cos + a * sin) / det)
      ..setEntry(1, 1, (c * sin + a * cos) / det);
    final displaced = MatrixUtils.transformPoint(correction, center);
    return correction
      ..setEntry(0, 3, center.dx - displaced.dx)
      ..setEntry(1, 3, center.dy - displaced.dy);
  }

  Matrix4? _perspectiveInk(RenderBox face, Matrix4 pose) {
    final baseline = getTransformTo(face);
    final raw = pose.clone()..multiply(baseline);
    // z=0 glyphs use a 2-D homography. Invert that plane, not the
    // 3-D depth transform, so the final ink stays on a readable plane.
    raw
      ..setEntry(0, 2, 0)
      ..setEntry(1, 2, 0)
      ..setEntry(2, 0, 0)
      ..setEntry(2, 1, 0)
      ..setEntry(2, 2, 1)
      ..setEntry(2, 3, 0)
      ..setEntry(3, 2, 0);
    final center = size.center(Offset.zero);
    final anchor = MatrixUtils.transformPoint(raw, center);
    final x =
        MatrixUtils.transformPoint(raw, center + const Offset(.5, 0)) -
        MatrixUtils.transformPoint(raw, center - const Offset(.5, 0));
    final y =
        MatrixUtils.transformPoint(raw, center + const Offset(0, .5)) -
        MatrixUtils.transformPoint(raw, center - const Offset(0, .5));
    final sx = Offset(baseline.entry(0, 0), baseline.entry(1, 0)).distance;
    final sy = Offset(baseline.entry(0, 1), baseline.entry(1, 1)).distance;
    if (!anchor.isFinite || !x.isFinite || !y.isFinite || sx == 0 || sy == 0) {
      return null;
    }
    final u = x.dx / sx + y.dy / sy;
    final v = x.dy / sx - y.dx / sy;
    final norm = math.sqrt(u * u + v * v);
    if (!norm.isFinite || norm < .8) return null;
    final target = Matrix4.identity()
      ..setEntry(0, 0, u * sx / norm)
      ..setEntry(0, 1, -v * sy / norm)
      ..setEntry(1, 0, v * sx / norm)
      ..setEntry(1, 1, u * sy / norm);
    final displaced = MatrixUtils.transformPoint(target, center);
    target
      ..setEntry(0, 3, anchor.dx - displaced.dx)
      ..setEntry(1, 3, anchor.dy - displaced.dy);
    final determinant = raw.invert();
    if (!determinant.isFinite || determinant.abs() < .01) return null;
    return raw..multiply(target);
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    final pose = _inkPose();
    if (pose != null) transform.multiply(pose);
  }

  bool get _hasAffineMotion {
    var moving = false;
    for (final node in _faces) {
      if (node.sharedPress) continue;
      final surface = node.child;
      if (surface == null) continue;
      final pose = Matrix4.identity();
      node.applyPaintTransform(surface, pose);
      if (pose.entry(3, 0) != 0 ||
          pose.entry(3, 1) != 0 ||
          pose.entry(3, 2) != 0) {
        return false;
      }
      moving |= MatrixUtils.getAsTranslation(pose) == null;
    }
    return moving;
  }

  // Solve the source bounds rather than requiring equal room on both sides
  // of the label. This lets a label near the bottom of a compact tile grow
  // its source upwards without shifting the final paragraph position.
  double? _anchor(double start, double end, double lo, double hi, double r) {
    final min = (r * end - hi) / (r - 1);
    final max = (r * start - lo) / (r - 1);
    if (!min.isFinite || !max.isFinite) return null;
    final first = min.ceilToDouble();
    final last = max.floorToDouble();
    if (first > last) return null;
    return ((start + end) / 2).roundToDouble().clamp(first, last).toDouble();
  }

  // Paint live glyphs on their resting pixel grid. Only the small patch of
  // ink is rotated and translated by the sampler. This avoids changing font
  // hinting at each fractional position, including on wide, clipped cards.
  bool _paintStableInk(
    PaintingContext context,
    RenderBox surface,
    Offset offset,
    Matrix4? correction,
  ) {
    if (needsCompositing ||
        RenderTiltSurface._sampling ||
        size.isEmpty ||
        // Allow a whole paragraph on high-density phones while keeping
        // the transient layer bounded even on very large displays.
        size.width * size.height > 192000) {
      return false;
    }
    RenderTiltSurface? active;
    late Matrix4 pose;
    for (final face in _faces) {
      final matrix = Matrix4.identity();
      face.applyPaintTransform(face.child!, matrix);
      if (MatrixUtils.getAsTranslation(matrix) != null) continue;
      if (active != null ||
          matrix.entry(3, 2) != 0 ||
          matrix.entry(3, 0) != 0 ||
          matrix.entry(3, 1) != 0) {
        return false;
      }
      active = face;
      pose = matrix;
    }
    if (active == null || (!active.sharedPress && correction == null)) {
      return false;
    }
    // Convert the face's rotation about its pivot to label-local coordinates.
    final layout = getTransformTo(active.child);
    final origin = MatrixUtils.getAsTranslation(layout);
    if (origin == null) return false;
    final delta = MatrixUtils.transformPoint(pose, origin) - origin;
    final local = Matrix4.identity()
      ..setEntry(0, 0, pose.entry(0, 0))
      ..setEntry(0, 1, pose.entry(0, 1))
      ..setEntry(1, 0, pose.entry(1, 0))
      ..setEntry(1, 1, pose.entry(1, 1))
      ..setTranslationRaw(delta.dx, delta.dy, 0);
    // Shared presses sample at the original font size and project once using
    // the exact face matrix. Only independent artwork has an ink correction.
    final sampler = correction == null
        ? local
        : (local.clone()..multiply(correction));
    final canvas = context.canvas;
    canvas.save();
    try {
      canvas.translate(offset.dx, offset.dy);
      canvas.transform(Matrix4.inverted(local).storage);
      final clip = canvas.getLocalClipBounds();
      final bounds = surface.paintBounds;
      if (!clip.contains(bounds.topLeft) ||
          !clip.contains(bounds.bottomRight)) {
        return false;
      }
      RenderTiltSurface._paintSampled(
        context,
        surface,
        Offset.zero,
        sampler,
        Offset.zero,
        1,
        quality: active.samplingQuality,
      );
    } finally {
      canvas.restore();
    }
    return true;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final surface = child;
    if (surface == null) return;
    if (_pixelRatio != null &&
        (_stable ||
            (_faces.isNotEmpty && _faces.every((face) => face.sharedPress))) &&
        surface is RenderParagraph &&
        !needsCompositing &&
        _paintParagraph(context.canvas, offset, surface)) {
      layer = null;
      return;
    }
    final ink = _inkPose();
    if (_paintStableInk(context, surface, offset, ink)) {
      layer = null;
      return;
    }
    if (ink != null) {
      layer = context.pushTransform(
        needsCompositing,
        offset,
        ink,
        (ctx, at) => ctx.paintChild(surface, at),
        oldLayer: layer as TransformLayer?,
      );
      return;
    }
    layer = null;
    if (!_keepSize &&
        !RenderTiltSurface._sampling &&
        !needsCompositing &&
        !size.isEmpty &&
        size.width <= 320 &&
        size.height <= 64 &&
        _hasAffineMotion) {
      final clip = context.canvas.getLocalClipBounds().shift(-offset);
      final bounds = surface.paintBounds;
      final output = bounds.inflate(1);
      if (clip.contains(output.topLeft) && clip.contains(output.bottomRight)) {
        final inner = clip.deflate(5);
        for (final ratio in _ratios) {
          final x = _anchor(
            bounds.left,
            bounds.right,
            inner.left,
            inner.right,
            ratio,
          );
          final y = _anchor(
            bounds.top,
            bounds.bottom,
            inner.top,
            inner.bottom,
            ratio,
          );
          if (x == null || y == null) continue;
          RenderTiltSurface._paintSampled(
            context,
            surface,
            offset,
            Matrix4.identity(),
            Offset(x, y),
            ratio,
          );
          return;
        }
      }
    }
    super.paint(context, offset);
  }
}
