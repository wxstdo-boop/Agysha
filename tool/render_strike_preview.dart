// Визуальная проверка выполненного текста: рисует AnimatedStrikeText в PNG
// с НАСТОЯЩИМИ шрифтами (в обычном `flutter test` Ahem превращает всё
// в квадраты, и крестики не с чем сравнить).
//
// Запуск:
//   flutter test tool/render_strike_preview.dart
// PNG: /tmp/strike_preview.png — открыть и посмотреть глазами.
//
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/animated_strike_text.dart';
import 'package:agysha/widgets/strike_style.dart';

void main() {
  testWidgets('рендер выполненного текста', (tester) async {
    final roboto = _findFont();
    expect(roboto, isNotNull, reason: 'нужен настоящий шрифт для проверки');

    // Загрузка шрифта — РЕАЛЬНЫЙ I/O. В fake-async зоне `testWidgets`
    // такой await не завершается никогда (тест «висит» до таймаута),
    // поэтому грузим внутри runAsync.
    await tester.runAsync(() async {
      final loader = FontLoader('Roboto')
        ..addFont(
          File(roboto!).readAsBytes().then((b) => ByteData.view(b.buffer)),
        );
      await loader.load();
    });

    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'Roboto',
          colorScheme: const ColorScheme.light(
            surface: Color(0xFFFFF8F6),
            onSurface: Color(0xFF231917),
            onSurfaceVariant: Color(0xFF53433F),
          ),
        ),
        home: Scaffold(
          backgroundColor: const Color(0xFFFFF8F6),
          body: RepaintBoundary(
            key: key,
            child: Container(
              width: 420,
              color: const Color(0xFFFFF8F6),
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Выполненные пункты',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  const SizedBox(height: 8),
                  const _PreviewSamples(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));

    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    late final ui.Image image;
    await tester.runAsync(() async {
      image = await boundary.toImage(pixelRatio: 3.0);
    });
    final bytes = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.png),
    );
    File('/tmp/strike_preview.png').writeAsBytesSync(
      bytes!.buffer.asUint8List(),
    );
  });
}

class _PreviewSamples extends StatelessWidget {
  const _PreviewSamples();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _line(theme, 'Одна строка привычки', 22.5, 1.3),
        _line(
          theme,
          'Длинная привычка в две строки: пить воду и делать зарядку по утрам',
          22.5,
          1.3,
        ),
        _line(theme, 'Задача поменьше', 19.5, 1.35),
      ],
    );
  }
}

Widget _line(ThemeData theme, String text, double size, double height) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: AnimatedStrikeText(
      text: text,
      struck: true,
      struckColor: StrikeStyle.textColor(theme),
      strikeColor: StrikeStyle.lineColor(theme),
      style: TextStyle(
        fontSize: size,
        height: height,
        color: theme.colorScheme.onSurface,
        fontFamily: 'Roboto',
      ),
    ),
  );
}

String? _findFont() {
  final home = Platform.environment['HOME'] ?? '/root';
  final candidates = <String>[
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
  ];
  final pub = Directory('$home/.pub-cache/hosted/pub.dev');
  if (pub.existsSync()) {
    for (final e in pub.listSync()) {
      if (!e.path.contains('shared_preferences')) continue;
      final p =
          '${e.path}/extension/devtools/build/assets/packages/devtools_app_shared/fonts/Roboto/Roboto-Regular.ttf';
      if (File(p).existsSync()) {
        candidates.insert(0, p);
        break;
      }
    }
  }
  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  return null;
}
