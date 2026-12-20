import 'package:agysha/widgets/press_scale.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Граница перерисовки охватывает весь наклон. Текст рисуется живым
/// параграфом и в движении, и в покое, без фильтра всей поверхности.
void main() {
  testWidgets('PressScale: RepaintBoundary снаружи Transform, не внутри', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: PressScale(
              pressedScale: 0.94,
              child: SizedBox(
                width: 240,
                height: 80,
                child: Center(child: Text('Жирный текст')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final text = find.text('Жирный текст');
    final transform = find.byKey(const ValueKey('press_scale_transform'));

    expect(
      find.descendant(of: transform, matching: find.byType(RepaintBoundary)),
      findsNothing,
      reason: 'внутри поворота не должно быть растрового кэша',
    );
    expect(
      find.ancestor(of: transform, matching: find.byType(RepaintBoundary)),
      findsWidgets,
      reason: 'карточка всё равно изолирована от соседей списка',
    );

    final gesture = await tester.startGesture(
      tester.getCenter(text) + const Offset(45, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.widget<Transform>(transform).filterQuality, isNull);
    final pose = tester.widget<Transform>(transform).transform;
    expect(pose.entry(0, 0), lessThan(1.0));
    expect(pose.entry(0, 2).abs(), greaterThan(.001));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<Transform>(transform).filterQuality, isNull);
  });
}
