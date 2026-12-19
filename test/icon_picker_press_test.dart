import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
    // Плитка живёт в прокручиваемой сетке, поэтому тап-распознаватель ждёт
    // арену жестов ~100 мс: это его дедлайн, а не задержка приложения.
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 60));

    expect(tilePresses, findsOneWidget, reason: 'сжимается ровно одна плитка');
    final scale = tester.widget<ScaleTransition>(tilePresses).scale.value;
    expect(scale, greaterThan(0.9));
    expect(scale, lessThan(1.0));

    // Отпускание вне тапа (жест отменили) возвращает плитку и снимает канал.
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tilePresses, findsNothing);
  });

  testWidgets('a downward grid flick does not drag the picker route', (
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
    await tester.fling(grid, const Offset(0, -180), 1700);
    await tester.pumpAndSettle();
    await tester.fling(grid, const Offset(0, 170), 1700);
    await tester.pumpAndSettle();
    expect(grid, findsOneWidget);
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
