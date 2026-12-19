import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/widgets/premium_empty_state.dart';
import 'package:agysha/widgets/section_pill.dart';

/// Пустое состояние трёх разделов (привычки, задачи, будильники) обязано
/// стоять в одном и том же месте: над нижней навигацией, а не выше
/// него. Общая обёртка [SectionEmptyState] — единственное место, где этот
/// отступ задан, поэтому его и проверяем.
void main() {
  testWidgets('пустое состояние стоит над нижней навигацией', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SectionEmptyState(
            child: SizedBox(height: 120, key: ValueKey('empty_child')),
          ),
        ),
      ),
    );

    final scroll = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    );
    expect(
      scroll.padding,
      const EdgeInsets.only(
        top: kSectionTopInset,
        bottom: kSectionDockHeight + 28,
      ),
    );
    expect(scroll.physics, isA<AlwaysScrollableScrollPhysics>());
    expect(find.byKey(const ValueKey('empty_child')), findsOneWidget);

    // Карточка стоит ПО ЦЕНТРУ свободной области под слотом таблетки, а не
    // прилипает к верхнему краю. Экран теста — 800x600.
    final view = tester.view;
    final width = view.physicalSize.width / view.devicePixelRatio;
    final height = view.physicalSize.height / view.devicePixelRatio;
    const top = kSectionTopInset;
    final rect = tester.getRect(find.byKey(const ValueKey('empty_child')));
    expect(
      rect.center.dy,
      closeTo(top + (height - top - kSectionDockHeight - 28) / 2, 1.0),
    );
    expect(rect.center.dx, closeTo(width / 2, 1.0));
  });

  testWidgets('reduced motion swaps empty content without an outgoing ghost', (
    tester,
  ) async {
    Future<void> pumpStage(bool empty) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: SectionEmptySwitcher(
              child: empty
                  ? const Text('Нет событий', key: ValueKey('empty'))
                  : const Text('Список', key: ValueKey('list')),
            ),
          ),
        ),
      ),
    );
    await pumpStage(true);
    expect(find.byKey(const ValueKey('empty')), findsOneWidget);

    await pumpStage(false);
    await tester.pump();
    expect(find.byKey(const ValueKey('empty')), findsNothing);
    expect(find.byKey(const ValueKey('list')), findsOneWidget);
  });

  testWidgets('a fast reversal retains the two stages and their opacity', (
    tester,
  ) async {
    Future<void> pumpStage(bool empty) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SectionEmptySwitcher(
            child: empty
                ? const Text('Нет событий', key: ValueKey('empty'))
                : const Text('Список', key: ValueKey('list')),
          ),
        ),
      ),
    );
    final empty = find.byKey(const ValueKey('empty'));
    final list = find.byKey(const ValueKey('list'));
    double alpha(Finder slot) => tester
        .widget<FadeTransition>(
          find.ancestor(of: slot, matching: find.byType(FadeTransition)).first,
        )
        .opacity
        .value;
    await pumpStage(true);
    final original = tester.element(empty);
    await pumpStage(false);
    await tester.pump(const Duration(milliseconds: 120));
    final before = alpha(empty);
    expect(before, inExclusiveRange(.5, 1));
    expect(list, findsOneWidget);

    await pumpStage(true);
    expect(tester.element(empty), same(original));
    expect(empty, findsOneWidget);
    expect(list, findsOneWidget);
    expect(alpha(empty), closeTo(before, .01));
    await tester.pump(const Duration(milliseconds: 200));
    expect(empty, findsOneWidget);
    expect(list, findsNothing);
    expect(alpha(empty), 1);
  });
}
