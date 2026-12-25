import 'dart:ui' as ui;

import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/tilt_surface.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Сохранить: штрихи не мигают при наклоне и отдаче', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final font = FontLoader('PressCyrillic')
        ..addFont(rootBundle.load('assets/fonts/RobotoDash-700.ttf'));
      await font.load();
    });
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: const SizedBox(
              width: 184,
              height: 66,
              child: PressScale(
                pressedScale: .94,
                child: ColoredBox(
                  color: Color(0x00000000),
                  child: Center(
                    child: TiltLabel(
                      child: Text(
                        'Сохранить',
                        style: TextStyle(
                          fontFamily: 'PressCyrillic',
                          fontSize: 14,
                          color: Color(0xffffffff),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final text = tester.renderObject<RenderParagraph>(find.text('Сохранить'));
    Future<(double, double, double)> frame() async {
      final flat = text.getTransformTo(boundary)
        ..setEntry(0, 2, 0)
        ..setEntry(1, 2, 0);
      final inv = Matrix4.inverted(flat);
      return (await tester.runAsync(() async {
        const dpr = 3.0;
        final img = await boundary.toImage(pixelRatio: dpr);
        final data = (await img.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        var ink = 0.0, sum = 0.0, square = 0.0;
        for (var y = 0; y < img.height; y++) {
          for (var x = 0; x < img.width; x++) {
            final a = data.getUint8(4 * (y * img.width + x) + 3);
            if (a == 0) continue;
            final dy = MatrixUtils.transformPoint(
              inv,
              Offset((x + .5) / dpr, (y + .5) / dpr),
            ).dy;
            ink += a;
            sum += a * dy;
            square += a * dy * dy;
          }
        }
        img.dispose();
        final center = sum / ink;
        return (ink, center, square / ink - center * center);
      }))!;
    }

    final rest = await frame();
    expect(rest.$1, greaterThan(10000));
    final press = await tester.startGesture(
      tester.getCenter(find.byKey(key)) + const Offset(64, -18),
    );
    await tester.pump();
    for (var i = 0; i < 42; i++) {
      if (i == 17) {
        expect(
          text.getTransformTo(boundary).entry(1, 0).abs(),
          greaterThan(.004),
        );
        await press.up();
      }
      await tester.pump(const Duration(milliseconds: 16));
      final sample = await frame();
      final m = text.getTransformTo(boundary);
      final area = m.entry(0,0)*m.entry(1,1)-m.entry(1,0)*m.entry(0,1);
      expect(sample.$1 / (area * rest.$1), closeTo(1, .01), reason: 'ink frame $i');
      expect(sample.$2, closeTo(rest.$2, .06), reason: 'baseline frame $i');
      expect(sample.$3 / rest.$3, closeTo(1, .015), reason: 'height frame $i');
    }
    expect(await frame(), rest);
  });

  testWidgets(
    '«Получено» сохраняет положение обеих половин слова при наклоне',
    (tester) async {
      await tester.runAsync(() async {
        final font = FontLoader('TiltTest')
          ..addFont(rootBundle.load('assets/fonts/RobotoDash-700.ttf'));
        await font.load();
      });
      final key = GlobalKey();
      const label = Text(
        'Получено',
        style: TextStyle(
          fontFamily: 'TiltTest',
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      );
      Future<List<double>> sample(double yaw) async {
        final pose = Matrix4.identity()..scaleByDouble(.955, .955, 1, 1);
        applyBubbleTilt(pose, -.13, yaw, Offset(yaw, .2), .01);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 180,
                  height: 72,
                  child: Center(
                    child: TiltSurface(transform: pose, child: label),
                  ),
                ),
              ),
            ),
          ),
        );
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        final text = tester.renderObject<RenderParagraph>(
          find.text('Получено'),
        );
        // A screenshot contains projected x/y only. Invert that projection,
        // not the full 3D rotation with an invented z coordinate.
        final flat = text.getTransformTo(boundary)
          ..setEntry(0, 2, 0)
          ..setEntry(1, 2, 0);
        final inverse = Matrix4.inverted(flat);
        // Split between glyphs, so a moving stroke never changes halves.
        final mid = text
            .getBoxesForSelection(
              const TextSelection(baseOffset: 0, extentOffset: 4),
            )
            .last
            .right;
        final centers = await tester.runAsync(() async {
          const dpr = 3.0;
          final image = await boundary.toImage(pixelRatio: dpr);
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final sum = [0.0, 0.0, 0.0, 0.0], weight = [0.0, 0.0];
          for (var y = 0; y < image.height; y++) {
            for (var x = 0; x < image.width; x++) {
              final alpha = data.getUint8(4 * (y * image.width + x) + 3);
              if (alpha == 0) continue;
              final local = MatrixUtils.transformPoint(
                inverse,
                Offset((x + .5) / dpr, (y + .5) / dpr),
              );
              final half = local.dx < mid ? 0 : 1;
              weight[half] += alpha;
              sum[half] += alpha * local.dy;
              sum[half + 2] += alpha * local.dx;
            }
          }
          image.dispose();
          return [for (var i = 0; i < 4; i++) sum[i] / weight[i % 2]];
        });
        return centers!;
      }

      final start = await sample(-.18);
      for (final yaw in [-.12, -.04, .04, .12, .18]) {
        final current = await sample(yaw);
        for (var i = 0; i < 4; i++) {
          expect(current[i], closeTo(start[i], .055));
        }
      }
    },
  );
  testWidgets('clipped wide face samples live ink without moving the label', (
    tester,
  ) async {
    final boundaryKey = GlobalKey();
    final titleKey = GlobalKey();
    var tapCount = 0;
    var inkScale = 0.0;
    final pose = Matrix4.identity()..scaleByDouble(.95, .95, 1, 1);
    applyBubbleTilt(pose, -.13, .15, const Offset(.4, .3), 0);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: boundaryKey,
            child: SizedBox(
              width: 200,
              height: 72,
              child: ClipRect(
                child: TiltSurface(
                  transform: pose,
                  transformHitTests: false,
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: GestureDetector(
                        onTap: () => tapCount++,
                        child: TiltLabel(
                          key: titleKey,
                          keepSize: false,
                          child: CustomPaint(
                            foregroundPainter: _InkGridProbe((scale) {
                              inkScale = scale;
                            }),
                            child: const Text(
                              'Live',
                              style: TextStyle(
                                fontSize: 14,
                                color: Color(0xff00ff00),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final label = find.text('Live');
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(boundaryKey),
    );
    final wrapper = tester.renderObject<RenderBox>(find.byKey(titleKey));
    final paragraph = tester.renderObject<RenderParagraph>(label);
    expect(paragraph.getTransformTo(wrapper).isIdentity(), isTrue);
    expect(inkScale, greaterThan(1.5));
    final visibleInk = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      var ink = 0;
      for (var i = 0; i < data.lengthInBytes; i += 4) {
        if (data.getUint8(i + 1) > 160 && data.getUint8(i + 3) > 100) ink++;
      }
      image.dispose();
      return ink;
    });
    expect(visibleInk, greaterThan(100));
    await tester.tap(label);
    expect(tapCount, 1);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Вложенная кнопка видна при наклоне на краю области прокрутки', (
    tester,
  ) async {
    final key = GlobalKey();
    for (final dx in [0.0, 76.0, 144.0]) {
      final pose = Matrix4.identity();
      applyBubbleTilt(pose, .14, -.18, const Offset(.6, -.2), .02);
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 240,
              height: 110,
              child: ClipRect(
                child: Stack(
                  alignment: Alignment.topLeft,
                  children: [
                    Positioned(
                      left: dx,
                      top: 52,
                      child: TiltSurface(
                        transform: pose,
                        child: ColoredBox(
                          color: const Color(0xff0000ff),
                          child: SizedBox(
                            width: 96,
                            height: 40,
                            child: Center(
                              child: TiltSurface(
                                transform: pose,
                                child: const ColoredBox(
                                  color: Color(0xffff0000),
                                  child: SizedBox(width: 20, height: 16),
                                ),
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
          ),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      final counts = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        var blue = 0, red = 0;
        for (var i = 0; i < data.lengthInBytes; i += 4) {
          if (data.getUint8(i) > 180) red++;
          if (data.getUint8(i + 2) > 180) blue++;
        }
        image.dispose();
        return [blue, red];
      });
      expect(counts![0], greaterThan(11000));
      expect(counts[1], greaterThan(850));
    }
  });
}

class _InkGridProbe extends CustomPainter {
  _InkGridProbe(this.onPaint);

  final ValueChanged<double> onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint(canvas.getTransform()[0]);

  @override
  bool shouldRepaint(covariant _InkGridProbe oldDelegate) => false;
}
