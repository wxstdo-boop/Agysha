import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/due_date_picker.dart';

/// Диалог выбора даты не должен менять высоту при смене месяца: раньше
/// число недель менялось (5↔6) и диалог «скукоживался»/раздувался скачком —
/// экран дёргался.
void main() {
  testWidgets('высота диалога не меняется при перелистывании месяца', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    late BuildContext ctx;
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return const Scaffold(body: SizedBox());
            },
          ),
        ),
      ),
    );

    // Открываем пикер на феврале 2026 (28 дней — ровно 5 недель).
    final future = showDueDatePicker(ctx, DateTime(2026, 2, 10));
    await tester.pumpAndSettle();
    final h1 = tester.getSize(find.byType(Dialog)).height;

    // Листаем вперёд на месяц с 6 неделями (март 2026).
    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.pumpAndSettle();
    final h2 = tester.getSize(find.byType(Dialog)).height;

    expect(
      h2,
      closeTo(h1, 0.5),
      reason: 'высота календаря фиксирована — диалог не должен дёргаться',
    );

    Navigator.of(ctx).pop();
    await tester.pumpAndSettle();
    await future;
  });

  testWidgets('Отмена, Готово и крестик сжимаются и наклоняются', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late BuildContext context;
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Builder(
            builder: (ctx) {
              context = ctx;
              return const Scaffold();
            },
          ),
        ),
      ),
    );

    final initial = DateTime(2026, 12, 19);
    final selected = showDueDatePicker(context, initial);
    await tester.pumpAndSettle();
    final actions = [
      find.widgetWithText(TextButton, 'Отмена'),
      find.widgetWithText(FilledButton, 'Готово'),
      find.byIcon(Icons.close_rounded),
    ];
    for (final action in actions) {
      final pose = find.ancestor(
        of: action,
        matching: find.byKey(const ValueKey('press_scale_transform')),
      );
      Transform transform() => tester.widget<Transform>(pose);
      final finger = await tester.startGesture(
        tester.getCenter(action) + const Offset(8, 3),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 145));
      expect(transform().transform.entry(0, 0), lessThan(.97));
      expect(transform().transform.entry(2, 0).abs(), greaterThan(.001));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(transform().transform.isIdentity(), isTrue);
    }
    await tester.tap(actions[1]);
    await tester.pumpAndSettle();
    expect(await selected, initial);
  });

  testWidgets('быстрое листание через новый год сохраняет месяц и выбор', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late BuildContext context;
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Builder(
            builder: (ctx) {
              context = ctx;
              return const Scaffold();
            },
          ),
        ),
      ),
    );
    final selected = showDueDatePicker(context, DateTime(2026, 12, 19));
    await tester.pumpAndSettle();
    final height = tester.getSize(find.byType(Dialog)).height;
    final next = find.byIcon(Icons.chevron_right_rounded);
    for (var month = 1; month <= 3; month++) {
      await tester.tap(next);
      await tester.pump();
      await tester.pump(Duration(milliseconds: month == 3 ? 16 : 80));
      expect(
        find.byKey(ValueKey('calendar-2027-$month')),
        findsOneWidget,
      );
    }
    // A rapid tap sequence has only the latest two scenes in the tree.
    expect(find.byKey(const ValueKey('calendar-2026-12')), findsNothing);
    expect(find.byKey(const ValueKey('calendar-2027-1')), findsNothing);
    final oldDay = find.byKey(const ValueKey('day-2027-2-12'));
    final newDay = find.byKey(const ValueKey('day-2027-3-12'));
    expect(oldDay, findsOneWidget);
    expect(
      find.ancestor(
        of: oldDay,
        matching: find.byWidgetPredicate(
          (widget) => widget is IgnorePointer && widget.ignoring,
        ),
      ),
      findsWidgets,
    );
    expect(newDay, findsOneWidget);
    // Select the current date before the transition has completed.
    await tester.tap(newDay);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Dialog)).height, closeTo(height, .5));
    await tester.tap(find.widgetWithText(FilledButton, 'Готово'));
    await tester.pumpAndSettle();
    expect(await selected, DateTime(2027, 3, 12));
    expect(tester.takeException(), isNull);
  });
}
