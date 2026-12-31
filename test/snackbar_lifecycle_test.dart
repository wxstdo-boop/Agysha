import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/utils/snackbar.dart';

/// Регресс: плашка «Не удалось открыть настройки» оставалась на экране
/// навсегда, если её застало сворачивание приложения (человек уходил в
/// системные настройки). Теперь у неё есть сторож по часам и жёсткий
/// таймер, который убирает overlay-entry, даже если анимация не доехала.
void main() {
  Widget host(Duration? duration) {
    return MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showBeautifulSnackBar(
                ctx,
                message: 'Не удалось открыть настройки',
                duration: duration ?? const Duration(seconds: 1),
              ),
              child: const Text('показать'),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> fadeIn(WidgetTester tester) async {
    // Плашка появляется не на первом кадре — даём ей несколько кадров.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('снекбар уходит сам и не остаётся в overlay', (tester) async {
    await tester.pumpWidget(host(const Duration(seconds: 1)));
    await tester.tap(find.text('показать'));
    await fadeIn(tester);
    expect(find.text('Не удалось открыть настройки'), findsOneWidget);

    // 1 с показа + 900 мс анимации ухода.
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.text('Не удалось открыть настройки'), findsNothing);

    // Никаких «висящих» таймеров после закрытия.
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('новое сообщение подменяет плашку, а не плодит вторую', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ElevatedButton(
                    onPressed: () => showBeautifulSnackBar(
                      ctx,
                      message: 'Первое\nсообщение',
                      duration: const Duration(seconds: 2),
                    ),
                    child: const Text('первое'),
                  ),
                  ElevatedButton(
                    onPressed: () => showBeautifulSnackBar(
                      ctx,
                      message: 'Второе',
                      duration: const Duration(seconds: 2),
                    ),
                    child: const Text('второе'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('первое'));
    await fadeIn(tester);
    final panel = find.byKey(const ValueKey('snackbar_content_size'));
    final tall = tester.getSize(panel).height;
    await tester.tap(find.text('второе'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 185));
    final middle = tester.getSize(panel).height;
    await fadeIn(tester);
    expect(middle, inExclusiveRange(tester.getSize(panel).height, tall));

    expect(find.text('Второе'), findsOneWidget);
    expect(find.text('Первое\nсообщение'), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('повторные отметки продлевают одну плашку до паузы', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showBeautifulSnackBar(
                  context,
                  message: 'Проверка выполнена',
                  groupKey: 'reality_check_done',
                  duration: const Duration(seconds: 1),
                  extendOnRepeat: true,
                ),
                child: const Text('отметить'),
              ),
            ),
          ),
        ),
      ),
    );
    final tap = find.text('отметить');
    final message = find.text('Проверка выполнена');

    await tester.tap(tap);
    await fadeIn(tester);
    final original = tester.element(message);
    for (var i = 0; i < 3; i++) {
      await tester.tap(tap);
      await tester.pump(const Duration(milliseconds: 660));
      expect(message, findsOneWidget);
      expect(tester.element(message), same(original));
    }

    // One pause starts the fade, but a tap during it reverses the existing
    // animation instead of booking a second entry or being deduplicated.
    await tester.pump(const Duration(milliseconds: 390));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(tap);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(message, findsOneWidget);
    expect(tester.element(message), same(original));

    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump(const Duration(milliseconds: 1000));
    expect(message, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('undo action runs once and dismisses the snackbar', (
    tester,
  ) async {
    var restored = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showBeautifulUndoSnackBar(
                  context,
                  message: 'Привычка удалена',
                  groupKey: 'test_delete',
                  actionLabel: 'Отменить',
                  onAction: () => restored++,
                ),
                child: const Text('удалить'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('удалить'));
    await fadeIn(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Привычка удалена'), findsOneWidget);
    final action = find.text('Отменить');
    expect(action, findsOneWidget);
    expect(
      find.ancestor(
        of: action,
        matching: find.byWidgetPredicate(
          (w) => w is ConstrainedBox && w.constraints.maxWidth == 354,
        ),
      ),
      findsOneWidget,
    );

    await tester.tap(action);
    await tester.tap(action);
    await tester.pumpAndSettle();

    expect(restored, 1);
    expect(find.text('Привычка удалена'), findsNothing);
    await tester.tap(find.text('удалить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 3500));
    expect(find.text('Отменить'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump();
    expect(find.text('Отменить'), findsNothing);
    expect(restored, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('быстрые удаления отменяются по одному с последнего', (
    tester,
  ) async {
    var restored = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ElevatedButton(
                    onPressed: () => showBeautifulUndoSnackBar(
                      context,
                      message: 'Задача удалена',
                      groupKey: 'task_delete',
                      actionLabel: 'Отменить',
                      onAction: () => restored = 'first',
                    ),
                    child: const Text('первая'),
                  ),
                  ElevatedButton(
                    onPressed: () => showBeautifulUndoSnackBar(
                      context,
                      message: 'Задача удалена',
                      groupKey: 'task_delete',
                      actionLabel: 'Отменить',
                      onAction: () => restored = 'second',
                    ),
                    child: const Text('вторая'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('первая'));
    await fadeIn(tester);
    await tester.tap(find.text('вторая'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Задача удалена (2)'), findsOneWidget);

    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(restored, 'second');
    expect(find.text('Задача удалена'), findsOneWidget);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(restored, 'first');
    expect(find.text('Задача удалена'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
