import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/widgets/smooth_tooltip.dart';
import 'package:agysha/utils/motion_prefs.dart';

Future<void> _showTooltip(
  WidgetTester tester,
  String message, {
  bool preferredAbove = true,
  ThemeData? anchorTheme,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: Theme(
            data: anchorTheme ?? ThemeData(),
            child: SmoothTooltip(
              message: message,
              preferredAbove: preferredAbove,
              waitDuration: Duration.zero,
              child: const Text('anchor'),
            ),
          ),
        ),
      ),
    ),
  );
  final center = tester.getCenter(find.text('anchor'));
  final gesture = await tester.startGesture(center);
  await tester.pump(const Duration(milliseconds: 60));
  await gesture.up();
  // Доводим появление пузыря до конца: первый тик тикера только привязывает
  // часы, поэтому кадр «устанавливающий» + кадр анимации.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// Внутренний Padding пузыря (тот, что вокруг текста).
Finder _bubblePaddingFinder(String message) => find
    .descendant(
      of: find.byType(Overlay),
      matching: find.ancestor(
        of: find.text(message),
        matching: find.byType(Padding),
      ),
    )
    .last;

Padding _bubblePadding(WidgetTester tester, String message) =>
    tester.widget<Padding>(_bubblePaddingFinder(message));

/// Проверка реальной геометрии, а не только свойств виджета: текст стоит
/// по центру ТЕЛА пузыря, а хвостик (6 px) лежит снаружи тела — со своей
/// стороны. Иначе подпись «съезжает» к краю.
void _expectBodyCentered(
  WidgetTester tester,
  String message, {
  required bool tailAbove,
}) {
  const tail = 6.0; // _kArrowH
  final textRect = tester.getRect(find.text(message));
  final box = tester.getRect(_bubblePaddingFinder(message));
  final body = tailAbove
      ? Rect.fromLTWH(box.left, box.top + tail, box.width, box.height - tail)
      : Rect.fromLTWH(box.left, box.top, box.width, box.height - tail);
  expect(textRect.center.dy, moreOrLessEquals(body.center.dy, epsilon: 1.0));
}

RenderParagraph _paragraph(WidgetTester tester, String message) {
  final paragraphs = tester.renderObjectList<RenderParagraph>(
    find.text(message, findRichText: true),
  );
  return paragraphs.last;
}

/// Пузырь тултипа — FadeTransition вокруг его текста; по нему видно, что
/// исчезание именно плавное, а не мгновенный Remove.
FadeTransition _bubble(WidgetTester tester, String message) {
  return tester.widget<FadeTransition>(
    find.descendant(
      of: find.byType(Overlay),
      matching: find.ancestor(
        of: find.text(message),
        matching: find.byType(FadeTransition),
      ),
    ),
  );
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('снекбарная палитра и прозрачная гладкая плашка ($brightness)', (
      tester,
    ) async {
      const message = 'Проверка плашки';
      final dark = brightness == Brightness.dark;
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF2C64A0),
        brightness: brightness,
      );
      await _showTooltip(
        tester,
        message,
        anchorTheme: ThemeData(colorScheme: scheme),
      );
      expect(
        _paragraph(tester, message).text.style!.color,
        scheme.onPrimaryContainer,
      );
      expect(find.byType(BackdropFilter), findsNothing);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find
            .ancestor(
              of: find.text(message),
              matching: find.byType(RepaintBoundary),
            )
            .first,
      );
      final raster = (await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        ))!;
        // A strip in the middle above the copy, away from the multicolour rim.
        final expected = scheme.primaryContainer.toARGB32() & 0x00FFFFFF;
        int maxColorError = 0;
        int minAlpha = 255;
        int maxAlpha = 0;
        for (var x = 26; x < image.width - 26; x++) {
          final index = (8 * image.width + x) * 4;
          for (var channel = 0; channel < 3; channel++) {
            final component = (expected >> (16 - channel * 8)) & 0xFF;
            final delta = (bytes.getUint8(index + channel) - component).abs();
            if (maxColorError < delta) maxColorError = delta;
          }
          final alpha = bytes.getUint8(index + 3);
          if (minAlpha > alpha) minAlpha = alpha;
          if (maxAlpha < alpha) maxAlpha = alpha;
        }
        image.dispose();
        return (maxColorError, minAlpha, maxAlpha);
      }))!;
      expect(raster.$1, lessThanOrEqualTo(2));
      final expectedAlpha = (255 * (dark ? 0.72 : 0.78)).round();
      expect(raster.$2, closeTo(expectedAlpha, 2));
      expect(raster.$3, closeTo(expectedAlpha, 2));
    });
  }

  testWidgets('подсказка плавно появляется и уходит после отпускания', (
    tester,
  ) async {
    const message = 'Плавная подсказка';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SmoothTooltip(
              message: message,
              waitDuration: Duration.zero,
              showDuration: Duration.zero,
              child: Text('anchor'),
            ),
          ),
        ),
      ),
    );
    final press = await tester.startGesture(
      tester.getCenter(find.text('anchor')),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final first = _bubble(tester, message).opacity.value;
    expect(first, greaterThan(0));
    expect(first, lessThan(0.35));
    await tester.pump(const Duration(milliseconds: 140));
    final later = _bubble(tester, message).opacity.value;
    expect(later, greaterThan(first));
    expect(later, lessThan(1));
    await tester.pump(const Duration(milliseconds: 120));
    expect(_bubble(tester, message).opacity.value, 1);
    await press.up();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_bubble(tester, message).opacity.value, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 110));
    expect(find.text(message), findsNothing);
  });

  testWidgets('видимый пузырь анимируется даже под выключенным TickerMode', (
    tester,
  ) async {
    const message = 'Подсказка поверх паузы';
    await tester.pumpWidget(
      const TickerMode(
        enabled: false,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SmoothTooltip(
                message: message,
                waitDuration: Duration.zero,
                showDuration: Duration.zero,
                child: Text('anchor'),
              ),
            ),
          ),
        ),
      ),
    );
    final press = await tester.startGesture(
      tester.getCenter(find.text('anchor')),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    expect(_bubble(tester, message).opacity.value, inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 220));
    expect(_bubble(tester, message).opacity.value, 1);
    await press.up();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(_bubble(tester, message).opacity.value, inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 230));
    expect(find.text(message), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('сдвиг при отпускании не прерывает показ подсказки', (tester) async {
    const message = 'Проверка удержания';
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Center(
      child:SmoothTooltip(message:message,child:Text('anchor')),
    ))));
    final press = await tester.startGesture(tester.getCenter(find.text('anchor')));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    await press.moveBy(const Offset(16, 5));
    await tester.pump();
    await press.up();
    await tester.pump(const Duration(milliseconds: 1050));
    expect(_bubble(tester, message).opacity.value, 1);
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
    expect(find.text(message), findsNothing);
  });

  testWidgets('раннее гашение не обрывает частично видимый пузырь', (
    tester,
  ) async {
    const message = 'Мягкий ранний выход';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SmoothTooltip(
              message: message,
              waitDuration: Duration.zero,
              child: Text('anchor'),
            ),
          ),
        ),
      ),
    );
    final press = await tester.startGesture(
      tester.getCenter(find.text('anchor')),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final opacity = _bubble(tester, message).opacity.value;
    expect(opacity, inExclusiveRange(0, 1));
    await press.cancel();
    await tester.pump();
    expect(_bubble(tester, message).opacity.value, closeTo(opacity, .01));
    await tester.pump(const Duration(milliseconds: 150));
    final leaving = _bubble(tester, message).opacity.value;
    expect(leaving, inExclusiveRange(0, opacity));
    await tester.pump(const Duration(milliseconds: 270));
    expect(find.text(message), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('без движения: подсказка видна сразу и уходит без фейда', (
    tester,
  ) async {
    MotionPrefs.enabled.value = true;
    addTearDown(() => MotionPrefs.enabled.value = false);
    const message = 'Подсказка без движения';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SmoothTooltip(
              message: message,
              waitDuration: Duration.zero,
              showDuration: Duration.zero,
              child: Text('anchor'),
            ),
          ),
        ),
      ),
    );
    final press = await tester.startGesture(
      tester.getCenter(find.text('anchor')),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(_bubble(tester, message).opacity.value, 1);
    await press.up();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.text(message), findsNothing);
  });

  testWidgets('текст тултипа не наследует fallback-стиль оверлея', (
    tester,
  ) async {
    const message = 'Проверка реальности';
    await _showTooltip(tester, message);

    final p = _paragraph(tester, message);
    final style = p.text.style!;
    // Жёлтое двойное подчёркивание из DefaultTextStyle.fallback должно уйти.
    expect(style.decoration, isNot(TextDecoration.underline));
    expect(style.decorationColor, isNot(const Color(0xFFFFFF00)));
    // Fallback-стиль ещё и monospace: если он протёк, замер ширины шёл другим
    // шрифтом, чем отрисовка, и последняя буква срезалась.
    expect(style.fontFamily, isNot('monospace'));
    expect(style.fontSize, 12);
    // Последняя буква не срезается: текст не выходит за свои ограничения.
    expect(p.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('длинная подпись переносится и не переполняет пузырь', (
    tester,
  ) async {
    const message =
        'Очень длинная подсказка, которая точно не влезает в одну строку пузыря';
    await _showTooltip(tester, message);

    final p = _paragraph(tester, message);
    expect(p.didExceedMaxLines, isFalse);
    expect(p.size.width, lessThanOrEqualTo(244));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'контроль: Text без Material в оверлее получает жёлтое подчёркивание',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  Overlay.of(context).insert(
                    OverlayEntry(builder: (_) => const Text('raw overlay')),
                  );
                },
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();

      final p = _paragraph(tester, 'raw overlay');
      expect(p.text.style!.decoration, TextDecoration.underline);
      expect(p.text.style!.decorationColor, const Color(0xFFFFFF00));
    },
  );

  testWidgets('пузырь над кнопкой: текст по центру тела, хвост снизу', (
    tester,
  ) async {
    const message = 'Привычки';
    await _showTooltip(tester, message);

    // Пузырь над кнопкой → хвост смотрит ВНИЗ, значит добавочные 6 px
    // стрелки достаются НИЖНЕЙ стороне. Если перепутать стороны, текст уезжает
    // вверх/вниз («тексты в тултипах съехали»).
    expect(
      _bubblePadding(tester, message).padding,
      const EdgeInsets.fromLTRB(11, 6, 11, 12),
    );
    _expectBodyCentered(tester, message, tailAbove: false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('пузырь под кнопкой: хвост сверху, стороны зеркалятся', (
    tester,
  ) async {
    const message = 'Назад';
    await _showTooltip(tester, message, preferredAbove: false);

    expect(
      _bubblePadding(tester, message).padding,
      const EdgeInsets.fromLTRB(11, 12, 11, 6),
    );
    _expectBodyCentered(tester, message, tailAbove: true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('уход с экрана: пузырь доигрывает плавное исчезание', (
    tester,
  ) async {
    const message = 'Проверка реальности';
    await _showTooltip(tester, message);
    expect(find.text(message), findsOneWidget);

    // «Смена экрана»: владелец-кнопка исчезает, а тултип ещё горит.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Center(child: const SizedBox.shrink())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    // Пузырь НЕ снят резко: он всё ещё в оверлее и на середине фейда.
    expect(find.text(message), findsOneWidget);
    expect(_bubble(tester, message).opacity.value, lessThan(1.0));
    expect(_bubble(tester, message).opacity.value, greaterThan(0.0));

    // После длительности фейда пузырь убирается полностью.
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(message), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('повторный тап плавно убирает пузырь и не открывает его снова', (
    tester,
  ) async {
    const message = 'Привычки';
    await _showTooltip(tester, message);
    final center = tester.getCenter(find.text('anchor'));

    final gesture = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text(message), findsOneWidget);
    expect(_bubble(tester, message).opacity.value, lessThan(1.0));
    expect(_bubble(tester, message).opacity.value, greaterThan(0.0));

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text(message), findsNothing);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(message), findsNothing);

    // A deliberately new hold still opens this same tooltip.
    final next = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(message), findsOneWidget);
    await next.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(message), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('зажатие кнопки не выполняет действие при отпускании', (
    tester,
  ) async {
    const message = 'Настройки';
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SmoothTooltip(
              message: message,
              child: IconButton(
                icon: const Icon(Icons.settings),
                onPressed: () => taps++,
              ),
            ),
          ),
        ),
      ),
    );
    final anchor = find.byIcon(Icons.settings);
    final finger = await tester.startGesture(tester.getCenter(anchor));
    await tester.pump(const Duration(milliseconds: 201));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_bubble(tester, message).opacity.value, 1);
    await finger.up();
    await tester.pump();
    expect(taps, 0);
    await tester.pump(const Duration(milliseconds: 1050));
    expect(_bubble(tester, message).opacity.value, 1);

    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(_bubble(tester, message).opacity.value, inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(message), findsNothing);

    await tester.tap(anchor);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(taps, 1);
    expect(find.text(message), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('серия коротких тапов не копит отложенную подсказку', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SmoothTooltip(
              message: 'Подсказка',
              child: const Text('anchor'),
            ),
          ),
        ),
      ),
    );
    final anchor = find.text('anchor');
    for (var i = 0; i < 6; i++) {
      final tap = await tester.startGesture(tester.getCenter(anchor));
      await tester.pump(const Duration(milliseconds: 45));
      await tap.up();
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Подсказка'), findsNothing);
  });
}
