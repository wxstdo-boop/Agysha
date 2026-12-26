// Regenerate after changing HabitTaskIconList.picker with
// flutter test tool/render_picker_atlas.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agysha/utils/icon_map.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('render the Material icon picker at 3x', () async {
    final font = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await font.load();
    final icons = HabitTaskIconList.picker;
    const columns = 24;
    const cell = 72;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var i = 0; i < icons.length; i++) {
      final icon = icons[i];
      expect(icon.fontFamily, 'MaterialIcons');
      final glyph = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            fontSize: 54,
            height: 1,
            leadingDistribution: TextLeadingDistribution.even,
            color: const Color(0xffffffff),
          ),
        ),
      )..layout();
      glyph.paint(
        canvas,
        Offset(
          i % columns * cell + (cell - glyph.width) / 2,
          i ~/ columns * cell + (cell - glyph.height) / 2,
        ),
      );
      glyph.dispose();
    }
    // One shared tintable tile after the last glyph. Leave a transparent
    // gutter for bilinear sampling along all four sides.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(icons.length % columns * cell + 2,
            icons.length ~/ columns * cell + 2, 68, 68 / 1.05),
        const Radius.circular(17),
      ),
      Paint()..color = const Color(0xffffffff),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      columns * cell,
      ((icons.length + columns) ~/ columns) * cell,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('assets/picker.png').writeAsBytes(png!.buffer.asUint8List());
    image.dispose();
    picture.dispose();
    await File('test/picker_cells.txt').writeAsString(
      "${icons.map((icon) => icon.codePoint.toRadixString(16)).join(' ')}\n",
    );
  });
}
