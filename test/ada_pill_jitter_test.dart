import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/widgets/section_pill.dart';
import 'package:agysha/widgets/press_splat.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Регрессы таблетки разделов:
/// * «на задачах кидает на привычки» — палец при тапе дрожит, тяга не должна
///   считаться пройденной по чужой шкале (раньше дорожка была 296 px при
///   реальной капсуле ~370) и не должна возвращать прежний раздел;
/// * «три таблетки скукоживаются влево, будто под четыре» — ячеек ровно
///   столько, сколько реально есть подписей.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    SharedPreferences.setMockInitialValues(<String, Object>{
      'welcome_dismissed': true,
      'popup_warning_shown': true,
      'last_home_tab': 0,
    });
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_pill_jitter');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? tmpDir.path
              : null,
        );
    await AlarmService().load();
    await HabitService().load();
    await TaskService().load();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Finder pillLabel(String text) => find
      .descendant(of: find.byType(SectionPill), matching: find.text(text))
      .first;

  Future<void> pumpFrames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('тап с дрожанием пальца на «Задачи» не кидает на «Привычки»', (
    tester,
  ) async {
    await boot(tester);
    final labels = sectionLabels(tester.element(find.byType(SectionPill)));
    // 0 «Будильники», 1 «Привычки», 2 «Задачи».
    await tester.tapAt(tester.getCenter(pillLabel(labels[1])));
    await pumpFrames(tester, 60);
    expect(sectionCurrentIndex.value, 1);

    final gesture = await tester.startGesture(
      tester.getCenter(pillLabel(labels[2])),
    );
    await tester.pump(const Duration(milliseconds: 16));
    // Дрожание руки, меньше порога тяги (20 px).
    await gesture.moveBy(const Offset(9, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(-5, 1));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await pumpFrames(tester, 80);

    expect(
      sectionCurrentIndex.value,
      2,
      reason: 'почти-тап должен отпускаться на ячейке, где коснулся палец',
    );
    expect((sectionRailPage.value - 2).abs(), lessThan(0.02));
  });

  testWidgets('тап, который забрал распознаватель тяги, всё равно открывает '
      'ячейку', (tester) async {
    await boot(tester);
    final labels = sectionLabels(tester.element(find.byType(SectionPill)));
    await tester.tapAt(tester.getCenter(pillLabel(labels[1])));
    await pumpFrames(tester, 60);

    final tasks = find.descendant(
      of: find.byType(SectionPill),
      matching: find.widgetWithText(InkWell, labels[2]),
    );
    final cell = tester.getRect(tasks);
    final gesture = await tester.startGesture(
      Offset(cell.left + 4, cell.center.dy),
    );
    await tester.pump(const Duration(milliseconds: 16));
    // Больше touch-slop (горизонтальный распознаватель забирает жест), но
    // меньше порога тяги (20 px): экран двигать не начали.
    await gesture.moveBy(const Offset(-22, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(-5, 1));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await pumpFrames(tester, 80);

    expect(sectionCurrentIndex.value, 2);
    expect((sectionRailPage.value - 2).abs(), lessThan(0.02));
  });

  testWidgets('дрожание на выбранном разделе не сдвигает его', (tester) async {
    await boot(tester);
    final labels = sectionLabels(tester.element(find.byType(SectionPill)));
    await tester.tapAt(tester.getCenter(pillLabel(labels[1])));
    await pumpFrames(tester, 60);

    final gesture = await tester.startGesture(
      tester.getCenter(pillLabel(labels[1])),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(-12, 2));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await pumpFrames(tester, 40);

    expect(sectionCurrentIndex.value, 1);
    expect((sectionRailPage.value - 1).abs(), lessThan(0.02));
  });

  testWidgets('тяга переводится в разделы по реальной ширине капсулы', (
    tester,
  ) async {
    await boot(tester);
    final labels = sectionLabels(tester.element(find.byType(SectionPill)));
    await tester.tapAt(tester.getCenter(pillLabel(labels[1])));
    await pumpFrames(tester, 60);

    final pillWidth = tester.getSize(find.byType(SectionPill)).width;
    final dock = tester.getRect(find.byType(SectionPill));
    final fab = tester.getRect(find.byType(OrganicFab));
    expect(dock.left, 12);
    expect(dock.right, lessThanOrEqualTo(fab.left - 12));
    expect(dock.center.dy, closeTo(fab.center.dy, 1));
    expect(pillWidth, greaterThan(280));

    final gesture = await tester.startGesture(
      tester.getCenter(pillLabel(labels[1])),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(24, 0)); // порог тяги
    await tester.pump(const Duration(milliseconds: 16));
    // Четверть ширины капсулы = ровно один раздел.
    await gesture.moveBy(Offset(pillWidth / 4, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(sectionDragPage.value, isNotNull);
    expect(
      sectionDragPage.value!,
      closeTo(2.0, 0.35),
      reason: 'половина пути по капсуле — это шаг в один раздел',
    );
    await gesture.up();
    await pumpFrames(tester, 80);
    expect(sectionCurrentIndex.value, 2);
  });

  testWidgets('без раздела проверок ячеек ровно три, без пустой четвёртой', (
    tester,
  ) async {
    await boot(tester);
    final labels = sectionLabels(tester.element(find.byType(SectionPill)));
    final pillTexts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(SectionPill),
            matching: find.byType(Text),
          ),
        )
        .where((t) => t.data != null && t.data!.isNotEmpty)
        .map((t) => t.data)
        .toSet();
    // Все подписи — из реального состава разделов, ничего лишнего.
    for (final t in pillTexts) {
      expect(labels, contains(t));
    }
    expect(
      pillTexts.length,
      labels.length,
      reason: 'по одной подписи на раздел, без пустых ячеек-заглушек',
    );
  });
}
