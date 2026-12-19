import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('ручка упруго тянется за оба края и возвращается без скачка', (
    tester,
  ) async {
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: InlineKeyboardShelf(
              open: true,
              onCollapse: () => closed++,
              onExpand: () {},
              onChar: (_) {},
              onBackspace: () {},
              onSpace: () {},
            ),
          ),
        ),
      ),
    );
    final panel = find.byKey(const ValueKey('inline_keyboard_panel'));
    double top() => tester.getTopLeft(panel).dy;
    final start = top();
    final finger = await tester.startGesture(
      tester.getRect(panel).topCenter + const Offset(0, 12),
    );
    Future<void> move(double dy) async {
      await finger.moveBy(Offset(0, dy));
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
    }

    await move(-25);
    await move(-50);
    final first = top();
    expect(first, lessThan(start));
    await move(-50);
    expect(first - top(), inExclusiveRange(0, start - first));
    await move(300);
    final down = top();
    await move(80);
    expect(top() - down, inExclusiveRange(0, 80));
    await move(-380);
    await finger.up();
    await tester.pumpAndSettle();
    expect(top(), closeTo(start, .01));
    expect(closed, 0);
  });

  testWidgets('шире только буквы Ады, размер и края клавиш не меняются', (
    tester,
  ) async {
    final typed = <String>[];
    Future<void> keyboard({required bool wide}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: InlineKeyboardShelf(
                open: true,
                wideLetters: wide,
                onCollapse: () {},
                onExpand: () {},
                onChar: typed.add,
                onBackspace: () {},
                onSpace: () {},
              ),
            ),
          ),
        ),
      ),
    );
    final key = find.text('ш');
    final pressTarget = find
        .ancestor(of: key, matching: find.byType(Listener))
        .first;
    final wideGlyph = find.ancestor(
      of: key,
      matching: find.byKey(const ValueKey('ada_wide_keyboard_letter')),
    );
    Future<({int width, int height})> rasterInk() async {
      final layer = find
          .ancestor(of: key, matching: find.byType(RepaintBoundary))
          .first;
      final boundary = tester.renderObject<RenderRepaintBoundary>(layer);
      return (await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 3);
        try {
          final pixels = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          var minX = image.width, minY = image.height, maxX = -1, maxY = -1;
          for (var y = 0; y < image.height; y++) {
            for (var x = 0; x < image.width; x++) {
              final i = (y * image.width + x) * 4;
              if (pixels.getUint8(i + 3) < 225 ||
                  pixels.getUint8(i) > 85 ||
                  pixels.getUint8(i + 1) > 85 ||
                  pixels.getUint8(i + 2) > 85) {
                continue;
              }
              if (x < minX) minX = x;
              if (y < minY) minY = y;
              if (x > maxX) maxX = x;
              if (y > maxY) maxY = y;
            }
          }
          return (width: maxX - minX + 1, height: maxY - minY + 1);
        } finally {
          image.dispose();
        }
      }))!;
    }

    await keyboard(wide: false);
    final oldTarget = tester.getRect(pressTarget);
    final oldInk = tester.getRect(key);
    expect(wideGlyph, findsNothing);
    final oldPixels = await rasterInk();
    expect(oldPixels.width, greaterThan(0));

    await keyboard(wide: true);
    expect(wideGlyph, findsOneWidget);
    final ink = tester.getRect(key);
    expect(ink.width, greaterThan(oldInk.width * 1.10));
    expect(ink.height, closeTo(oldInk.height, .001));
    expect(ink.left, greaterThan(oldTarget.left));
    expect(ink.right, lessThan(oldTarget.right));
    final newPixels = await rasterInk();
    expect(newPixels.width, greaterThan(oldPixels.width * 1.08));
    expect(newPixels.height, closeTo(oldPixels.height, 1));
    expect(tester.getRect(pressTarget), oldTarget);
    await tester.tapAt(oldTarget.centerRight - const Offset(1, 0));
    expect(typed, ['ш']);
    await tester.pumpAndSettle();
  });

  testWidgets('быстрая смена RU, EN и символов не оставляет старые ряды', (
    tester,
  ) async {
    final typed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 380,
              child: InlineKeyboard(
                onChar: typed.add,
                onBackspace: () {},
                onSpace: () {},
              ),
            ),
          ),
        ),
      ),
    );
    final panel = find.byType(InlineKeyboard);
    final bounds = tester.getRect(panel);
    final layout = tester.getCenter(find.text('EN'));
    double layoutAlpha(String badge) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text(badge),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;

    await tester.tapAt(layout);
    await tester.pump();
    expect(find.text('й'), findsNothing);
    expect(find.text('q'), findsOneWidget);
    final shift = find.byIcon(Icons.keyboard_capslock_outlined);
    expect(shift, findsOneWidget);
    // Центр шляпки, а не текста: строчная буква поднята на 2 px оптически,
    // и её рамка текста уже не совпадает с центром клавиши.
    final zCap = find
        .ancestor(of: find.text('z'), matching: find.byType(Listener))
        .first;
    expect(tester.getCenter(shift).dy, tester.getCenter(zCap).dy);
    final q = tester.getCenter(find.text('q'));
    await tester.tap(shift);
    await tester.pump();
    await tester.tapAt(q);
    await tester.tapAt(q);
    expect(typed, ['Q', 'q']);

    await tester.pump(const Duration(milliseconds: 16));
    final before = layoutAlpha('!#');
    expect(before, inExclusiveRange(0.38, 1));
    await tester.tapAt(layout);
    await tester.pump();
    expect(layoutAlpha('RU'), closeTo(before, 0.001));
    expect(find.text('q'), findsNothing);
    expect(find.text('№'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_capslock), findsNothing);
    expect(shift, findsNothing);
    expect(tester.getRect(panel), bounds);
    await tester.tap(find.text('№'));
    expect(typed, ['Q', 'q', '№']);

    await tester.pump(const Duration(milliseconds: 16));
    await tester.tapAt(layout);
    await tester.pump();
    expect(find.text('№'), findsNothing);
    expect(find.text('й'), findsOneWidget);
    expect(shift, findsOneWidget);
    expect(tester.getRect(panel), bounds);
    await tester.pumpAndSettle();
  });

  testWidgets('клавиатура восстанавливает фон при быстром повторном открытии', (
    tester,
  ) async {
    var open = true;
    final typed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 380,
              child: StatefulBuilder(
                builder: (context, setState) => InlineKeyboardShelf(
                  open: open,
                  keyHeight: 44,
                  onCollapse: () => setState(() => open = false),
                  onExpand: () => setState(() => open = true),
                  onChar: typed.add,
                  onBackspace: () {},
                  onSpace: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final panel = find.byType(InlineKeyboard);
    final collapse = find.descendant(
      of: panel,
      matching: find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onPanUpdate != null,
      ),
    );
    final initial = tester.getCenter(find.text('й'));
    await tester.tap(collapse);
    await tester.pump();
    // Closing now starts immediately. Reverse midway through the slide.
    await tester.pump(const Duration(milliseconds: 155));
    expect(open, isFalse);
    expect(panel, findsOneWidget);
    expect(find.text('й').hitTestable(), findsNothing);

    final handle = find.byType(InlineKeyboardHandle);
    final bounds = tester.getRect(handle);
    await tester.tapAt(bounds.topCenter + const Offset(0, 3));
    await tester.pumpAndSettle();
    expect(open, isTrue);
    expect(tester.getCenter(find.text('й')).dy, closeTo(initial.dy, 0.1));
    expect(find.byType(InlineKeyboardHandle), findsNothing);
    await tester.tapAt(initial);
    expect(typed, ['й']);
    await tester.pumpAndSettle();
  });

  testWidgets('двойной Shift фиксируется, края клавиш ловят тап', (
    tester,
  ) async {
    final typed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: InlineKeyboard(
                onChar: typed.add,
                onBackspace: () {},
                onSpace: () {},
              ),
            ),
          ),
        ),
      ),
    );
    final shift = tester.getCenter(
      find.byIcon(Icons.keyboard_capslock_outlined),
    );
    // Шов между рядами считаем по шляпкам клавиш: рамка текста строчной
    // буквы поднята на 2 px оптически и границы ряда не показывает.
    Offset capCenter(String ch) => tester.getCenter(
      find.ancestor(of: find.text(ch), matching: find.byType(Listener)).first,
    );
    final firstRow = capCenter('й');
    final secondRow = capCenter('ф');
    // The points only 2 dp apart sit on opposite sides of the old dead
    // gutter. Pressing the first cap must not shrink its hit region.
    final seam = (firstRow + secondRow) / 2;
    await tester.tapAt(shift);
    await tester.pump(const Duration(milliseconds: 45));
    await tester.tapAt(shift);
    final pressed = await tester.startGesture(seam - const Offset(0, 1));
    await tester.pump(const Duration(milliseconds: 115));
    await tester.tapAt(seam - const Offset(0, 2));
    await pressed.up();
    await tester.tapAt(seam + const Offset(0, 1));
    expect(typed, ['Й', 'Й', 'Ф']);
    await tester.tapAt(shift);
    await tester.tapAt(seam + const Offset(0, 1));
    expect(typed, ['Й', 'Й', 'Ф', 'ф']);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_capslock), findsNothing);
  });

  testWidgets('полка рисует полную рамку и не забывает Caps Lock', (
    tester,
  ) async {
    final typed = <String>[];
    var open = true;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: StatefulBuilder(
                builder: (_, setState) {
                  update = setState;
                  return InlineKeyboardShelf(
                    open: open,
                    onExpand: () => setState(() => open = true),
                    onCollapse: () => setState(() => open = false),
                    onChar: typed.add,
                    onSpace: () {},
                    onBackspace: () {},
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    final panel = find.byKey(const ValueKey('inline_keyboard_panel'));
    final decoration =
        tester.widget<Container>(panel).decoration! as BoxDecoration;
    final border = decoration.border! as Border;
    expect(border.isUniform, isTrue);
    expect(border.top.width, greaterThan(0));
    expect(border.top.color.a, greaterThan(0));
    expect(
      (decoration.borderRadius! as BorderRadius).topLeft.x,
      greaterThan(0),
    );

    final shift = tester.getCenter(
      find.byIcon(Icons.keyboard_capslock_outlined),
    );
    await tester.tapAt(shift);
    await tester.pump(const Duration(milliseconds: 45));
    await tester.tapAt(shift);
    update(() => open = false);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    update(() => open = true);
    await tester.pumpAndSettle();
    expect(panel, findsOneWidget);
    await tester.tap(find.text('Й'));
    await tester.tap(find.text('Ф'));
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    final q = tester.getCenter(find.text('Q'));
    await tester.tapAt(q);
    expect(typed, ['Й', 'Ф', 'Q']);
    final enShift = tester.getCenter(find.byIcon(Icons.keyboard_capslock));
    await tester.tapAt(enShift); // turn the previous lock off
    await tester.tapAt(enShift); // one-shot
    await tester.tapAt(enShift); // double-tap locks
    await tester.tapAt(enShift); // immediate third touch unlocks
    await tester.pumpAndSettle();
    await tester.tapAt(q);
    expect(typed, ['Й', 'Ф', 'Q', 'q']);
  });

  testWidgets('быстрый реверс регистра продолжает плавный переход букв', (
    tester,
  ) async {
    final typed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 380,
              child: InlineKeyboard(
                onChar: typed.add,
                onBackspace: () {},
                onSpace: () {},
              ),
            ),
          ),
        ),
      ),
    );
    final shift = tester.getCenter(
      find.byIcon(Icons.keyboard_capslock_outlined),
    );
    final letter = tester.getCenter(find.text('й'));
    double alpha(String ch) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text(ch),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    await tester.tapAt(shift);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final before = alpha('Й');
    expect(before, inExclusiveRange(0, 1));
    expect(alpha('й') + before, closeTo(1, 0.001));

    await tester.tapAt(shift);
    await tester.pump();
    expect(alpha('Й'), closeTo(before, 0.025));
    await tester.tapAt(letter);
    expect(typed, ['й']);
    await tester.pumpAndSettle();
    expect(alpha('Й'), 0);
    expect(alpha('й'), 1);
  });
}
