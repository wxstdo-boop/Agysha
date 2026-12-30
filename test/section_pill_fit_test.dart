import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/section_pill.dart';
import 'package:agysha/widgets/tilt_surface.dart';

/// Кегль подписей таблетки разделов подбирается под РЕАЛЬНУЮ ширину строки.
///
/// Регресс: раньше подобранный кегль кешировался без ширины и не мог расти
/// обратно («чтобы не расправлялось на глазах»). Первый узкий кадр после
/// перезахода навсегда закреплял мелкий кегль, и строка стояла скукоженной в
/// левой половине экрана, хотя ширины было вдоволь.
void main() {
  setUp(() {
    sectionCurrentIndex.value = 0;
    sectionRailPage.value = 0;
    sectionDragPage.value = null;
  });

  Future<double> pumpAtWidth(WidgetTester tester, double width) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                height: 54,
                child: const SectionPill(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final labels = find.descendant(
      of: find.byType(SectionPill),
      matching: find.byType(Text),
    );
    expect(labels, findsWidgets);
    final caption = find.ancestor(
      of: labels.first,
      matching: find.byWidgetPredicate((w) => w is TiltLabel && w.stable),
    ).first;
    final ink = TiltLabel.debugInk(tester.renderObject(caption));
    expect(ink, isNotNull);
    sectionDragPage.value = .44;
    await tester.pump(const Duration(milliseconds: 16));
    expect(TiltLabel.debugInk(tester.renderObject(caption)), same(ink));
    sectionDragPage.value = null;
    final style = tester.widget<Text>(labels.first).style;
    return style?.fontSize ?? 0;
  }

  test('дрожание ширины не пересчитывает кегль', () {
    const key = 'Будильники|Привычки|Задачи#3@100';
    // Тот же состав и та же ширина (в пределах допуска) — пересчёта нет.
    expect(
      sectionPillFitStale(
        key: key,
        cachedKey: key,
        width: 375,
        cachedWidth: 371,
      ),
      isFalse,
    );
    // Состав подписей сменился (включили проверки) — пересчитываем.
    expect(
      sectionPillFitStale(
        key: 'Будильники|Привычки|Задачи|Проверки#4@100',
        cachedKey: key,
        width: 371,
        cachedWidth: 371,
      ),
      isTrue,
    );
    // Системный масштаб шрифта сменился — пересчитываем.
    expect(
      sectionPillFitStale(
        key: 'Будильники|Привычки|Задачи#3@130',
        cachedKey: key,
        width: 371,
        cachedWidth: 371,
      ),
      isTrue,
    );
    // Ширина ушла заметно (поворот экрана) — пересчитываем.
    expect(
      sectionPillFitStale(
        key: key,
        cachedKey: key,
        width: 700,
        cachedWidth: 371,
      ),
      isTrue,
    );
  });

  testWidgets('после узкого кадра кегль растёт под широкую строку', (
    tester,
  ) async {
    final narrow = await pumpAtWidth(tester, 320);
    final wide = await pumpAtWidth(tester, 900);

    expect(narrow, greaterThanOrEqualTo(10));
    expect(
      wide,
      greaterThan(narrow),
      reason: 'широкая строка должна получить кегль крупнее узкой',
    );
  });
}
