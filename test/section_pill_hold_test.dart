import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/section_pill.dart';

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
              child: SizedBox(width: 304, height: 56, child: SectionPill()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  final selection = find.byKey(const ValueKey('section_selection'));
  double scaleOf(WidgetTester tester, Finder target) =>
      tester.renderObject(target).getTransformTo(null).entry(0, 0);

  testWidgets('в покое виден один индикатор без следов нажатия', (
    tester,
  ) async {
    await pumpPill(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('section_selection')), findsOneWidget);
    expect(scaleOf(tester, selection), 1);
  });

  testWidgets('при удержании сжимается бегунок, значки стоят на месте', (
    tester,
  ) async {
    await pumpPill(tester);
    final start = tester.getCenter(selection);
    final target = tester.getCenter(find.text('Задачи').first);
    final gesture = await tester.startGesture(target);
    for (var i = 0; i < 26; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getCenter(selection).dx, closeTo(target.dx, 1));
    expect(sectionCurrentIndex.value, 0);
    expect(scaleOf(tester, selection), inExclusiveRange(.86, .92));
    expect(scaleOf(tester, find.byKey(const ValueKey('section_icon_2'))), 1);
    expect(scaleOf(tester, find.byKey(const ValueKey('section_icon_0'))), 1);
    expect(
      find.descendant(
        of: find.byType(SectionPill),
        matching: find.byType(DecoratedBox),
      ),
      findsNWidgets(2),
    );
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(selection), start);
    expect(scaleOf(tester, selection), 1);
  });

  testWidgets('повторное нажатие снова сжимает бегунок', (tester) async {
    await pumpPill(tester);
    final center = tester.getCenter(selection);
    for (var i = 0; i < 3; i++) {
      final gesture = await tester.startGesture(center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(scaleOf(tester, selection), lessThan(.95));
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

  testWidgets('подпись раздела сохраняет размер при наклоне ячейки', (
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
    final restText = tester.renderObject(label).getTransformTo(null);

    // Держим палец на подписи все кадры, пока идёт отдача нажатия.
    final gesture = await tester.startGesture(
      tester.getCenter(label) + const Offset(8, 0),
    );
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getRect(label), rest);
      expect(tester.renderObject(label).getTransformTo(null), restText);
    }
    expect(scaleOf(tester, selection), lessThan(.91));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(label), rest);

    // A tap within a single frame still compresses the moving indicator.
    final previousTap = sectionTabTap.value;
    await tester.tapAt(tester.getCenter(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(scaleOf(tester, selection), lessThan(.98));
    expect(sectionTabTap.value, previousTap + 1);
    await tester.pumpAndSettle();
    expect(scaleOf(tester, selection), 1);
  });
}
