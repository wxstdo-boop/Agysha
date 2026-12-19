import 'dart:ui' as ui;

import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/tilt_surface.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
