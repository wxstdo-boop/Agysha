import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/section_pill.dart';
import 'package:agysha/widgets/press_scale.dart';

/// Таблетка разделов: постоянной подложки-камня больше нет, а мягкая
/// красная плашка вспыхивает ТОЛЬКО под пальцем и обязана вспыхивать
/// снова при каждом повторном нажатии.
///
/// Раньше камень с постоянной заливкой конкурировал с текстом и на Impeller
/// терялся кадром при серии быстрых тапов — это и читалось как «подложка
/// пропала после пары нажатий». Теперь подложку рисует PressScale-отдача
/// (`pressTint`), у таблеток она без мёртвого интервала (`repeatGuard`
/// нулевой), поэтому второй и третий тап вспыхивают так же, как первый.
void main() {
  setUp(() {
    sectionCurrentIndex.value = 0;
    sectionRailPage.value = 0;
    sectionDragPage.value = null;
  });

  Future<void> pumpPill(WidgetTester tester) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(width: 304, height: 54, child: SectionPill()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Максимальная альфа красной отдачи среди подложек таблетки.
  double tintAlpha(WidgetTester tester) {
    var best = 0.0;
    for (final box in tester.widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(SectionPill),
        matching: find.byType(DecoratedBox),
      ),
    )) {
      final deco = box.decoration;
      if (deco is! BoxDecoration) continue;
      final color = deco.color;
      if (color == null) continue;
      // Отдача — ровно 0xFFFF453A с переменной альфой.
      if ((color.r - Color(0xFFFF453A).r).abs() > 0.001) continue;
      if ((color.g - Color(0xFFFF453A).g).abs() > 0.001) continue;
      if ((color.b - Color(0xFFFF453A).b).abs() > 0.001) continue;
      if (color.a > best) best = color.a;
    }
    return best;
  }

  testWidgets('в покое постоянной подложки под разделами нет', (tester) async {
    await pumpPill(tester);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_SectionStone',
      ),
      findsNothing,
      reason: 'постоянный камень удалён — разделы это просто текст',
    );
    expect(tintAlpha(tester), lessThan(0.01));
  });

  testWidgets('при нажатии подложка проявляется и гаснет после отпускания', (
    tester,
  ) async {
    await pumpPill(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(SectionPill)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      tintAlpha(tester),
      greaterThan(0.02),
      reason: 'под пальцем обязана быть мягкая красная подложка',
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tintAlpha(tester),
      lessThan(0.01),
      reason: 'подложка живёт только под пальцем',
    );
  });

  testWidgets('после пары быстрых нажатий подложка вспыхивает снова', (
    tester,
  ) async {
    await pumpPill(tester);
    final center = tester.getCenter(find.byType(SectionPill));
    for (var i = 0; i < 3; i++) {
      final gesture = await tester.startGesture(center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(
        tintAlpha(tester),
        greaterThan(0.02),
        reason: 'нажатие №${i + 1} должно давать подложку (repeatGuard = 0)',
      );
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pumpAndSettle();
  });

  testWidgets('микродрожание пальца при удержании не двигает разделы', (
    tester,
  ) async {
    await pumpPill(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(SectionPill)),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(120, 0));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final before = sectionDragPage.value;
    for (var i = 0; i < 40; i++) {
      await gesture.moveBy(Offset(i.isEven ? -2 : 2, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      sectionDragPage.value,
      before,
      reason: 'дрожание руки не двигает разделы',
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('осознанный медленный свайп всё же двигает разделы', (
    tester,
  ) async {
    await pumpPill(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(SectionPill)),
    );
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(8, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      sectionDragPage.value,
      isNotNull,
      reason: 'осознанный свайп не должен глушиться дедзоной',
    );
    expect(sectionDragPage.value!, greaterThan(0.5));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('подпись раздела плавно наклоняется вместе с ячейкой', (
    tester,
  ) async {
    await pumpPill(tester);
    final label = find
        .descendant(
          of: find.byType(SectionPill),
          matching: find.text('Привычки'),
        )
        .first;
    final rest = tester.getRect(label);

    // Держим палец на подписи все кадры, пока идёт отдача нажатия.
    final gesture = await tester.startGesture(tester.getCenter(label));
    final chrome = find.descendant(
      of: find.ancestor(of: label, matching: find.byType(PressScale)).first,
      matching: find.byKey(const ValueKey('press_scale_transform')),
    );
    final restChrome = tester.widget<Transform>(chrome).transform.clone();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final pose = tester.widget<Transform>(chrome).transform;
      final text = tester.renderObject(label).getTransformTo(null);
      // FittedBox can scale the label down on narrow phones. Its baseline
      // must still have the same slope as the cell at every frame.
      expect(
        text.entry(1, 0) / text.entry(0, 0),
        closeTo(pose.entry(1, 0) / pose.entry(0, 0), 0.00001),
      );
      expect(text.entry(3, 0), 0);
      expect(text.entry(3, 1), 0);
    }
    final pressedChrome = tester.widget<Transform>(chrome).transform;
    expect(pressedChrome.entry(0, 0), lessThan(0.88));
    expect(pressedChrome.entry(1, 0).abs(), greaterThan(0.001));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(label), rest);
    expect(tester.widget<Transform>(chrome).transform, restChrome);

    // A down/up in the same frame used to be practically invisible.
    final previousTap = sectionTabTap.value;
    await tester.tapAt(tester.getCenter(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 35));
    expect(
      tester.widget<Transform>(chrome).transform.entry(0, 0),
      lessThan(0.96),
    );
    expect(sectionTabTap.value, previousTap + 1);
    expect(tester.getRect(label).width, lessThan(rest.width));
    await tester.pumpAndSettle();
    expect(tester.widget<Transform>(chrome).transform, restChrome);
  });
}
