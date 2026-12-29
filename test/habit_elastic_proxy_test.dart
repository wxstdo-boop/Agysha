import 'dart:ui' as ui;

import 'package:agysha/widgets/drag_proxy.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'whole habit slows into the boundary without changing size or rebounding',
    (tester) async {
      final key = GlobalKey();
      final y = ValueNotifier<double>(100 + habitEdgeTravel);
      addTearDown(y.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 220,
                height: 450,
                child: ValueListenableBuilder<double>(
                  valueListenable: y,
                  builder: (_, top, proxy) => Stack(
                    children: [Positioned(left: 30, top: top, child: proxy!)],
                  ),
                  child: buildDragProxy(
                    const SizedBox(
                      width: 160,
                      height: 90,
                      child: ColoredBox(color: Color(0xff00ff00)),
                    ),
                    ThemeData(),
                    const AlwaysStoppedAnimation(0),
                    softLift: true,
                    clampY: () =>
                        const Rect.fromLTRB(0, 100, 220, double.infinity),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Future<Rect> bounds() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final rect = await tester.runAsync(() async {
          final image = await box.toImage();
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          image.dispose();
          bool green(int x, int y) =>
              bytes.getUint32((y * 220 + x) * 4) == 0x00ff00ff;
          final column = [
            for (var y = 0; y < 450; y++)
              if (green(110, y)) y,
          ];
          final row = [
            for (var x = 0; x < 220; x++)
              if (green(x, column.first + 30)) x,
          ];
          return Rect.fromLTRB(
            row.first.toDouble(),
            column.first.toDouble(),
            row.last.toDouble(),
            column.last.toDouble(),
          );
        });
        return rect!;
      }

      final rest = await bounds();
      y.value = -600;
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final midway = await bounds();
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      final pulled = await bounds();
      // A fractional translation can anti-alias one row of edge pixels.
      expect(midway.width, rest.width);
      expect(midway.height, closeTo(rest.height, 1));
      expect(pulled.width, rest.width);
      expect(pulled.height, closeTo(rest.height, 1));
      expect(rest.top - pulled.top, greaterThan(200));
      expect(pulled.top, greaterThanOrEqualTo(100));
      expect(midway.top, inExclusiveRange(pulled.top, rest.top));
      y.value = 100 + habitEdgeTravel;
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      expect(await bounds(), rest);
    },
  );
}
