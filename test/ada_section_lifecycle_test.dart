import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/l10n/translations.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/reality_check_service.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/widgets/section_pill.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Переход в фон посреди переезда не должен откатывать выбранный раздел.
///
/// Регресс: `inactive` доводил карусель до `_currentIndex`, а он обновляется
/// только когда страница уже доехала. Тап по «Задачам» из «Привычек» и
/// сворачивание/потеря фокуса в полёте возвращали карусель на «Привычки» —
/// владелец: «на задачах кидает на привычки».
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 5));
    SharedPreferences.setMockInitialValues(<String, Object>{
      'welcome_dismissed': true,
      'popup_warning_shown': true,
      'last_home_tab': 1,
    });
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_section_lifecycle');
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
    await JsonFile.read('reality_check_data');
  });

  tearDown(() async {
    RealityCheckService().setEnabled(true);
    // Queue behind the asynchronous settings write before deleting the sandbox.
    await JsonFile.read('reality_check_data');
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

  double? page(WidgetTester tester) {
    final pv = find.byType(PageView);
    if (pv.evaluate().isEmpty) return null;
    return tester.widget<PageView>(pv.first).controller?.page;
  }

  testWidgets('потеря фокуса в полёте не возвращает на прежний раздел', (
    tester,
  ) async {
    await boot(tester);
    expect(page(tester)!.round(), 1, reason: 'стартуем на «Привычках»');

    final tasks = Translations.tasksOf(
      tester.element(find.byType(SectionPill).first),
    );
    final label = find
        .descendant(of: find.byType(SectionPill), matching: find.text(tasks))
        .first;
    await tester.tapAt(tester.getCenter(label));
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(sectionCurrentIndex.value, 2, reason: 'выбран раздел «Задачи»');
    expect(page(tester)!, greaterThan(1.0), reason: 'карусель тронулась');
    expect(page(tester)!, lessThan(2.0), reason: 'карусель ещё в пути');

    // Уведомление/шторка/system-диалог посреди переезда.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(
      page(tester)!.round(),
      2,
      reason: 'выбранные «Задачи» не должны откатиться на «Привычки»',
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });
}
