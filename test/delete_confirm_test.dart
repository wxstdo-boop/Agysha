import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/agysha_confirm_dialog.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    Locale locale = const Locale('ru'),
    bool undoAvailable = false,
  }) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: locale,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAgyshaDeleteConfirm(
                  context,
                  undoAvailable: undoAvailable,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('один вопрос удаления и одна строка-предупреждение', (
    tester,
  ) async {
    await open(tester);

    expect(
      find.text('Вы уверены, что хотите удалить?'),
      findsOneWidget,
      reason: 'на всех свайпах один и тот же вопрос',
    );
    expect(find.textContaining('«'), findsNothing);
    expect(find.textContaining('Действие нельзя отменить.'), findsOneWidget);
    expect(find.text('Удалить'), findsOneWidget);
  });

  testWidgets('без названия остаётся только предупреждение', (tester) async {
    await open(tester);
    expect(find.text('Действие нельзя отменить.'), findsOneWidget);
    expect(find.textContaining('«»'), findsNothing);
  });

  testWidgets('английская локаль не оставляет русский текст', (tester) async {
    await open(tester, locale: const Locale('en'));
    expect(find.text('Are you sure you want to delete this?'), findsOneWidget);
    expect(find.textContaining('This cannot be undone.'), findsOneWidget);
  });

  testWidgets('undo-снекбар делает предупреждение честным', (tester) async {
    await open(tester, undoAvailable: true);
    expect(
      find.text('Можно отменить сразу после удаления.'),
      findsOneWidget,
    );
    expect(find.text('Действие нельзя отменить.'), findsNothing);
  });

  test('удаление с отменой честно обещает отмену в подтверждении', () {
    const screens = [
      'lib/screens/habits_screen.dart',
      'lib/screens/tasks_screen.dart',
      'lib/screens/alarms_screen.dart',
      'lib/screens/reality_checks_screen.dart',
    ];
    for (final path in screens) {
      final src = File(path).readAsStringSync();
      expect(
        src.contains('showAgyshaDeleteConfirm(context, undoAvailable: true)'),
        isTrue,
        reason: '$path должен передавать undoAvailable: true',
      );
      expect(
        src.contains('showBeautifulUndoSnackBar('),
        isTrue,
        reason: '$path должен показывать снекбар с отменой удаления',
      );
    }
  });

  test('все свайпы удаления спрашивают одно и то же', () {
    const screens = [
      'lib/screens/habits_screen.dart',
      'lib/screens/tasks_screen.dart',
      'lib/screens/alarms_screen.dart',
      'lib/screens/reality_checks_screen.dart',
      'lib/screens/nutrition_screen.dart',
      'lib/screens/add_timer_screen.dart',
    ];
    for (final path in screens) {
      final src = File(path).readAsStringSync();
      expect(
        src.contains('showAgyshaDeleteConfirm('),
        isTrue,
        reason: '$path должен использовать общий вопрос удаления',
      );
    }
  });
}
