import 'package:agysha/widgets/card_title_actions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('short titles keep their action to the right', (tester) async {
    await _mount(tester, 'Check');
    expect(
      tester.getTopLeft(find.byKey(_action)).dy,
      tester.getTopLeft(find.byKey(_title)).dy,
    );
  });

  testWidgets('long titles use all available width with actions below', (
    tester,
  ) async {
    await _mount(tester, 'A longer title which cannot share a narrow row');
    final title = tester.getRect(find.byKey(_title));
    final action = tester.getRect(find.byKey(_action));
    expect(title.width, 240);
    expect(action.top, greaterThan(title.bottom));
    expect(action.right, title.right);
    expect(tester.takeException(), isNull);
  });
}

const _title = ValueKey('title');
const _action = ValueKey('action');

Future<void> _mount(WidgetTester tester, String text) async {
  const style = TextStyle(fontSize: 22);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 240,
          child: CardTitleActions(
            text: text,
            style: style,
            title: Text(text, key: _title, style: style),
            actions: const SizedBox(key: _action, width: 48, height: 34),
            actionWidth: 48,
          ),
        ),
      ),
    ),
  );
}
