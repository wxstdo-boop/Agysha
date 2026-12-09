import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/reality_check_service.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/widgets/section_pill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Старт при ВЫКЛЮЧЕННЫХ проверках реальности.
///
/// Две жалобы владельца:
///  * «три раздела скукожились под четыре» — Home пересоздавали (ПИН,
///    перезапуск) посреди отъезда «Проверок», и статический флаг
///    [sectionRcLeaving] оставался поднятым навсегда: карусель держала
///    четыре страницы, а таблетка три ячейки;
///  * «с трёх разделов кидает на второй» — сохранённая вкладка «Проверки»
///    (индекс 3) уходила в `PageController(initialPage: 3)` при трёх
///    страницах, и страховка перекидывала карусель на «Задачи» первым кадром.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 3));
    SharedPreferences.setMockInitialValues(<String, Object>{
      'welcome_dismissed': true,
      'popup_warning_shown': true,
      'last_home_tab': 3,
    });
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_pill_start_rc');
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
    final service = RealityCheckService();
    await service.load();
    service.setEnabled(false);
    await service.forceSave();
    // Состояние «прошлый Home умер посреди отъезда раздела».
    sectionRcLeaving.value = true;
    sectionCount.value = 4;
  });

  tearDown(() async {
    sectionRcLeaving.value = false;
    sectionCount.value = 4;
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
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('три раздела, чистый флаг и живая вкладка', (tester) async {
    await boot(tester);
    final pages = tester.widget<PageView>(find.byType(PageView));
    expect(
      (pages.childrenDelegate as SliverChildListDelegate).children.length,
      3,
      reason: 'карусель строится по сервису, а не по застрявшему флагу',
    );
    expect(
      sectionRcLeaving.value,
      isFalse,
      reason: 'новый Home начинает с чистым флагом «Проверки уезжают»',
    );
    expect(sectionCount.value, 3);
    expect(
      sectionCurrentIndex.value,
      2,
      reason: 'сохранённая вкладка «Проверки» уводит на последнюю живую',
    );
    expect(
      sectionLabels(tester.element(find.byType(PageView))),
      hasLength(3),
      reason: 'лишней четвёртой ячейки в таблетке быть не должно',
    );
    expect(find.text('Проверки'), findsNothing);
  });

  testWidgets('чтение выключенных проверок сохраняет три вкладки и Задачи', (
    tester,
  ) async {
    await boot(tester);
    final tasks = find.text('Задачи').first;
    final before = tester.getCenter(tasks);

    await tester.runAsync(RealityCheckService().load);
    await tester.pump();
    expect(sectionCount.value, 3);
    expect(sectionRcLeaving.value, isFalse);
    expect(tester.getCenter(tasks), before);

    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(sectionCurrentIndex.value, 2);
    expect(sectionRailPage.value, closeTo(2.0, 0.02));
  });
}
