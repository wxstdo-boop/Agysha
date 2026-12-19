import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/utils/design_tokens.dart';
import 'package:agysha/widgets/icon_picker_sheet.dart';

/// Сетка выбора значка листается без «тормозов»: у плиток больше нет своих
/// неявных анимаций нажатия.
///
/// Раньше каждая из ~490 плиток несла `AnimatedScale` (неявный контроллер +
/// тикер), а `GridView` при прокрутке непрерывно создаёт и уничтожает плитки.
/// Тест фиксирует новое устройство: канал сжатия ОДИН на всю шторку, и
/// `ScaleTransition` появляется только у плитки под пальцем.
void main() {
  testWidgets('сжатие плитки идёт одним каналом на всю сетку', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 420,
            child: IconPickerSheet(selectedCodePoint: Icons.bolt.codePoint),
          ),
        ),
      ),
    );

    // Считаем только каналы ВНУТРИ сетки: у страницы маршрута свой
    // ScaleTransition (переход Material), к плиткам он не относится.
    final tilePresses = find.descendant(
      of: find.byType(GridView),
      matching: find.byType(ScaleTransition),
    );

    // В покое ни одна плитка не держит анимации нажатия.
    expect(tilePresses, findsNothing);

    final tile = find
        .descendant(of: find.byType(GridView), matching: find.byType(Icon))
        .first;
    final gesture = await tester.startGesture(tester.getCenter(tile));
    // Press feedback is visible before a tap recognizer's 100 ms deadline.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 35));

    expect(tilePresses, findsOneWidget, reason: 'сжимается ровно одна плитка');
    final scale = tester.widget<ScaleTransition>(tilePresses).scale.value;
    expect(scale, greaterThan(0.9));
    expect(scale, lessThan(1.0));

    // Отпускание вне тапа (жест отменили) возвращает плитку и снимает канал.
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tilePresses, findsNothing);
  });

  testWidgets('compact red grip dismisses without stealing grid swipes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => IconPickerSheet.show(context, 0),
              child: const Text('Open picker'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    final grid = find.byType(GridView);
    final picker = find.byType(IconPickerSheet);
    final grip = find.byKey(const ValueKey('icon_picker_red_grip'));
    final gripRect = tester.getRect(grip);
    final title = find.descendant(of: picker, matching: find.byType(Text)).first;
    final decoration = tester.widget<DecoratedBox>(
      find.ancestor(of: grip, matching: find.byType(DecoratedBox)).first,
    ).decoration as BoxDecoration;
    expect(decoration.color, BrandColors.blood.withValues(alpha: .45));
    expect(gripRect.size, const Size(40, 4));
    expect(gripRect.top - tester.getTopLeft(picker).dy, 16);
    expect(tester.getTopLeft(title).dy - gripRect.bottom, 16);
    await tester.fling(grid, const Offset(0, -180), 1700);
    await tester.pumpAndSettle();
    await tester.fling(grid, const Offset(0, 170), 1700);
    await tester.pumpAndSettle();
    expect(grid, findsOneWidget);
    await tester.fling(grip, const Offset(0, 100), 1200);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a fast flick coasts without skipping the icon grid', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 420,
            child: IconPickerSheet(selectedCodePoint: 0),
          ),
        ),
      ),
    );

    final grid = find.byType(GridView);
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: grid, matching: find.byType(Scrollable)),
        )
        .position;
    await tester.fling(grid, const Offset(0, -120), 4500);
    final released = position.pixels;
    expect(released, greaterThan(40), reason: 'drag still follows the finger');

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(position.pixels, greaterThan(released));
    expect(position.pixels - released, lessThan(45));

    // Sample equal frame steps: motion continues, never speeds back up, and
    // doesn't stop in a single frame when a fling is slightly stronger.
    var lastPixels = position.pixels;
    var lastStep = (lastPixels - released) / 2;
    for (var frame = 0; frame < 9; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final step = position.pixels - lastPixels;
      expect(step, greaterThan(0));
      expect(step, lessThanOrEqualTo(lastStep + .1));
      lastPixels = position.pixels;
      lastStep = step;
    }

    await tester.pumpAndSettle();
    expect(position.pixels, lessThan(released + position.viewportDimension));
    expect(position.outOfRange, isFalse);
    expect(tester.takeException(), isNull);
  });
}
