import 'package:agysha/utils/date_keys.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'кнопка и действие отправки закрывают клавиатуру только при принятом сообщении',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'ada_track_evening': localDayKey(),
        'ada_track_morning': localDayKey(),
      });
      await initPrefs();
      tester.view.physicalSize = const Size(1290, 2796);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showAiGuideChat(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField).last);
      await tester.pumpAndSettle();
      final shelf = find.byType(InlineKeyboardShelf);
      bool keyboardOpen() => tester.widget<InlineKeyboardShelf>(shelf).open;
      final input = find.byType(TextField).last;
      final send = find.byKey(const ValueKey('send_arrow'));
      expect(keyboardOpen(), isTrue);
      await tester.tap(send);
      await tester.pump();
      expect(keyboardOpen(), isTrue);
      tester.widget<TextField>(input).onSubmitted!('');
      await tester.pump();
      expect(keyboardOpen(), isTrue);
      for (final (index, fromKeyboard) in [false, true].indexed) {
        if (!keyboardOpen()) {
          await tester.tap(input);
          await tester.pumpAndSettle();
        }
        final question = fromKeyboard
            ? 'Ты видишь мой экран?\n${'Длинное сообщение ' * 14}Конец.'
            : 'Ты видишь мой экран? $index';
        tester.widget<TextField>(input).controller!.text = question;
        await tester.pump();
        if (fromKeyboard) {
          tester.widget<TextField>(input).onSubmitted!(question);
        } else {
          await tester.tap(send);
        }
        // A duplicate action while the first send is preparing must be ignored.
        tester.widget<TextField>(input).onSubmitted!(question);
        if (fromKeyboard) {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          expect(tester.widget<TextField>(input).controller!.text, question);
          final fade = find.byKey(const ValueKey('ada_draft_fade'));
          expect(tester.widget<AnimatedOpacity>(fade).opacity, 0);
        }
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (!keyboardOpen() && send.evaluate().isNotEmpty) break;
        }
        expect(keyboardOpen(), isFalse);
        await tester.pumpAndSettle();
        expect(find.text(question, findRichText: true), findsOneWidget);
        expect(aiGuideChatOpen, isTrue);
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    },
  );
}
