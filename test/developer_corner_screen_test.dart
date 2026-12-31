import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/developer_corner_screen.dart';
import 'package:agysha/widgets/smooth_typing.dart';

void main() {
  test('кнопка уголка в настройках наклоняется как карточка', () {
    final source = File(
      'lib/screens/settings_section_diagnostics.dart',
    ).readAsStringSync();
    expect(
      source.contains('tiltDepthOnly: true'),
      isFalse,
      reason: 'кнопка не должна быть плоской',
    );
    expect(source.contains('maxTiltAngle: 0.16'), isTrue);
  });

  test('подробного журнала изменений в уголке больше нет', () {
    final source = File(
      'lib/screens/settings_dev_tools.dart',
    ).readAsStringSync();
    expect(source.contains('changelogDetailedTitle'), isFalse);
    expect(source.contains('ChangelogScreen(detailed: true)'), isFalse);
  });

  testWidgets('developer code stays masked and can be accepted', (
    tester,
  ) async {
    var unlocked = false;
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Scaffold(
            body: DeveloperModePasswordDialog(
              title: 'Режим разработчика',
              prompt: 'Введите код доступа',
              invalidCode: 'Неверный код',
              cancelLabel: 'Отмена',
              unlockLabel: 'Открыть',
              onCancel: () {},
              onUnlock: () async => unlocked = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text("Такси Делюкс"), findsOneWidget);
    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.obscureText, isTrue);
    expect(textField.autofocus, isFalse);
    expect(textField.obscuringCharacter, '•');
    expect(find.byType(SmoothTyping), findsOneWidget);
    final typing = tester.widget<SmoothTyping>(find.byType(SmoothTyping));
    expect(typing.duration, const Duration(milliseconds: 190));
    expect(typing.ghosts, isTrue);
    expect(typing.smoothCursor, isTrue);
    expect(textField.showCursor, isFalse);
    for (final input in ['5', '52', '528', '52', '5', '']) {
      await tester.enterText(find.byType(TextField), input);
      await tester.pump(const Duration(milliseconds: 45));
      expect(typing.controller.text, '•' * input.length);
      expect(tester.widget<EditableText>(find.byType(EditableText)).showCursor, isFalse);
    }
    expect(find.byIcon(Icons.visibility_outlined), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );

    await tester.enterText(find.byType(TextField), '1111');
    final dialogSize = tester.getSize(find.byType(Dialog));
    await tester.tap(find.text('Открыть'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Неверный код'), findsOneWidget);
    expect(tester.getSize(find.byType(Dialog)), dialogSize);
    expect(
      tester
          .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
          .any(
            (animation) =>
                animation.duration == const Duration(milliseconds: 240),
          ),
      isTrue,
    );
    expect(unlocked, isFalse);

    await tester.enterText(find.byType(TextField), '5283');
    await tester.tap(find.text('Открыть'));
    await tester.pump();
    expect(unlocked, isTrue);
  });

  testWidgets('password dialog does not move when keyboard opens', (
    tester,
  ) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: DeveloperModePasswordDialog(
              title: 'Режим разработчика',
              prompt: 'Введите код доступа',
              invalidCode: 'Неверный код',
              cancelLabel: 'Отмена',
              unlockLabel: 'Открыть',
              onCancel: () {},
              onUnlock: () async {},
            ),
          ),
        ),
      ),
    );
    final centerBefore = tester.getCenter(find.byType(Dialog));

    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pump();

    expect(tester.getCenter(find.byType(Dialog)), centerBefore);
    tester.view.resetViewInsets();
  });

  testWidgets('developer corner is a screen with inline controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: DeveloperCornerScreen(
            title: 'Уголок разработчика',
            controlsLabel: 'ЭКСПЕРИМЕНТАЛЬНЫЕ НАСТРОЙКИ',
            disableLabel: 'Выключить режим разработчика',
            accent: Colors.deepPurple,
            onDisable: () async {},
            children: const [
              ListTile(title: Text('Первая настройка')),
              ListTile(title: Text('Вторая настройка')),
              ListTile(title: Text('Третья настройка')),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(Card), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Уголок разработчика'),
      ),
      findsOneWidget,
    );
    expect(find.text('Первая настройка'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
