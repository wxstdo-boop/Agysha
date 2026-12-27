import 'package:agysha/widgets/animated_strike_text.dart';
import 'package:agysha/widgets/card_title_actions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('длинный заголовок использует всю ширину под кнопками', (
    tester,
  ) async {
    const text = 'Проверить **длинное название** и отметить выполнение задачи';
    for (final leading in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 240,
              child: CardTitleActions(
                leading: leading,
                actionHeight: 40,
                actions: const SizedBox(key: _action, width: 54, height: 40),
                title: const AnimatedStrikeText(
                  text: text,
                  style: TextStyle(fontSize: 18, height: 1.2),
                  struck: true,
                ),
              ),
            ),
          ),
        ),
      );
      final parts = find.descendant(
        of: find.byType(AnimatedStrikeText),
        matching: find.byType(RichText),
      );
      expect(parts, findsNWidgets(2));
      expect(
        tester
            .widgetList<RichText>(parts)
            .map((w) => w.text.toPlainText())
            .join(),
        text.replaceAll('**', ''),
      );
      final action = tester.getRect(find.byKey(_action));
      final first = tester.getRect(parts.first);
      final rest = tester.getRect(parts.last);
      expect(first.width, 182);
      expect(action.overlaps(first), isFalse);
      expect(rest.top, greaterThanOrEqualTo(action.bottom));
      expect(rest.left, 0);
      expect(rest.width, 240);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('long title height change is animated', (tester) async {
    Future<void> mount(String text) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: CardTitleActions(
              actionHeight: 40,
              actions: const SizedBox(width: 54, height: 40),
              title: AnimatedStrikeText(
                text: text,
                style: const TextStyle(fontSize: 18, height: 1.2),
                struck: false,
              ),
            ),
          ),
        ),
      ),
    );

    await mount('Check');
    await tester.pumpAndSettle();
    final initial = tester.getSize(find.byType(CardTitleActions)).height;

    await mount(
      'A very long title which wraps into several lines below the action',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final during = tester.getSize(find.byType(CardTitleActions)).height;
    await tester.pumpAndSettle();
    final settled = tester.getSize(find.byType(CardTitleActions)).height;

    expect(settled, greaterThan(initial));
    expect(during, greaterThan(initial));
    expect(during, lessThan(settled));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short title keeps its trailing action level', (tester) async {
    await _mount(tester, 'Check');
    expect(
      tester.getTopLeft(find.byKey(_action)).dy,
      tester.getTopLeft(find.byKey(_title)).dy,
    );
  });

  testWidgets('a long title wraps without pushing the action below', (
    tester,
  ) async {
    await _mount(tester, 'A longer title which cannot share a narrow row');
    final title = tester.getRect(find.byKey(_title));
    final action = tester.getRect(find.byKey(_action));
    expect(title.width, 240 - 28 - 4);
    expect(title.height, greaterThan(44));
    expect(action.top, title.top);
    expect(action.left, title.right + 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a smaller action gives the long title more width', (
    tester,
  ) async {
    const title = 'A longer title which cannot share a narrow row';
    await _mount(tester, title, actionWidth: 40);
    final wideActionTitle = tester.getSize(find.byKey(_title)).width;
    await _mount(tester, title, actionWidth: 28);
    expect(tester.getSize(find.byKey(_title)).width, wideActionTitle + 12);
  });

  testWidgets('leading action remains beside a multi-line title in RTL', (
    tester,
  ) async {
    await _mount(
      tester,
      'A longer title which cannot share a narrow row',
      leading: true,
      direction: TextDirection.rtl,
    );
    final title = tester.getRect(find.byKey(_title));
    final action = tester.getRect(find.byKey(_action));
    expect(action.top, title.top);
    expect(action.left, title.right + 4);
    expect(tester.takeException(), isNull);
  });
}

const _title = ValueKey('title');
const _action = ValueKey('action');

Future<void> _mount(
  WidgetTester tester,
  String text, {
  double actionWidth = 28,
  bool leading = false,
  TextDirection direction = TextDirection.ltr,
}) async {
  const style = TextStyle(fontSize: 22);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Directionality(
          textDirection: direction,
          child: SizedBox(
            width: 240,
            child: CardTitleActions(
              title: Text(text, key: _title, style: style),
              actions: SizedBox(key: _action, width: actionWidth, height: 28),
              leading: leading,
            ),
          ),
        ),
      ),
    ),
  );
}
