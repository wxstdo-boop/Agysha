import 'package:agysha/widgets/press_scale.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Подсветка нажатия (`pressOverlay`) не должна менять РАСКЛАДКУ.
///
/// Внутри [PressScale] подсветка кладётся в `Stack` поверх содержимого, а
/// `Stack` по умолчанию раздаёт детям СВОБОДНЫЕ ограничения: шляпка клавиши
/// в `Expanded` сжималась до ширины буквы и прилипала влево — владелец
/// видел «клавиши съехали влево и не под фон». Лечится `StackFit.passthrough`.
void main() {
  testWidgets('с подсветкой нажатия ячейка заполняет свою ширину', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 330,
              child: Row(
                children: [
                  for (var i = 0; i < 11; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 0.25),
                        child: PressScale(
                          pressedScale: 0.9,
                          enableTilt: false,
                          pressOverlay: pressTintOverlay(
                            BorderRadius.circular(12),
                            strength: 0.16,
                          ),
                          child: const SizedBox(height: 56, child: Text('ж')),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final cell = tester.getSize(find.byType(SizedBox).at(1));
    final key = tester.getSize(find.byType(PressScale).first);
    expect(
      key.width,
      closeTo(330 / 11 - 0.5, 0.6),
      reason: 'клавиша занимает свою ячейку целиком, а не ширину буквы',
    );
    expect(cell.width, greaterThan(0));
  });

  testWidgets('без подсветки ширина та же', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 330,
              child: Row(
                children: [
                  for (var i = 0; i < 11; i++)
                    Expanded(
                      child: PressScale(
                        pressedScale: 0.9,
                        enableTilt: false,
                        child: const SizedBox(height: 56, child: Text('ж')),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final key = tester.getSize(find.byType(PressScale).first);
    expect(key.width, closeTo(330 / 11, 0.6));
  });
}
