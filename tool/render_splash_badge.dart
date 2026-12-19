// Regenerate the static 4x badge with flutter test tool/render_splash_badge.dart.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('render velvet splash badge', () async {
    final codec = await ui.instantiateImageCodec(
      await File('assets/agysha.png').readAsBytes(),
    );
    final logo = (await codec.getNextFrame()).image;
    codec.dispose();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(4);
    const size = Size.square(90);
    final bounds = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(bounds, const Radius.circular(26));
    const lining = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xBBD8E1ED), Color(0x888C9BAE), Color(0xBB394555)],
    );
    canvas.drawRRect(
      shape.deflate(1.8),
      Paint()..shader = lining.createShader(bounds),
    );
    canvas.save();
    canvas.clipRRect(shape.deflate(5));
    paintImage(
      canvas: canvas,
      rect: bounds.deflate(5),
      image: logo,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
    );
    canvas.restore();
    const _MatteFrost(26).paint(canvas, size);
    const depth = RadialGradient(
      center: Alignment(-.18, -.25),
      radius: .74,
      colors: [Color(0x00040B19), Color(0x08030912), Color(0x66010711)],
      stops: [0, .52, 1],
    );
    canvas.drawRRect(shape, Paint()..shader = depth.createShader(bounds));
    const _GlassRim(26).paint(canvas, size);
    final picture = recorder.endRecording();
    final badge = await picture.toImage(360, 360);
    final png = await badge.toByteData(format: ui.ImageByteFormat.png);
    await File(
      'assets/splash_velvet.png',
    ).writeAsBytes(png!.buffer.asUint8List());
    badge.dispose();
    picture.dispose();
    logo.dispose();
  });
}

/// A translucent edge only. The centre keeps the original logo colours.
class _GlassRim extends CustomPainter {
  const _GlassRim(this.radius);
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    const thickness = 2.6;
    const frost = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xEFFFFFFF),
        Color(0x66E5F4FF),
        Color(0x40EFF8FF),
        Color(0xCFFFFFFF),
      ],
      stops: [0, .38, .64, 1],
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        bounds,
        Radius.circular(radius),
      ).deflate(thickness / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..shader = frost.createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_GlassRim oldDelegate) => oldDelegate.radius != radius;
}

/// Static felt texture. Neighbouring fibres follow the same nap, with a
/// shorter cross-grain on top. Six batched draws, no per-frame randomness.
class _MatteFrost extends CustomPainter {
  const _MatteFrost(this.radius);
  final double radius;

  static final _fibres = _makeFibres();
  static List<Float32List> _makeFibres() {
    final random = math.Random(552);
    final layers = List.generate(6, (_) => <double>[]);
    for (var i = 0; i < 2750; i++) {
      final center = Offset(
        random.nextDouble() * 96 - 3,
        random.nextDouble() * 96 - 3,
      );
      final angle =
          .76 +
          .47 * math.sin(center.dx * .23 + center.dy * .12) +
          random.nextDouble() -
          .5;
      final tone = random.nextInt(2);
      for (var j = 0; j < 7; j++) {
        final layer = j == 0
            ? 0
            : j < 3
            ? 2
            : 4;
        final stroke = layers[layer + (j < 2 ? tone : random.nextInt(2))];
        final start =
            center +
            Offset(
              random.nextDouble() * 3 - 1.5,
              random.nextDouble() * 3 - 1.5,
            );
        final length =
            (layer == 0
                ? 2.3
                : layer == 2
                ? 1.55
                : .95) *
            (.55 + random.nextDouble());
        final end =
            start +
            Offset.fromDirection(angle + random.nextDouble() - .5, length);
        stroke
          ..add(start.dx)
          ..add(start.dy)
          ..add(end.dx)
          ..add(end.dy);
      }
    }
    return layers.map(Float32List.fromList).toList(growable: false);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
    );
    canvas.scale(size.width / 90, size.height / 90);
    final paint = Paint()..strokeCap = StrokeCap.round;
    canvas.drawColor(const Color(0x100C1625), BlendMode.srcOver);
    const widths = [1.35, .76, .46];
    const colors = [
      0x0B152031,
      0x0BFFFFFF,
      0x10121B29,
      0x13FFFFFF,
      0x1B121B29,
      0x20FFFFFF,
    ];
    for (var i = 0; i < _fibres.length; i++) {
      paint
        ..strokeWidth = widths[i ~/ 2]
        ..color = Color(colors[i]);
      canvas.drawRawPoints(ui.PointMode.lines, _fibres[i], paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MatteFrost oldDelegate) => oldDelegate.radius != radius;
}
