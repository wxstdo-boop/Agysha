import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/reality_check_service.dart';
import 'package:agysha/services/sounds.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/widgets/section_pill.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Отдача и звук таблетки разделов.
///
/// Две жалобы владельца, обе воспроизводятся здесь:
///  * красная плашка под пальцем иногда оставалась залитой НАВСЕГДА, если
///    тап приходился на доводку карусели (отпускание заставало анимацию
///    подложки на нуле, `reverse()` пропускался по проверке `value > 0`, а
///    набиравший ход прямой ход доезжал до единицы);
///  * тап по разделу не давал системного клика — таблетка была единственным
///    немым подтверждением при включённых звуках.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 5));
    SharedPreferences.setMockInitialValues(<String, Object>{
      'welcome_dismissed': true,
      'popup_warning_shown': true,
      'last_home_tab': 0,
    });
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_pill_press');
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
    await RealityCheckService().load();
    RealityCheckService().setEnabled(true);
  });

  tearDown(() async {
    Sounds.enabled = false;
    RealityCheckService().setEnabled(true);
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

  Future<void> mountHome(WidgetTester tester) async {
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

  Offset cellCenter(WidgetTester tester, String label) => tester.getCenter(
    find
        .descendant(of: find.byType(SectionPill), matching: find.text(label))
        .first,
  );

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

  Future<void> tapCell(WidgetTester tester, String label) async {
    final gesture = await tester.startGesture(cellCenter(tester, label));
    await tester.pump(const Duration(milliseconds: 40));
    await gesture.up();
  }

  /// Перехват системных звуков. SystemSound идёт по flutter/platform
  /// JSON-кодеком, поэтому перехват только бинарный:
  /// setMockMethodCallHandler портит сообщение (FormatException).
  List<String> captureSystemSounds() {
    final played = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(SystemChannels.platform.name, (message) async {
          final call = SystemChannels.platform.codec.decodeMethodCall(message);
          if (call.method == 'SystemSound.play') {
            played.add(call.arguments.toString());
          }
          return SystemChannels.platform.codec.encodeSuccessEnvelope(null);
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler(SystemChannels.platform.name, null),
    );
    return played;
  }

  testWidgets('тап во время доводки карусели не оставляет плашку залитой', (
    tester,
  ) async {
    await mountHome(tester);
    await tapCell(tester, 'Задачи');
    await tester.pump(const Duration(milliseconds: 90));
    await tapCell(tester, 'Будильники');
    await tester.pump(const Duration(milliseconds: 90));
    await tapCell(tester, 'Привычки');

    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      tintAlpha(tester),
      lessThan(0.005),
      reason: 'подложка отдачи гаснет вместе с отпусканием, а не висит',
    );
  });

  testWidgets('серия быстрых тапов не оставляет плашку залитой', (
    tester,
  ) async {
    await mountHome(tester);
    for (var round = 0; round < 5; round++) {
      for (final label in ['Привычки', 'Задачи', 'Будильники']) {
        await tapCell(tester, label);
        await tester.pump(const Duration(milliseconds: 60));
      }
    }
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tintAlpha(tester), lessThan(0.005));
  });

  testWidgets('тап по разделу даёт ровно один клик при включённых звуках', (
    tester,
  ) async {
    Sounds.enabled = true;
    final played = captureSystemSounds();

    await mountHome(tester);
    await tapCell(tester, 'Привычки');
    await tester.pump(const Duration(milliseconds: 300));

    expect(played, hasLength(1), reason: 'клик не должен двоиться');
    expect(played.first, contains('click'));
  });

  testWidgets('при выключенных звуках таблетка молчит', (tester) async {
    Sounds.enabled = false;
    final played = captureSystemSounds();

    await mountHome(tester);
    await tapCell(tester, 'Привычки');
    await tester.pump(const Duration(milliseconds: 300));

    expect(played, isEmpty);
  });
}
