import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/smooth_typing.dart';

/// Суммарная «чернота» картинки. Буква появляется из полной прозрачности —
/// значит на старте анимации чернил почти нет, к концу их максимум.
Future<double> _ink(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  var sum = 0.0;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final bytes = data!.buffer.asUint8List();
    for (var i = 0; i < bytes.length; i += 4) {
      // «Чернила» поверх белого: прозрачные пиксели не считаем вовсе.
      sum += (255 - bytes[i]) * bytes[i + 3] / 255;
    }
    image.dispose();
  });
  return sum;
}

Widget _host(
  TextEditingController controller, {
  bool enabled = true,
  bool smoothCursor = false,
  bool animateHeight = false,
  int? minLines,
}) {
  return MaterialApp(
    home: Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: RepaintBoundary(
          key: const ValueKey('shot'),
          child: SizedBox(
            width: 300,
            child: SmoothTyping(
              controller: controller,
              color: Colors.black,
              enabled: enabled,
              smoothCursor: smoothCursor,
              animateHeight: animateHeight,
              builder: (style) => TextField(
                controller: controller,
                style: style,
                minLines: minLines,
                maxLines: null,
                decoration: const InputDecoration(border: InputBorder.none),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Прямоугольник, который реально занят «чернилами».
Future<Rect?> _bounds(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  Rect? result;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final bytes = data!.buffer.asUint8List();
    final w = image.width;
    final h = image.height;
    var minX = w, minY = h, maxX = -1, maxY = -1;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (bytes[(y * w + x) * 4 + 3] > 8) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    if (maxX >= 0) {
      result = Rect.fromLTRB(
        minX.toDouble(),
        minY.toDouble(),
        maxX + 1.0,
        maxY + 1.0,
      );
    }
    image.dispose();
  });
  return result;
}

void main() {
  testWidgets('multiline field grows and shrinks through intermediate heights', (tester) async {
    final c = TextEditingController(text: 'a');
    addTearDown(c.dispose);
    await tester.pumpWidget(_host(c, minLines: 1, animateHeight: true));
    double height() => tester.getSize(find.byType(SmoothTyping)).height;
    final short = height();
    c.text = 'a\nb\nc\nd';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final growing = height();
    await tester.pump(const Duration(milliseconds: 400));
    final tall = height();
    expect(growing, inExclusiveRange(short, tall));
    c.text = 'a';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(height(), inExclusiveRange(short, tall));
    await tester.pump(const Duration(milliseconds: 400));
    expect(height(), short);
  });

  testWidgets('капля следует за курсором при смене строки и потере фокуса', (
    tester,
  ) async {
    final c = TextEditingController(text: 'первая\nвторая\nтретья');
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmoothTyping(
            controller: c,
            smoothCursor: true,
            builder: (style) => Builder(
              builder: (context) => TextField(
                style: style,
                controller: c,
                selectionControls: SmoothTyping.handles(context),
                showCursor: !SmoothTyping.animatedCaret(context),
                minLines: 5,
                maxLines: 5,
              ),
            ),
          ),
        ),
      ),
    );
    final field = find.byType(TextField);
    await tester.tapAt(tester.getTopLeft(field) + const Offset(22, 16));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(tester.widget<TextField>(field).selectionControls, isNotNull);
    expect(tester.widget<EditableText>(find.byType(EditableText)).showCursor,isFalse);
    c.selection = const TextSelection(baseOffset: 1, extentOffset: 9);
    await tester.pump();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).selectionColor,
      Colors.transparent,
    );
    await tester.tapAt(tester.getTopLeft(field) + const Offset(52, 61));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    expect(tester.takeException(), isNull);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'курсор проходит промежуточную позицию при переносе на три строки',
    (tester) async {
      EditableText.debugDeterministicCursor = true;
      addTearDown(() => EditableText.debugDeterministicCursor = false);
      final c = TextEditingController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_host(c, minLines: 7, smoothCursor: true));
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final first = await _bounds(tester);
      c.value = const TextEditingValue(
        text: '\n\n\n',
        selection: TextSelection.collapsed(offset: 3),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 170));
      final mid = await _bounds(tester);
      await tester.pump(const Duration(milliseconds: 240));
      final end = await _bounds(tester);
      expect(mid!.top, greaterThan(first!.top));
      expect(mid.bottom, lessThan(end!.bottom));
      expect(mid.height, closeTo(first.height, 2));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'При переносе на четыре строки нет скачка в первом кадре и при развороте',
    (tester) async {
      final c = TextEditingController(text: 'Текст');
      addTearDown(c.dispose);
      await tester.pumpWidget(_host(c, minLines: 7));
      await tester.pumpAndSettle();
      final initial = (await _bounds(tester))!.top;
      c.text = '\n\n\n\nТекст';
      await tester.pump();
      expect((await _bounds(tester))!.top, closeTo(initial, 1));
      await tester.pump(const Duration(milliseconds: 195));
      final middle = (await _bounds(tester))!.top;
      expect(middle, greaterThan(initial + 15));
      c.text = 'Текст';
      await tester.pump();
      expect((await _bounds(tester))!.top, closeTo(middle, 1));
      await tester.pumpAndSettle();
      expect((await _bounds(tester))!.top, closeTo(initial, 1));
    },
  );

  testWidgets('Существующая строка плавно переезжает при переносе и возврате', (
    tester,
  ) async {
    final c = TextEditingController(text: 'Текст');
    addTearDown(c.dispose);
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();
    final before = (await _bounds(tester))!.top;
    c.text = '\nТекст';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    final middle = (await _bounds(tester))!.top;
    await tester.pumpAndSettle();
    final after = (await _bounds(tester))!.top;
    expect(middle, inExclusiveRange(before + 1, after - 1));
    c.text = 'Текст';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(
      (await _bounds(tester))!.top,
      inExclusiveRange(before + 1, after - 1),
    );
    await tester.pumpAndSettle();
    expect((await _bounds(tester))!.top, closeTo(before, 1));
  });

  testWidgets('поле получает прозрачный текст, а буквы рисует наш слой', (
    tester,
  ) async {
    final controller = TextEditingController();
    TextStyle? received;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmoothTyping(
            controller: controller,
            builder: (style) {
              received = style;
              return const SizedBox(width: 10, height: 10);
            },
          ),
        ),
      ),
    );
    expect(received, isNotNull);
    expect(
      received!.color!.a,
      0.0,
      reason: 'настоящее поле должно быть невидимым',
    );
  });

  testWidgets('буквы проявляются постепенно, а не вспыхивают', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(_host(controller));
    expect(await _ink(tester), 0.0, reason: 'пустое поле — нечего рисовать');

    controller.text = 'MMMM';
    await tester.pump();
    final birth = await _ink(tester);

    await tester.pump(const Duration(milliseconds: 40));
    final mid = await _ink(tester);

    await tester.pump(const Duration(milliseconds: 400));
    final done = await _ink(tester);

    expect(
      birth,
      lessThan(mid),
      reason: 'в момент рождения буква ещё почти прозрачна',
    );
    expect(
      mid,
      lessThan(done),
      reason: 'в середине анимации буква ещё не добрала плотность',
    );
    expect(done, greaterThan(0), reason: 'к концу буквы полностью видны');
  });

  testWidgets('буква гаснет при стирании, а не исчезает рывком', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(_host(controller));

    controller.text = 'MMMM';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final full = await _ink(tester);
    expect(full, greaterThan(0));

    controller.text = 'MMM';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final fading = await _ink(tester);

    await tester.pump(const Duration(milliseconds: 400));
    final gone = await _ink(tester);

    expect(fading, greaterThan(gone), reason: 'удалённая буква ещё догорает');
    expect(fading, lessThan(full), reason: 'и уже не такая плотная, как была');

    // Three IME updates before a single paint must fade all three letters.
    controller.text = 'MM';
    controller.text = 'M';
    controller.clear();
    await tester.pump();
    expect(await _ink(tester), greaterThan(gone * .88));
    await tester.pump(const Duration(milliseconds: 220));
    expect(await _ink(tester), lessThan(gone * .05));
  });

  testWidgets('стёртая буква гаснет долго, а не пропадает за первые кадры', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(_host(controller));

    controller.text = 'MMMM';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final full = await _ink(tester);
    expect(full, greaterThan(0));

    controller.text = 'MMM';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final early = await _ink(tester);

    await tester.pump(const Duration(milliseconds: 160));
    final middle = await _ink(tester);

    await tester.pump(const Duration(milliseconds: 500));
    final done = await _ink(tester);

    // Три оставшиеся буквы — это примерно 3/4 прежних чернил. Если бы
    // удалённая буква гасла рывком (easeOut), уже на 40 мс осталось бы
    // меньше 80%: призрак почти исчез бы в первом кадре.
    expect(
      early,
      greaterThan(full * 0.93),
      reason: 'в начале стирания удалённая буква ещё почти непрозрачна',
    );
    expect(middle, lessThan(early), reason: 'к середине она уже растворяется');
    expect(middle, greaterThan(full * 0.78), reason: 'но не исчезает рывком');
    expect(done, lessThan(middle), reason: 'к концу призрак гаснет совсем');
    expect(done, greaterThan(full * 0.7), reason: 'остальные буквы на месте');
  });

  testWidgets('одиночное стирание после паузы остаётся долгим', (tester) async {
    // Призрак не должен укорачиваться от того, что до него уже стирали:
    // короткая жизнь (110 мс) положена только потоку удержания «стереть».
    final controller = TextEditingController();
    await tester.pumpWidget(_host(controller));

    controller.text = 'MMMM';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // Первое удаление задаёт метку «только что стирали».
    controller.text = 'MMM';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final full = await _ink(tester);

    // Пауза: тикер остановлен, анимационные часы стоят. Второе удаление
    // должно считаться одиночным, а не «быстрым».
    controller.text = 'MM';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final early = await _ink(tester);

    expect(
      early,
      greaterThan(full * 0.85),
      reason:
          'призрак второго удаления должен гаснуть так же долго, как первый',
    );
  });

  testWidgets('гаснущая буква не уезжает вниз', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(_host(controller));
    controller.text = 'Hello world';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    final before = await _bounds(tester);
    controller.text = 'Hello worl';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final during = await _bounds(tester);

    expect(before, isNotNull);
    expect(during, isNotNull);
    expect(
      during!.bottom,
      closeTo(before!.bottom, 1.0),
      reason:
          'призрак рисовался от верха рамки выделения, а не от верха строки, '
          'и буква при стирании опускалась на 4–6 px',
    );
    expect(during.top, closeTo(before.top, 1.0));
  });

  testWidgets('наш слой рисует буквы ровно там же, где поле', (tester) async {
    // Нативный рендер (эффект выключен — поле рисует текст само).
    final nativeCtrl = TextEditingController(text: 'Wg');
    await tester.pumpWidget(_host(nativeCtrl, enabled: false));
    await tester.pump();
    final native = await _bounds(tester);

    // Наш слой (эффект включён).
    final smoothCtrl = TextEditingController();
    await tester.pumpWidget(_host(smoothCtrl));
    smoothCtrl.text = 'Wg';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final overlay = await _bounds(tester);

    expect(
      native,
      isNotNull,
      reason: 'нативное поле должно было что-то нарисовать',
    );
    expect(overlay, isNotNull, reason: 'наш слой должен был что-то нарисовать');
    expect(overlay!.left, closeTo(native!.left, 1.0));
    expect(overlay.top, closeTo(native.top, 1.0));
    expect(overlay.right, closeTo(native.right, 1.0));
    expect(overlay.bottom, closeTo(native.bottom, 1.0));
  });

  testWidgets('длинная строка в узком поле: слой едет вместе с прокруткой', (
    tester,
  ) async {
    Future<Rect?> shot(bool enabled) async {
      final c = TextEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.white,
            body: Center(
              child: RepaintBoundary(
                key: const ValueKey('shot'),
                child: SizedBox(
                  width: 60,
                  child: SmoothTyping(
                    controller: c,
                    enabled: enabled,
                    color: Colors.black,
                    builder: (style) => TextField(
                      controller: c,
                      style: style,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        isCollapsed: true,
                        isDense: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      tester.testTextInput.enterText('MMMMMMMMMM');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      return _bounds(tester);
    }

    final native = await shot(false);
    final overlay = await shot(true);

    expect(native, isNotNull);
    expect(overlay, isNotNull);
    expect(overlay!.left, closeTo(native!.left, 1.5));
    expect(overlay.top, closeTo(native.top, 1.5));
    expect(overlay.right, closeTo(native.right, 1.5));
    expect(overlay.bottom, closeTo(native.bottom, 1.5));
  });

  testWidgets('многострочное поле с лимитом строк: текст не уезжает за поле', (
    tester,
  ) async {
    // 8 строк в поле с maxLines: 5: поле прокручивает текст внутри себя.
    // Слой обязан разложить ВЕСЬ текст и обрезать его границами поля — ровно
    // так же, как это делает само поле (RenderEditable капает раскладку по
    // строкам только при maxLines == 1).
    //
    // Как было: слой капнул раскладку по maxLines поля (5 строк), поэтому
    // начиная с шестой строки набранное вообще не рисовалось («в поле
    // пишется пустая строка»), а верхние строки при прокрутке уезжали за
    // верхнюю границу поля (те самые «заезжает не внутри поля»).
    const text = 'M\nM\nM\nMMMM\nMMMM\nMMMM\nMMMM\nMMMM';

    Future<Rect?> shot({required bool enabled}) async {
      final c = TextEditingController(text: text);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.white,
            body: Center(
              child: RepaintBoundary(
                key: const ValueKey('shot'),
                child: Padding(
                  // Рамка вокруг поля заметно шире строки: именно в неё
                  // раньше «вытекал» уехавший за поле текст.
                  padding: const EdgeInsets.all(40),
                  child: SizedBox(
                    width: 160,
                    child: SmoothTyping(
                      controller: c,
                      enabled: enabled,
                      color: Colors.black,
                      builder: (style) => TextField(
                        controller: c,
                        style: style,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isCollapsed: true,
                          isDense: true,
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
      await tester.pump();
      // Ставим внутреннюю прокрутку поля в середину текста: так же, как
      // поле оказывается после свайпа по тексту / набора за пятой строкой.
      tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .jumpTo(48);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      return _bounds(tester);
    }

    final native = await shot(enabled: false);
    final overlay = await shot(enabled: true);

    expect(native, isNotNull, reason: 'нативное поле должно что-то нарисовать');
    expect(overlay, isNotNull, reason: 'наш слой должен что-то нарисовать');
    expect(
      overlay!.top,
      closeTo(native!.top, 1.5),
      reason: 'строки не должны уезжать ВЫШЕ поля',
    );
    expect(
      overlay.bottom,
      closeTo(native.bottom, 1.5),
      reason: 'нижние строки не должны пропадать',
    );
    expect(overlay.left, closeTo(native.left, 1.5));
    expect(overlay.right, closeTo(native.right, 1.5));
  });

  testWidgets('обёртка не сжимает поле: ширина как у родителя', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: SmoothTyping(
                controller: controller,
                builder: (style) => TextField(
                  controller: controller,
                  style: style,
                  decoration: const InputDecoration(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(TextField)).width, 200);
  });

  testWidgets('поле в Row/Expanded заполняет свою долю', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: <Widget>[
              const SizedBox(width: 40),
              Expanded(
                child: SmoothTyping(
                  controller: controller,
                  builder: (style) => TextField(
                    controller: controller,
                    style: style,
                    decoration: const InputDecoration(),
                  ),
                ),
              ),
              const SizedBox(width: 40),
            ],
          ),
        ),
      ),
    );
    final expanded = tester.getSize(find.byType(Expanded)).width;
    expect(tester.getSize(find.byType(TextField)).width, expanded);
  });

  testWidgets('слой не перехватывает тап: поле получает фокус', (tester) async {
    final controller = TextEditingController();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: SmoothTyping(
                controller: controller,
                builder: (style) => TextField(
                  controller: controller,
                  focusNode: focus,
                  style: style,
                  decoration: const InputDecoration(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('поле без эффекта рисует текст обычным цветом', (tester) async {
    final controller = TextEditingController();
    TextStyle? received;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmoothTyping(
            controller: controller,
            enabled: false,
            builder: (style) {
              received = style;
              return const SizedBox(width: 10, height: 10);
            },
          ),
        ),
      ),
    );
    expect(received!.color!.a, greaterThan(0.0));
  });
}
