import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/typing_text.dart';

/// Атлас глифов обязан реально менять прозрачность: если `drawAtlas`
/// начнёт игнорировать запечённые уровни, буквы будут появляться все
/// сразу, а тест на `progress` этого не заметит.
void main() {
  testWidgets('набор и стирание меняют количество чернил', (tester) async {
    Future<int> inkAt(double progress, {required bool erase}) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: Colors.white,
                child: TypingText(
                  text: 'Agysha',
                  style: const TextStyle(fontSize: 48, color: Colors.black),
                  progress: progress,
                  erase: erase,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = boundary.toImageSync();
      final data = await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      final bytes = data!.buffer.asUint8List();
      var ink = 0;
      for (var i = 0; i < bytes.length; i += 4) {
        final a = bytes[i + 3];
        ink += (255 - bytes[i]) * a ~/ 255;
      }
      return ink;
    }

    final typing25 = await inkAt(0.25, erase: false);
    final typing75 = await inkAt(0.75, erase: false);
    expect(typing75, greaterThan(typing25), reason: 'набор проявляет буквы');

    final erase25 = await inkAt(0.25, erase: true);
    final erase75 = await inkAt(0.75, erase: true);
    expect(erase75, lessThan(erase25), reason: 'стирание гасит буквы');
  });
}
