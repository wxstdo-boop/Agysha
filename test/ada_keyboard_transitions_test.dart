import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
    await tester.pump(const Duration(milliseconds: 90));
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
