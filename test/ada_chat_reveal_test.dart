import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/widgets/ada_chat_reveal.dart';

void main() {
  testWidgets('индикатор и длинный ответ сменяются без скачка сообщения', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    const typing = ValueKey('typing');
    const answer = ValueKey('answer');
    const user = ValueKey('user');
    Widget host({required bool replied, bool showTyping = true}) => MaterialApp(
      home: Scaffold(
        body: ListView(
          reverse: true,
          controller: scroll,
          children: [
            if (showTyping)
              AdaChatReveal(
                key: typing,
                visible: !replied,
                child: const SizedBox(height: 60),
              ),
            if (replied)
              const AdaChatReveal(
                key: answer,
                visible: true,
                child: SizedBox(height: 315),
              ),
            const SizedBox(key: user, height: 45),
          ],
        ),
      ),
    );
    await tester.pumpWidget(host(replied: false));
    await tester.pumpAndSettle();
    final y0 = tester.getTopLeft(find.byKey(user)).dy;
    await tester.pumpWidget(host(replied: true));
    expect(tester.getTopLeft(find.byKey(user)).dy, closeTo(y0, 0.01));
    expect(tester.getSize(find.byKey(typing)).height, closeTo(60, 0.01));
    expect(tester.getSize(find.byKey(answer)).height, closeTo(0, 0.01));
    await tester.pump(const Duration(milliseconds: 260));
    final y1 = tester.getTopLeft(find.byKey(user)).dy;
    expect(y1, inExclusiveRange(y0 - 255, y0));
    expect(tester.getSize(find.byKey(typing)).height, inExclusiveRange(0, 60));
    expect(tester.getSize(find.byKey(answer)).height, inExclusiveRange(0, 315));
    await tester.pump(const Duration(milliseconds: 260));
    final y2 = tester.getTopLeft(find.byKey(user)).dy;
    expect(y2, closeTo(y0 - 255, 0.01));
    await tester.pumpWidget(host(replied: true, showTyping: false));
    expect(tester.getTopLeft(find.byKey(user)).dy, closeTo(y2, 0.01));
    expect(scroll.offset, 0);
  });
}
