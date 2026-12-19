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
    _volume(canvas, shape, bevelled: true);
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
    await _appIcons();
  });
}

// Paint once at build time. The launcher gets the same soft lighting as
// the splash, but Android supplies its own mask and needs no glass rim.
void _volume(Canvas canvas, RRect shape, {bool bevelled = false}) {
  final bounds = shape.outerRect;
  const light = RadialGradient(
    center: Alignment(-.38, -.56),
    radius: .86,
    colors: [Color(0x35EAF4FF), Color(0x0CDEECFF), Color(0x00000000)],
    stops: [0, .52, 1],
  );
  canvas.drawRRect(shape, Paint()..shader = light.createShader(bounds));
  const depth = RadialGradient(
    center: Alignment(-.14, -.22),
    radius: .73,
    colors: [
      Color(0x00040B19),
      Color(0x08030912),
      Color(0x50010711),
      Color(0xAD010711),
    ],
    stops: [0, .45, .8, 1],
  );
  canvas.drawRRect(shape, Paint()..shader = depth.createShader(bounds));
  if (!bevelled) return;
  // Soft bevel follows the rounded square all the way around the corners.
  const bevel = LinearGradient(
    begin: Alignment(-.45, -1),
    end: Alignment(.35, 1),
    colors: [Color(0x10FFFFFF), Color(0x00FFFFFF), Color(0x18000713)],
  );
  for (var i = 0; i < 10; i++) {
    canvas.drawDRRect(
      shape,
      shape.deflate((i + 1) * bounds.width / 105),
      Paint()..shader = bevel.createShader(bounds),
    );
  }
}

Future<void> _appIcons() async {
  const res = 'android/app/src/main/res';
  final codec = await ui.instantiateImageCodec(
    await File('assets/agysha_art.png').readAsBytes(),
  );
  final art = (await codec.getNextFrame()).image;
  codec.dispose();
  const bounds = Rect.fromLTWH(0, 0, 90, 90);
  Future<void> render(
    String path,
    int pixels,
    double radius, {
    bool overlay = false,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixels / 90);
    final shape = RRect.fromRectAndRadius(bounds, Radius.circular(radius));
    canvas.clipRRect(shape);
    if (!overlay) {
      paintImage(
        canvas: canvas,
        rect: bounds,
        image: art,
        filterQuality: FilterQuality.high,
      );
    }
    _MatteFrost(radius).paint(canvas, bounds.size);
    _volume(canvas, shape);
    final picture = recorder.endRecording();
    final icon = await picture.toImage(pixels, pixels);
    final bytes = await icon.toByteData(format: ui.ImageByteFormat.png);
    await File('$path.png').writeAsBytes(bytes!.buffer.asUint8List());
    icon.dispose();
    picture.dispose();
  }

  await render('$res/drawable-nodpi/ic_notification_large', 216, 21.15);
  await render('assets/music_velvet', 1024, 0);
  await render('$res/drawable/ic_launcher_velvet', 432, 0, overlay: true);
  for (final (density, px) in const [
    ('m', 48),
    ('h', 72),
    ('xh', 96),
    ('xxh', 144),
    ('xxxh', 192),
  ]) {
    final name = '$res/mipmap-${density}dpi/ic_launcher';
    await render(name, px, 21.15);
    await render('${name}_round', px, 45);
  }
  art.dispose();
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
