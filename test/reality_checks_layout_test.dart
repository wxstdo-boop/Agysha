import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/reality_check.dart';
import 'package:agysha/screens/reality_checks_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/reality_check_service.dart';
import 'package:agysha/widgets/animated_strike_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Строка времени проверок не выпирает за карточку.
///
/// Регресс: счётчик «N по расписанию» стоял в `Row` обычным `Text` — такой
/// ребёнок получает НЕОГРАНИЧЕННУЮ ширину и не переносится, поэтому строка
/// («С 09:00» → «До 21:00» + счётчик) требовала 501 px при 339 доступных и
/// уезжала за карточку полосатой плашкой переполнения. Теперь остаток ширины
/// достаётся счётчику через `Expanded`, хвост ужимается многоточием.
void main() {
  late Directory tmpDir;
  const question = 'Длинный вопрос, чтобы проверить, что ты сейчас не спишь';

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 4));
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_rc_layout');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? tmpDir.path
              : null,
        );
    final service = RealityCheckService();
    await service.load();
    for (final check in service.checks.toList()) {
      await service.remove(check.id);
    }
    await service.add(RealityCheck(id: 'layout-long', question: question));
    service.setEnabled(true);
  });

  tearDown(() async {
    RealityCheckService().setEnabled(true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    required double width,
    required Locale locale,
  }) async {
    tester.view.physicalSize = Size(width, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      LocaleProvider(
        locale: locale,
        child: const MaterialApp(home: RealityChecksScreen()),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        tester.takeException(),
        isNull,
        reason: 'переполнения раскладки быть не должно',
      );
    }
  }

  testWidgets('411dp, русский', (tester) async {
    await pumpScreen(tester, width: 411, locale: const Locale('ru'));
    expect(find.byKey(const ValueKey('rc_time_range')), findsOneWidget);
    final titleRect = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is AnimatedStrikeText && w.text == question,
      ),
    );
    final iconRect = tester.getRect(find.byKey(const ValueKey('rc_icon')));
    expect(iconRect.width, 19);
    expect(iconRect.right, lessThan(titleRect.left));
    expect(
      iconRect.center.dy,
      inExclusiveRange(titleRect.top, titleRect.bottom),
    );
  });

  // Уже 411dp не проверяем: `flutter test` рисует шрифтом Ahem, где каждый
  // глиф — квадрат кегля, то есть текст вдвое шире настоящего. На 360dp такой
  // «шрифт» переполняет даже те строки, которые на телефоне помещаются, и
  // тест ловил бы артефакт стенда, а не баг. Настоящая защита от узкого окна
  // и увеличенного системного шрифта — `Expanded`/`Flexible` + многоточие.
}
