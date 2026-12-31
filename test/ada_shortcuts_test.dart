import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Пять быстрых команд и переключатель веб-поиска Ады', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    tester.view.physicalSize = const Size(1080, 2400);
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

    await tester.tap(find.byKey(const ValueKey('web_toggle_icon_false')));
    await tester.pumpAndSettle();
    expect(globalPrefs.getBool('ai_web_search'), isTrue);
    await tester.tap(find.byKey(const ValueKey('web_toggle_icon_true')));
    await tester.pumpAndSettle();
    expect(globalPrefs.getBool('ai_web_search'), isFalse);
    for (final entry in {
      Icons.eco_rounded: 'Создай привычку',
      Icons.check_circle_outline_rounded: 'Создай задачу',
      Icons.alarm_rounded: 'Поставь будильник на',
      Icons.visibility_outlined: 'Создай проверку реальности',
      Icons.restaurant_menu_rounded: 'Запиши приём пищи',
    }.entries) {
      final chip = find.byIcon(entry.key).last;
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      final input = tester
          .widget<TextField>(find.byType(TextField).last)
          .controller!;
      expect(input.text, entry.value);
      expect(input.selection.baseOffset, entry.value.length);
      expect(find.byType(InlineKeyboard), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
