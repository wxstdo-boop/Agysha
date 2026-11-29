import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/widgets/animated_fab_row.dart';
import 'package:agysha/widgets/section_pill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Таблетка разделов не должна пропадать при старте.
///
/// Флаг видимости и карты офсетов — общие статические: после прошлой
/// прокрутки они могли остаться «спрятанными», а событие, которое вернуло бы
/// таблетку, не приходило вовсе — она появлялась только после первого
/// ручного скролла. Теперь новый Home сбрасывает их, а раздел, стоящий в
/// начале списка, сам возвращает таблетку.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    SharedPreferences.setMockInitialValues(<String, Object>{
      'welcome_dismissed': true,
      'popup_warning_shown': true,
      'last_home_tab': 1,
    });
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_pill_start');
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
    sectionPillVisible.value = true;
    sectionOffsetByPage.clear();
    sectionPillSnapByPage.clear();
    sectionScrollOffset.value = 0;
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
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('после «спрятанной» прокрутки таблетка снова видна на старте', (
    tester,
  ) async {
    // Состояние, оставшееся от прошлого инстанса Home: таблетка была
    // спрятана заметной прокруткой раздела.
    sectionPillVisible.value = false;
    sectionOffsetByPage[1] = 180;
    sectionScrollOffset.value = 180;

    await boot(tester);

    expect(
      sectionPillVisible.value,
      isTrue,
      reason: 'новый Home стартует с показанной таблеткой',
    );
    final opacities = tester
        .widgetList<Opacity>(
          find.descendant(
            of: find.byType(SectionPillHost),
            matching: find.byType(Opacity),
          ),
        )
        .map((w) => w.opacity)
        .toList();
    expect(opacities, isNotEmpty, reason: 'таблетка должна быть в дереве');
    expect(
      opacities.first,
      greaterThan(0.9),
      reason: 'таблетка не должна стоять невидимой до ручного скролла',
    );
    expect(
      sectionScrollOffset.value,
      lessThanOrEqualTo(kSectionPillShowOffset),
      reason: 'высота таблетки стартует раскрытой, а не со старого офсета',
    );
  });

  testWidgets('неактивная вкладка не прячет таблетку активной', (tester) async {
    await boot(tester);
    expect(sectionPillVisible.value, isTrue);

    // Чужой раздел сообщает «я прокручен» — таблетка активного раздела
    // обязана остаться на месте.
    reportSectionPillOffset(2, 240);
    await tester.pump(const Duration(milliseconds: 16));
    expect(sectionPillVisible.value, isTrue);

    // А активный раздел, вернувшийся к началу списка, возвращает её сам.
    sectionPillVisible.value = false;
    reportSectionPillOffset(sectionCurrentIndex.value, 0);
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      sectionPillVisible.value,
      isTrue,
      reason: 'позиция «в начале списка» возвращает таблетку без скролла',
    );
  });
}
