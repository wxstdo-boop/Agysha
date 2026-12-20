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
}

const double _gap = 6.0;

/// Центр плитки ряда [row] в координатах экрана: ряды рисуются одним
/// CustomPaint, поэтому координата считается по метрикам списка.
Offset _tileCenter(WidgetTester tester, Finder row, int col) {
  final listRect = tester.getRect(
    find.byKey(const ValueKey('icon_picker_rows')),
  );
  final tileWidth = (listRect.width - _gap * 7) / 8;
  final tileHeight = tileWidth / 1.05;
  final rowRect = tester.getRect(row);
  return Offset(
    rowRect.left + col * (tileWidth + _gap) + tileWidth / 2,
    rowRect.top + tileHeight / 2,
  );
}

/// Сетка выбора значка листается без «тормозов»: у плиток больше нет своих
/// неявных анимаций нажатия.
///
/// Раньше каждая из ~490 плиток несла `AnimatedScale` (неявный контроллер +
/// тикер), а `GridView` при прокрутке непрерывно создаёт и уничтожает плитки.
/// Теперь ряд из восьми иконок — один CustomPaint и один GestureDetector,
/// а канал сжатия ОДИН на всю шторку: `ScaleTransition` появляется только
/// в накладке под пальцем.
void main() {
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

    final firstRow = find.byKey(const ValueKey('icon_picker_row_0'));
    final gesture = await tester.startGesture(_tileCenter(tester, firstRow, 0));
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
    await tester.fling(grip, const Offset(0, 100), 1200);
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
    sample(-2, 116);
    expect(position.pixels, closeTo(beforePause + 2, .01));
    sample(-2, 132);
    expect(position.pixels, closeTo(beforePause + 4, .01));
    drag.cancel();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the catalogue caches rows rather than eight layers per row', (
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
    final rows = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> &&
          key.value.startsWith('icon_picker_row_');
    }, skipOffstage: false);
    final extent = tester.widget<ListView>(list).itemExtent!;
    expect(extent, greaterThan(6));
    final firstRow = find.byKey(const ValueKey('icon_picker_row_0'));
    // Ряд рисуется целиком одним CustomPaint: восьми виджетов-плиток нет.
    expect(
      find.descendant(of: firstRow, matching: find.byType(Icon)),
      findsNothing,
    );
    expect(
      find.descendant(of: firstRow, matching: find.byType(CustomPaint)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: firstRow, matching: find.byType(GestureDetector)),
      findsOneWidget,
    );

    final viewport = tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)),
        )
        .position
        .viewportDimension;
    final visibleRows = viewport / extent;
    final cachedRows = rows.evaluate().length;
    // The title, grip and padding reduce the effective viewport. Include
    // retained offscreen rows and bound by the three-row prefetch budget.
    expect(
      cachedRows,
      inInclusiveRange(visibleRows.floor(), visibleRows.ceil() + 4),
    );

    final boundaries = find
        .descendant(
          of: list,
          matching: find.byType(RepaintBoundary, skipOffstage: false),
          skipOffstage: false,
        )
        .evaluate()
        .length;
    final rowPainters = find
        .descendant(
          of: list,
          matching: find.byType(CustomPaint, skipOffstage: false),
          skipOffstage: false,
        )
        .evaluate()
        .length;
    final cachedTiles = find
        .descendant(
          of: list,
          matching: find.byType(Icon, skipOffstage: false),
          skipOffstage: false,
        )
        .evaluate()
        .length;
    expect(boundaries, lessThan(cachedRows + 4));
    expect(rowPainters, lessThanOrEqualTo(cachedRows));
    expect(cachedTiles, 0);

    final rowElement = tester.element(firstRow);
    await tester.drag(list, const Offset(0, -28));
    await tester.pump();
    expect(tester.element(firstRow), same(rowElement));
    expect(tester.takeException(), isNull);
  });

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
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final index = HabitTaskIconList.picker.length - 1;
    final icon = HabitTaskIconList.picker[index];
    final lastRow = find.byKey(ValueKey('icon_picker_row_${index ~/ 8}'));
    expect(lastRow, findsOneWidget);
    await tester.tapAt(_tileCenter(tester, lastRow, index % 8));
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
      // Visible rows plus the three-row prefetch on each side, not hundreds.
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
    expect(firstStep, greaterThan(20), reason: 'инерция продолжает движение');

    // Через 160 мс прокрутка всё ещё идёт, но уже медленнее: скорость
    // естественно гаснет, а не обрывается потолком 900 px/s.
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
    expect(coast, greaterThan(500), reason: 'флик проезжает больше экрана');
    expect(
      coast,
      lessThan(1500),
      reason: 'потолок 2300 px/s не даёт флику пронести всю сетку',
    );
    expect(position.pixels, lessThan(position.maxScrollExtent));
    expect(position.pixels, lessThanOrEqualTo(position.maxScrollExtent));
    expect(position.outOfRange, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('у верхнего края сетка натягивается и отпускает обратно', (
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
    expect(
      find.descendant(
        of: find.byType(IconPickerSheet),
        matching: find.byType(StretchingOverscrollIndicator),
      ),
      findsOneWidget,
      reason: 'у сетки снова есть растягивающийся край',
    );
    StretchEffect stretchEffect() => tester.widget<StretchEffect>(
      find.descendant(
        of: find.byType(IconPickerSheet),
        matching: find.byType(StretchEffect),
      ),
    );
    expect(stretchEffect().stretchStrength, 0);

    // Тянем вниз на самом верху: список уже в начале, значит это overscroll.
    final gesture = await tester.startGesture(tester.getCenter(list));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(
      stretchEffect().stretchStrength.abs(),
      greaterThan(0),
      reason: 'край натягивается под пальцем',
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      stretchEffect().stretchStrength,
      0,
      reason: 'после отпускания край возвращается',
    );
    expect(tester.takeException(), isNull);
  });
}
