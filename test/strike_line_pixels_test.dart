import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/animated_strike_text.dart';

/// Verify the painted marks rather than matching painter source literals.
void main() {
  /// Рисует текст в RepaintBoundary и возвращает пиксели.
  Future<ui.Image> render(
    WidgetTester tester, {
    required String text,
    required double fontSize,
    double width = 400,
  }) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: Container(
              width: width,
              color: const Color(0xFFFFFFFF),
              padding: const EdgeInsets.all(16),
              child: AnimatedStrikeText(
                text: text,
                struck: true,
                // Красный контрастирует с чёрными глифами Ahem.
                strikeColor: const Color(0xFFFF0000).withValues(alpha: 0.45),
                struckColor: const Color(0xFF000000),
                style: TextStyle(
                  fontSize: fontSize,
                  color: const Color(0xFF000000),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // Анимация прорисовки — дорисовываем до конца.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    late final ui.Image image;
    await tester.runAsync(() async {
      image = await boundary.toImage();
    });
    return image;
  }

  /// Толщина красной линии по каждому столбцу: сколько пикселей подряд.
  Future<List<int>> thicknessProfile(
    WidgetTester tester,
    ui.Image image,
  ) async {
    final data = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final bytes = data!.buffer.asUint8List();
    final w = image.width, h = image.height;
    final result = <int>[];
    for (var x = 0; x < w; x++) {
      var count = 0;
      for (var y = 0; y < h; y++) {
        final i = (y * w + x) * 4;
        final r = bytes[i], g = bytes[i + 1], b = bytes[i + 2];
        if (r - g > 24 && r - b > 24) count++;
      }
      result.add(count);
    }
    return result;
  }

  testWidgets('черта непрерывна и покрывает всю ширину текста', (tester) async {
    final image = await render(tester, text: 'Привычка', fontSize: 22);
    final profile = await thicknessProfile(tester, image);
    final runs = <int>[];
    var length = 0;
    for (final thickness in [...profile, 0]) {
      if (thickness != 0) {
        length++;
      } else if (length != 0) {
        runs.add(length);
        length = 0;
      }
    }
    expect(runs, hasLength(1));
    expect(runs.single, closeTo('Привычка'.length * 22, 4));
    expect(profile.indexWhere((height) => height > 0), closeTo(16, 2));
  });

  testWidgets('у черты тонкая сердцевина и плавный изгиб', (tester) async {
    final image = await render(tester, text: 'Задача', fontSize: 22);
    final data = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final bytes = data!.buffer.asUint8List();
    bool marked(int x, int y) {
      final i = (y * image.width + x) * 4;
      return bytes[i] - bytes[i + 1] > 24 && bytes[i] - bytes[i + 2] > 24;
    }

    final profile = await thicknessProfile(tester, image);
    final left = profile.indexWhere((height) => height > 0);
    final right = profile.indexWhere((height) => height == 0, left) - 1;
    List<int> rows(int x) => [
      for (var y = 0; y < image.height; y++)
        if (marked(x, y)) y,
    ];
    final centers = <double>[];
    for (var x = left + 2; x < right - 1; x++) {
      final pixels = rows(x);
      expect(pixels.length, inInclusiveRange(1, 4));
      expect(pixels.last - pixels.first + 1, pixels.length);
      final center = (pixels.first + pixels.last) / 2;
      if (centers.isNotEmpty) expect(center, closeTo(centers.last, 1));
      centers.add(center);
    }
    centers.sort();
    expect(centers.last - centers.first, inInclusiveRange(1, 3));
  });

  test('все три экрана берут вид зачёркивания из одного места', () {
    // Копипаста уже разъезжалась: в задачах и привычках стояли одинаковые
    // цвета, а в проверках реальности — другие. Теперь источник один.
    for (final path in const [
      'lib/screens/habits_screen.dart',
      'lib/screens/tasks_screen.dart',
      'lib/screens/reality_checks_screen.dart',
    ]) {
      final src = File(path).readAsStringSync();
      expect(
        src.contains('StrikeStyle.textColor('),
        isTrue,
        reason: '$path должен брать цвет отмеченного текста из StrikeStyle',
      );
      expect(
        src.contains('StrikeStyle.lineColor('),
        isTrue,
        reason: '$path должен брать цвет линии из StrikeStyle',
      );
      expect(
        src.contains('Colors.red.shade500'),
        isFalse,
        reason: '$path: цвет линии задаётся в StrikeStyle, а не на месте',
      );
    }
  });

  testWidgets('линия действительно полупрозрачная', (tester) async {
    // Живой баг: `AnimatedStrikeText` принудительно ставил линии
    // `alpha: 1.0`, поэтому настройка прозрачности не работала вовсе —
    // владелец менял её и видел «нихуя не изменилось».
    //
    // Мерить надо ЗЕЛЁНЫЙ канал, и вот почему: линия красная (255,0,0) и
    // лежит на белом фоне. При alpha 0.45 над белым получается
    // (255, 140, 140) — красный канал остаётся 255 при ЛЮБОЙ прозрачности,
    // поэтому он ничего не различает. Зелёный же честно показывает смесь:
    // непрозрачная линия = 0, полупрозрачная ≈ 140.
    final image = await render(tester, text: 'Прозрачность', fontSize: 22);
    final data = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final bytes = data!.buffer.asUint8List();
    final w = image.width, h = image.height;
    final greens = <int>[];
    for (var x = 0; x < w; x++) {
      for (var y = 0; y < h; y++) {
        final i = (y * w + x) * 4;
        final r = bytes[i], g = bytes[i + 1], b = bytes[i + 2];
        if (r - g > 24 && r - b > 24) greens.add(g);
      }
    }
    expect(greens, isNotEmpty, reason: 'линию не нашли');
    greens.sort();
    final medianGreen = greens[greens.length ~/ 2];
    expect(
      medianGreen,
      greaterThan(60),
      reason:
          'зелёный $medianGreen: линия сплошная, прозрачность '
          'не применяется (сплошная дала бы 0)',
    );
    expect(
      medianGreen,
      lessThan(220),
      reason: 'зелёный $medianGreen: линия почти не видна',
    );
  });

  testWidgets('текст плавно меняет прозрачность в обе стороны', (tester) async {
    Future<void> setDone(bool done) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: AnimatedStrikeText(
          text: 'Task',
          style: const TextStyle(fontSize: 22, color: Color(0xFF141414)),
          struckColor: const Color(0x99141414),
          struck: done,
        ),
      ),
    );
    double alpha() {
      final label = tester.widget<RichText>(find.byType(RichText));
      return label.text.style!.color!.a;
    }

    await setDone(false);
    expect(alpha(), 1);
    await setDone(true);
    await tester.pump(const Duration(milliseconds: 520));
    final fadingOut = alpha();
    expect(fadingOut, inExclusiveRange(.6, 1));
    await tester.pump(const Duration(milliseconds: 680));
    expect(alpha(), closeTo(.6, .001));
    await setDone(false);
    await tester.pump(const Duration(milliseconds: 520));
    final fadingIn = alpha();
    expect(fadingIn, inExclusiveRange(.6, 1));
    await tester.pump(const Duration(milliseconds: 680));
    expect(alpha(), 1);
  });

  testWidgets('перенесённые строки гаснут по очереди и обратно', (
    tester,
  ) async {
    const title = 'AAAA BBBB CCCC';
    final capture = GlobalKey();
    Future<void> setDone(bool done) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: capture,
            child: Container(
              color: const Color(0xFFFFFFFF),
              width: 100,
              child: AnimatedStrikeText(
                text: title,
                style: const TextStyle(fontSize: 18, color: Color(0xFF141414)),
                struckColor: const Color(0x99141414),
                struck: done,
                strikeColor: const Color(0xAAFF0000),
              ),
            ),
          ),
        ),
      ),
    );
    final label = find.byType(RichText);
    List<double> alphaByLine() {
      final span = tester.widget<RichText>(label).text as TextSpan;
      expect(span.toPlainText(), title);
      return [
        for (final line in span.children!.cast<TextSpan>())
          (line.children!.first as TextSpan).style!.color!.a,
      ];
    }

    Future<List<int>> marksByRow() async {
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!.buffer.asUint8List();
          final counts = List<int>.filled(3, 0);
          for (var y = 0; y < image.height; y++) {
            for (var x = 0; x < image.width; x++) {
              final offset = (y * image.width + x) * 4;
              if (data[offset] - data[offset + 1] > 28) {
                counts[y * 3 ~/ image.height]++;
              }
            }
          }
          return counts;
        } finally {
          image.dispose();
        }
      }))!;
    }

    await setDone(false);
    final frame = tester.getRect(label);
    await setDone(true);
    await tester.pump(const Duration(milliseconds: 440));
    final entering = alphaByLine();
    expect(entering, hasLength(3));
    expect(entering.first, lessThan(.75));
    expect(entering.first, lessThan(entering[1]));
    expect(entering.last, 1);
    final enteringMarks = await marksByRow();
    expect(enteringMarks.first, greaterThan(0));
    expect(enteringMarks.last, 0);
    expect(tester.getRect(label), frame);
    await tester.pump(const Duration(milliseconds: 740));
    expect(alphaByLine(), everyElement(closeTo(.6, .001)));

    await setDone(false);
    await tester.pump(const Duration(milliseconds: 440));
    final leaving = alphaByLine();
    expect(leaving.first, closeTo(.6, .001));
    expect(leaving.last, greaterThan(leaving[1]));
    expect(leaving.last, greaterThan(.85));
    final leavingMarks = await marksByRow();
    expect(leavingMarks.first, greaterThan(0));
    expect(leavingMarks.last, 0);
    expect(tester.getRect(label), frame);
    await tester.pump(const Duration(milliseconds: 740));
    expect(tester.widget<RichText>(label).text.style!.color!.a, 1);
  });

  testWidgets('без отметки ничего не нарисовано', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            color: const Color(0xFFFFFFFF),
            padding: const EdgeInsets.all(16),
            child: const AnimatedStrikeText(
              text: 'Чистая задача',
              struck: false,
              strikeColor: Color(0xFFFF0000),
              style: TextStyle(fontSize: 22, color: Color(0xFF000000)),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));

    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await tester.runAsync(boundary.toImage);
    final profile = await thicknessProfile(tester, image!);
    expect(
      profile.every((t) => t == 0),
      isTrue,
      reason: 'линия не должна быть',
    );
  });
}
