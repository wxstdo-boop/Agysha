import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/utils/design_tokens.dart';
import 'package:agysha/utils/icon_map.dart';
import 'package:agysha/widgets/icon_picker_sheet.dart';

// Match Agysha's app-wide physics. A default Android MaterialApp would
// already inherit clamping and would hide the picker regression.
class _BouncingHostBehavior extends MaterialScrollBehavior {
  const _BouncingHostBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics();
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

const double _gap = 6.0;

Offset _tileCenter(WidgetTester tester, int index) {
  final list = find.byKey(const ValueKey('icon_picker_rows'));
  final rect = tester.getRect(list);
  final scroll = tester.state<ScrollableState>(
    find.descendant(of: list, matching: find.byType(Scrollable)),
  );
  final width = (rect.width - _gap * 7) / 8;
  final height = width / 1.05;
  return rect.topLeft +
      Offset(
        index % 8 * (width + _gap) + width / 2,
        index ~/ 8 * (height + _gap) + height / 2 - scroll.position.pixels,
      );
}

void main() {
  test('picker texture matches the catalogue order', () async {
    final cells = await File('test/picker_cells.txt').readAsString();
    expect(
      HabitTaskIconList.picker.map((icon) => icon.codePoint.toRadixString(16)),
      orderedEquals(cells.trim().split(' ')),
      reason: 'Regenerate with flutter test tool/render_picker_atlas.dart',
    );
  });

  testWidgets('atlas paints both selected and normal glyphs', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.runAsync(() async {
      await precacheImage(
        const ExactAssetImage('assets/picker.webp'),
        tester.element(find.byType(ScaffoldMessenger)),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 400,
              height: 420,
              child: IconPickerSheet(
                selectedCodePoint: HabitTaskIconList.picker.first.codePoint,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    // A single shared atlas supplies all glyphs and backgrounds. Painting
    // the block never needs a separate full-resolution offscreen image.
    final blockPaint = find.descendant(
      of: find.byKey(const ValueKey('icon_picker_block_0')),
      matching: find.byType(CustomPaint),
    );
    final painter = tester.widget<CustomPaint>(blockPaint).painter!;
    final blockSize = tester.getSize(blockPaint);
    void paintBlock(Canvas canvas) => painter.paint(canvas, blockSize);
    expect(paintBlock, paintsExactlyCountTimes(#drawImageRect, 0));
    expect(paintBlock, paintsExactlyCountTimes(#drawRRect, 0));
    expect(paintBlock, paintsExactlyCountTimes(#drawRawAtlas, 1));

    final centers = [
      for (final i in [0, 1, 23, 24])
        boundary.globalToLocal(_tileCenter(tester, i)),
    ];
    final contrast = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final values = <int>[];
      for (final center in centers) {
        var low = 765, high = 0;
        for (var y = -18; y < 18; y++) {
          for (var x = -18; x < 18; x++) {
            final px =
                4 *
                (image.width * ((2 * center.dy).round() + y) +
                    (2 * center.dx).round() +
                    x);
            final sum =
                data.getUint8(px) +
                data.getUint8(px + 1) +
                data.getUint8(px + 2);
            if (sum < low) low = sum;
            if (sum > high) high = sum;
          }
        }
        values.add(high - low);
      }
      image.dispose();
      return values;
    });
    expect(contrast, everyElement(greaterThan(60)));
  });

  testWidgets('сжатие плитки идёт одним каналом на всю сетку', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 420,
            child: IconPickerSheet(selectedCodePoint: Icons.bolt.codePoint),
          ),
        ),
      ),
    );

    // Считаем только шторку: у страницы маршрута свой ScaleTransition
    // (переход Material), к плиткам он не относится.
    final tilePresses = find.descendant(
      of: find.byType(IconPickerSheet),
      matching: find.byType(ScaleTransition),
    );

    // В покое ни одна плитка не держит анимации нажатия.
    expect(tilePresses, findsNothing);

    final gesture = await tester.startGesture(_tileCenter(tester, 0));
    // Press feedback is visible before a tap recognizer's 100 ms deadline.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 35));

    expect(tilePresses, findsOneWidget, reason: 'сжимается ровно одна плитка');
    final scale = tester.widget<ScaleTransition>(tilePresses).scale.value;
    expect(scale, greaterThan(0.9));
    expect(scale, lessThan(1.0));

    // Палец поехал — это свайп: накладка исчезает сразу, а не едет за
    // прокруткой ещё 125 мс обратной анимации.
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    expect(tilePresses, findsNothing);

    // Отпускание вне тапа (жест отменили) возвращает плитку и снимает канал.
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tilePresses, findsNothing);
  });

  testWidgets('compact red grip dismisses without stealing grid swipes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => IconPickerSheet.show(context, 0),
              child: const Text('Open picker'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    final grid = find.byKey(const ValueKey('icon_picker_rows'));
    final picker = find.byType(IconPickerSheet);
    final grip = find.byKey(const ValueKey('icon_picker_red_grip'));
    final gripRect = tester.getRect(grip);
    final title = find
        .descendant(of: picker, matching: find.byType(Text))
        .first;
    final decoration =
        tester
                .widget<DecoratedBox>(
                  find
                      .ancestor(of: grip, matching: find.byType(DecoratedBox))
                      .first,
                )
                .decoration
            as BoxDecoration;
    expect(decoration.color, BrandColors.blood.withValues(alpha: .45));
    expect(gripRect.size, const Size(40, 4));
    expect(gripRect.top - tester.getTopLeft(picker).dy, 16);
    expect(tester.getTopLeft(title).dy - gripRect.bottom, 16);
    await tester.fling(grid, const Offset(0, -180), 1700);
    await tester.pumpAndSettle();
    await tester.fling(grid, const Offset(0, 170), 1700);
    await tester.pumpAndSettle();
    expect(grid, findsOneWidget);
    await tester.flingFrom(gripRect.center, const Offset(0, 100), 1200);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('paused touch resumes without inheriting a bouncing dead zone', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        scrollBehavior: _BouncingHostBehavior(),
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 420,
            child: IconPickerSheet(selectedCodePoint: 0),
          ),
        ),
      ),
    );
    final position = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(const ValueKey('icon_picker_rows')),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    final drag = position.drag(
      DragStartDetails(sourceTimeStamp: Duration.zero),
      () {},
    );
    void sample(double dy, int milliseconds) {
      drag.update(
        DragUpdateDetails(
          globalPosition: Offset.zero,
          delta: Offset(0, dy),
          primaryDelta: dy,
          sourceTimeStamp: Duration(milliseconds: milliseconds),
        ),
      );
    }

    sample(-52, 16);
    final beforePause = position.pixels;
    expect(beforePause, closeTo(52, .01));
    // A native vertical drag sees a zero primary-axis delta while a finger
    // pauses/moves sideways, then a short update as the user resumes.
    sample(0, 100);
    expect(position.pixels, closeTo(beforePause, .01));
    // The first actual movement after a pause must move the content.
    sample(-2, 116);
    expect(position.pixels, closeTo(beforePause + 2, .01));
    sample(-2, 132);
    expect(position.pixels, closeTo(beforePause + 4, .01));
    drag.cancel();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'scroll reuses every block and submits only the viewport layers',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 420,
              child: IconPickerSheet(selectedCodePoint: 0),
            ),
          ),
        ),
      );
      final list = find.byKey(const ValueKey('icon_picker_rows'));
      final blocks = find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            key.value.startsWith('icon_picker_block_');
      }, skipOffstage: false);
      final original = blocks.evaluate().toList();
      expect(
        original.length,
        (HabitTaskIconList.picker.length + 47) ~/ 48,
      );
      final painters = find.descendant(
        of: blocks,
        matching: find.byType(CustomPaint, skipOffstage: false),
        skipOffstage: false,
      );
      final originalPainters = tester
          .widgetList<CustomPaint>(painters)
          .map((w) => w.painter)
          .toList();
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)),
          )
          .position;
      for (final fraction in [.25, .6, 1.0, .35, 0.0]) {
        position.jumpTo(position.maxScrollExtent * fraction);
        await tester.pump(const Duration(milliseconds: 16));
        expect(blocks.evaluate(), orderedEquals(original));
        expect(
          tester.widgetList<CustomPaint>(painters).map((w) => w.painter),
          orderedEquals(originalPainters),
        );
        final visible = tester
            .renderObjectList<RenderRepaintBoundary>(blocks)
            .where((block) => block.debugLayer?.attached ?? false);
        expect(visible.length, inInclusiveRange(1, 4));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the last catalogue icon remains visible and selectable', (
    tester,
  ) async {
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await IconPickerSheet.show(context, 0);
              },
              child: const Text('Open picker'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('icon_picker_rows'));
    final scroll = tester.state<ScrollableState>(
      find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    // A short drag can cancel press feedback before Flutter awards the
    // vertical scroll gesture. It must not select the tile on release.
    final drag = await tester.startGesture(_tileCenter(tester, 0));
    await drag.moveBy(const Offset(0, -12));
    await drag.up();
    await tester.pumpAndSettle();
    expect(selected, isNull);
    expect(list, findsOneWidget);
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final index = HabitTaskIconList.picker.length - 1;
    final icon = HabitTaskIconList.picker[index];
    await tester.tapAt(_tileCenter(tester, index));
    await tester.pumpAndSettle();
    expect(selected, icon.codePoint);
    expect(list, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('быстрая прокрутка не создаёт сотен плиток-виджетов', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 420,
            child: IconPickerSheet(selectedCodePoint: 0),
          ),
        ),
      ),
    );
    final list = find.byKey(const ValueKey('icon_picker_rows'));
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)),
        )
        .position;
    for (var step = 0; step < 8; step++) {
      await tester.drag(list, const Offset(0, -140));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(position.pixels, greaterThan(800));
    expect(
      find.descendant(
        of: list,
        matching: find.byType(Icon, skipOffstage: false),
        skipOffstage: false,
      ),
      findsNothing,
    );
    expect(
      find
          .descendant(
            of: list,
            matching: find.byType(CustomPaint, skipOffstage: false),
            skipOffstage: false,
          )
          .evaluate()
          .length,
      // Each block covers six rows.
      lessThanOrEqualTo(24),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('быстрый флик едет по инерции, а не встаёт колом', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        scrollBehavior: _BouncingHostBehavior(),
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 420,
            child: IconPickerSheet(selectedCodePoint: 0),
          ),
        ),
      ),
    );

    final grid = find.byKey(const ValueKey('icon_picker_rows'));
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: grid, matching: find.byType(Scrollable)),
        )
        .position;
    await tester.fling(grid, const Offset(0, -120), 4500);
    final released = position.pixels;
    expect(released, greaterThan(40));

    // Первый кадр только запускает тикер инерции, движение — со второго.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final firstStep = position.pixels - released;
    expect(firstStep, greaterThan(10), reason: 'инерция продолжает движение');
    expect(firstStep, lessThan(20), reason: 'быстрый флик не улетает рывком');

    // Через 160 мс прокрутка всё ещё идёт, но уже медленнее: скорость
    // естественно гаснет, а не обрывается искусственно.
    await tester.pump(const Duration(milliseconds: 144));
    final midStep = position.pixels - released - firstStep;
    expect(midStep, greaterThan(0));

    var lastStep = double.infinity;
    for (var frame = 0; frame < 30; frame++) {
      final before = position.pixels;
      await tester.pump(const Duration(milliseconds: 16));
      final step = position.pixels - before;
      expect(step, greaterThanOrEqualTo(-0.01));
      expect(step, lessThanOrEqualTo(lastStep + .1));
      lastStep = step;
    }

    await tester.pumpAndSettle();
    final coast = position.pixels - released;
    expect(coast, greaterThan(360), reason: 'флик сохраняет плавную инерцию');
    expect(position.pixels, lessThanOrEqualTo(position.maxScrollExtent));
    expect(position.pixels, lessThanOrEqualTo(position.maxScrollExtent));
    expect(position.outOfRange, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('повторные флики в открытой шторке не разгоняют инерцию', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const _BouncingHostBehavior(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => IconPickerSheet.show(context, 0),
              child: const Text('Open picker'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    final grid = find.byKey(const ValueKey('icon_picker_rows'));
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: grid, matching: find.byType(Scrollable)),
        )
        .position;
    for (var i = 0; i < 3; i++) {
      await tester.fling(grid, const Offset(0, -100), 4300);
      final released = position.pixels;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final step = position.pixels - released;
      expect(step, inExclusiveRange(10, 27));
      expect(
        find.byKey(const ValueKey('icon_picker_pressed_tile')),
        findsNothing,
      );
      // Do not settle: interrupt an actively coasting viewport again.
      await tester.pump(const Duration(milliseconds: 32));
    }
    await tester.pumpAndSettle();
    expect(position.outOfRange, isFalse);
    expect(grid, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final leading in [true, false]) {
    testWidgets('край штатно оттягивается и отпружинивает $leading', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          scrollBehavior: _BouncingHostBehavior(),
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 420,
              child: IconPickerSheet(selectedCodePoint: 0),
            ),
          ),
        ),
      );
      final grid = find.byKey(const ValueKey('icon_picker_rows'));
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: grid, matching: find.byType(Scrollable)),
          )
          .position;
      expect(
        find.byKey(const ValueKey('icon_picker_edge_stretch')),
        findsNothing,
        reason: 'растяжения значков нет — только штатный Bouncing',
      );
      final edge = leading
          ? position.minScrollExtent
          : position.maxScrollExtent;
      position.jumpTo(edge);
      await tester.pump();
      final gesture = await tester.startGesture(tester.getCenter(grid));
      final sign = leading ? 1.0 : -1.0;
      await gesture.moveBy(Offset(0, sign * 20));
      await tester.pump();
      var previous = (position.pixels - edge).abs();
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(Offset(0, sign * 5));
        await tester.pump(const Duration(milliseconds: 16));
        final current = (position.pixels - edge).abs();
        expect(current, greaterThan(previous));
        previous = current;
      }
      expect(
        position.pixels,
        leading ? lessThan(edge) : greaterThan(edge),
        reason: 'край оттягивается за границу списка',
      );
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect((position.pixels - edge).abs(), lessThan(previous));
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(edge, .01));
      expect(tester.takeException(), isNull);
    });
  }
}
