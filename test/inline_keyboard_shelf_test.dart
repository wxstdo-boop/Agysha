import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/inline_keyboard.dart';

/// Клавиатура не обрезается жёсткой кромкой, а растягивается: высота полки
/// плавно и монотонно сжимается, панель стягивается к нижнему краю, а в конце
/// хода на её месте остаётся ручка — без прыжка и без второго маркера.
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

  testWidgets('высота полки сжимается монотонно, панель стягивается вниз', (
    tester,
  ) async {
    const key = ValueKey('shelf');
    await tester.pumpWidget(host(true, key: key));
    await tester.pumpAndSettle();

    final openHeight = tester.getSize(find.byKey(key)).height;
    expect(openHeight, greaterThan(120));
    // В развёрнутом виде полоски-ручки нет — она рождается только на
    // сворачивании.
    expect(find.byType(InlineKeyboardHandle), findsNothing);

    await tester.pumpWidget(host(false, key: key));
    final heights = <double>[];
    final panelBottoms = <double>[];
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final shelf = tester.getRect(find.byKey(key));
      heights.add(shelf.height);
      final panel = find.byType(InlineKeyboard);
      if (panel.evaluate().isNotEmpty) {
        // Панель стягивается ВНИЗ: её низ стоит на месте (в пределах
        // нижнего отступа) и не уезжает за кромку полки.
        final bottom = tester.getRect(panel).bottom;
        expect(
          (bottom - shelf.bottom).abs(),
          lessThan(20),
          reason: 'на кадре $i низ панели уехал за нижний край полки',
        );
        panelBottoms.add(bottom);
      }
    }
    await tester.pumpAndSettle();
    final closedHeight = tester.getSize(find.byKey(key)).height;

    // Низ панели стоит у нижнего края полки: сжимается вместе с нижним
    // отступом (12 px), но никуда не уезжает.
    final spread =
        panelBottoms.reduce((a, b) => a > b ? a : b) -
        panelBottoms.reduce((a, b) => a < b ? a : b);
    expect(
      spread,
      lessThan(13),
      reason: 'низ панели прыгает на $spread px за время хода',
    );

    for (var i = 1; i < heights.length; i++) {
      expect(
        heights[i],
        lessThanOrEqualTo(heights[i - 1] + 0.5),
        reason: 'на кадре $i полка выросла: ${heights[i - 1]} → ${heights[i]}',
      );
    }
    expect(closedHeight, lessThan(openHeight));

    // В свёрнутом виде на месте клавиатуры остаётся ручка у нижнего края.
    final shelfTop = tester.getTopLeft(find.byKey(key)).dy;
    final handle = tester.getRect(find.byType(InlineKeyboardHandle));
    expect(
      closedHeight - (handle.bottom - shelfTop),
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
