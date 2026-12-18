import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/section_pill.dart';
import 'package:agysha/widgets/press_scale.dart';

/// Выделение раздела остаётся на панели, а дополнительная отдача
/// под пальцем плавно гаснет при отпускании и отмене.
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

  double tintAlpha(WidgetTester tester) {
    final cells = find.descendant(
      of: find.byType(SectionPill),
      matching: find.byType(PressScale),
    );
    final boxes = find.descendant(
      of: cells,
      matching: find.byType(DecoratedBox),
    );
    var best = 0.0;
    for (final box in tester.widgetList<DecoratedBox>(boxes)) {
      final decoration = box.decoration;
      if (decoration is! BoxDecoration) continue;
      final opacity = decoration.color?.a ?? 0;
      if (opacity > best) best = opacity;
    }
    return best;
  }

  testWidgets('в покое виден один индикатор без следов нажатия', (
    tester,
  ) async {
    await pumpPill(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('section_selection')), findsOneWidget);
    expect(tintAlpha(tester), lessThan(0.01));
  });

  testWidgets('при нажатии подложка проявляется и гаснет после отпускания', (
    tester,
  ) async {
    await pumpPill(tester);
    final selection = find.byKey(const ValueKey('section_selection'));
    final start = tester.getCenter(selection);
    final target = tester.getCenter(find.text('Задачи').first);
    final gesture = await tester.startGesture(target);
    for (var i = 0; i < 26; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getCenter(selection).dx, closeTo(target.dx, 1));
    expect(sectionCurrentIndex.value, 0);
    expect(
      tintAlpha(tester),
      greaterThan(0.02),
      reason: 'под пальцем обязана быть мягкая подложка',
    );
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(selection), start);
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
    final gesture = await tester.startGesture(
      tester.getCenter(label) + const Offset(8, 0),
    );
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
