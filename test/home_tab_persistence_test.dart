import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/l10n/translations.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/reality_check_service.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/widgets/animated_fab_row.dart';
import 'package:agysha/widgets/section_pill.dart';

/// Раздел, выбранный тапом, обязан попасть на диск ДО того, как приложение
/// свернут.
///
/// Регресс: запись жила в отложенном таймере, который стартовал только на
/// остановке пружины (до ~1 с после тапа) плюс 450 мс запаса. Свернул
/// приложение в этом окне — на диск уходил ПРЕЖНИЙ раздел, и после перезахода
/// человека выбрасывало на «Привычки» из «Задач» (владелец: «рандомно
/// кидает»).
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    sectionPillSnapByPage.clear();
    sectionPillSnapTarget.value = null;
    SharedPreferences.setMockInitialValues(<String, Object>{
      'welcome_dismissed': true,
      'popup_warning_shown': true,
      'last_home_tab': 1,
    });
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_tab_persist');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? tmpDir.path
              : null,
        );
    await RealityCheckService().load();
    RealityCheckService().setEnabled(false);
    await AlarmService().load();
    await HabitService().load();
    await TaskService().load();
    await Future<void>.delayed(const Duration(milliseconds: 80));
  });

  tearDown(() async {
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

  double? page(WidgetTester tester) {
    final pv = find.byType(PageView);
    if (pv.evaluate().isEmpty) return null;
    return tester.widget<PageView>(pv.first).controller?.page;
  }

  Future<void> tapTasks(WidgetTester tester) {
    final pill = find.byType(SectionPill).first;
    final tasks = Translations.tasksOf(tester.element(pill));
    return tester.tap(
      find.descendant(of: pill, matching: find.widgetWithText(InkWell, tasks)),
    );
  }

  testWidgets('тап по «Задачам» пишется в prefs сразу при сворачивании', (
    tester,
  ) async {
    await boot(tester);
    expect(globalPrefs.getInt('last_home_tab'), 1);

    await tapTasks(tester);
    // Один кадр: карусель ещё в пути, пружина не остановилась.
    await tester.pump(const Duration(milliseconds: 32));
    expect(
      globalPrefs.getInt('last_home_tab'),
      1,
      reason: 'на диск раздел уходит отложенно — это и есть экономия кадра',
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(
      globalPrefs.getInt('last_home_tab'),
      2,
      reason: 'при сворачивании выбранный раздел обязан уйти на диск',
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });

  testWidgets('после перезахода карусель стоит на сохранённых «Задачах»', (
    tester,
  ) async {
    await boot(tester);
    await tapTasks(tester);
    await tester.pump(const Duration(milliseconds: 32));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(globalPrefs.getInt('last_home_tab'), 2);

    expect(page(tester), 2.0);
    // Flutter suspends frames while paused. Resume before replacing the
    // widget tree so this exercises a real unmount and a fresh controller.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // Перезаход: дерево сносится, Home монтируется заново.
    await tester.pumpWidget(const SizedBox.shrink());
    expect(find.byType(HomeScreen), findsNothing);
    await tester.pump();
    await boot(tester);

    expect(page(tester), 2.0);
    expect(sectionCurrentIndex.value, 2);
  });
}
