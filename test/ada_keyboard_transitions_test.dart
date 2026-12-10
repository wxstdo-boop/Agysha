import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
    expect(tester.getCenter(shift).dy, tester.getCenter(find.text('z')).dy);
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
        (w) => w is GestureDetector && w.onVerticalDragUpdate != null,
      ),
    );
    final initial = tester.getCenter(find.text('й'));
    await tester.tap(collapse);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 185));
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

  testWidgets(
    'двойной Shift даёт только одну заглавную, края клавиш ловят тап',
    (tester) async {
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
      final firstRow = tester.getCenter(find.text('й'));
      final secondRow = tester.getCenter(find.text('ф'));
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
      expect(typed, ['Й', 'й', 'ф']);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.keyboard_capslock), findsNothing);
    },
  );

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
