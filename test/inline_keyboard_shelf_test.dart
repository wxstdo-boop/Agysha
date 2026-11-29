import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/inline_keyboard.dart';

/// Свёрнутая ручка рождается на верхней кромке клавиатуры и вместе с ней
/// съезжает вниз к нижнему краю листа, а высота полки меняется монотонно —
/// без промежуточного рывка.
void main() {
  Widget host(bool open, {required Key key}) {
    return MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: 380,
            child: InlineKeyboardShelf(
              key: key,
              open: open,
              onCollapse: () {},
              onExpand: () {},
              onChar: (_) {},
              onBackspace: () {},
              onSpace: () {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('высота полки сжимается монотонно, ручка не прыгает', (
    tester,
  ) async {
    const key = ValueKey('shelf');
    await tester.pumpWidget(host(true, key: key));
    await tester.pumpAndSettle();

    final openHeight = tester.getSize(find.byKey(key)).height;
    expect(openHeight, greaterThan(120));
    // В развёрнутом виде ручки нет — она рождается только на сворачивании.
    expect(find.byType(InlineKeyboardHandle), findsNothing);

    // Сворачиваем и снимаем высоту полки и позицию ручки покадрово.
    await tester.pumpWidget(host(false, key: key));
    final heights = <double>[];
    final handleTops = <double>[];
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final shelf = tester.getSize(find.byKey(key));
      heights.add(shelf.height);
      if (find.byType(InlineKeyboardHandle).evaluate().isNotEmpty) {
        final handle = tester.getRect(find.byType(InlineKeyboardHandle));
        // Ручка сидит на верхней кромке полки — там же, где верхняя
        // кромка клавиатуры, за которую тянут: она не должна ни отрываться
        // от клавиатуры, ни прыгать к нижнему краю посреди хода.
        expect(
          (handle.top - tester.getTopLeft(find.byKey(key)).dy).abs(),
          lessThan(2),
          reason: 'на кадре $i ручка уехала с верхней кромки полки',
        );
        handleTops.add(handle.top);
      }
    }
    await tester.pumpAndSettle();
    final closedHeight = tester.getSize(find.byKey(key)).height;

    for (var i = 1; i < heights.length; i++) {
      expect(
        heights[i],
        lessThanOrEqualTo(heights[i - 1] + 0.5),
        reason: 'на кадре $i полка выросла: ${heights[i - 1]} → ${heights[i]}',
      );
    }
    expect(closedHeight, lessThan(openHeight));
    // Ручка едет вместе с кромкой вниз и в конце стоит у нижнего края.
    expect(handleTops, isNotEmpty);
    expect(
      handleTops.last,
      greaterThan(handleTops.first + 40),
      reason: 'ручка должна съехать вниз вместе с кромкой клавиатуры',
    );
    final shelfTopClosed = tester.getTopLeft(find.byKey(key)).dy;
    final handleClosed = tester.getRect(find.byType(InlineKeyboardHandle));
    expect(
      closedHeight - (handleClosed.bottom - shelfTopClosed),
      lessThan(16),
      reason: 'в свёрнутом виде ручка прижата к нижнему краю полки',
    );
  });

  testWidgets('свёрнутая ручка открывает панель', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 380,
              child: InlineKeyboardShelf(
                open: false,
                onCollapse: () {},
                onExpand: () => opened = true,
                onChar: (_) {},
                onBackspace: () {},
                onSpace: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(InlineKeyboard), findsNothing);

    await tester.tap(find.byType(InlineKeyboardHandle));
    await tester.pump();
    expect(opened, isTrue, reason: 'тап по ручке обязан раскрыть панель');
  });
}
