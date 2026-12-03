import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/habit.dart';
import 'package:agysha/screens/habits_screen.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/settings_service.dart';
import 'package:agysha/widgets/section_pill.dart';

/// Прогрев: пока листаешь привычки, полноэкранная стая птиц-декора не должна
/// крутиться вместе со списком — иначе один CustomPaint на весь экран
/// перерисовывается каждый кадр поверх скролла (владелец: «при листании
/// значков жутко стопорится»). Проверяем на НАСТОЯЩЕМ экране: пока палец
/// ведёт список, фаза стаи стоит, после отпускания — снова идёт.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_birds');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async {
            if (call.method == 'getApplicationDocumentsDirectory') {
              return tmpDir.path;
            }
            return null;
          },
        );
    final svc = HabitService();
    await svc.load();
    for (final id in svc.habits.map((Habit h) => h.id).toList()) {
      await svc.remove(id);
    }
    for (var i = 0; i < 24; i++) {
      await svc.add(
        Habit(
          id: 'bird$i',
          name: 'Привычка $i',
          iconCodePoint: 57690,
          activeDays: const [1, 2, 3, 4, 5, 6, 7],
        ),
      );
    }
    // Стая живёт на полосе перфекционизма — включаем режим, иначе декора
    // на экране просто нет.
    await SettingsService.savePerfectionism(true);
    sectionCurrentIndex.value = 1;
  });

  tearDown(() async {
    sectionCurrentIndex.value = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('стая стоит, пока листают список, и идёт после отпускания', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(430, 900) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: Scaffold(body: HabitsScreen())),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final birds = find.byWidgetPredicate(
      (w) =>
          w is CustomPaint &&
          w.painter.runtimeType.toString() == '_BirdFlockPainter',
    );
    expect(birds, findsOneWidget, reason: 'стая птиц не построилась');

    // ignore: avoid_dynamic_calls
    double phase() =>
        (tester.widget<CustomPaint>(birds).painter as dynamic).t as double;

    final t0 = phase();
    await tester.pump(const Duration(milliseconds: 200));
    expect(phase(), isNot(t0), reason: 'стая должна идти в покое');

    final list = find.byType(CustomScrollView);
    final gesture = await tester.startGesture(tester.getCenter(list));
    await gesture.moveBy(const Offset(0, -90));
    await tester.pump(const Duration(milliseconds: 16));

    final frozen = phase();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      phase(),
      frozen,
      reason: 'пока список листают, стая перерисовывалась поверх скролла',
    );

    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    final resumed = phase();
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      phase(),
      isNot(resumed),
      reason: 'после отпускания стая должна снова идти',
    );
  });
}
