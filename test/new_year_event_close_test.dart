import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/new_year_event_banner.dart';

/// Системная кнопка «назад» и свайп-жест должны уходить тем же мягким
/// выходом, что и крестик. Раньше роут снимался сразу, и окно ивента
/// исчезало кадром — без fade/scale. Второе требование — закрытие
/// идемпотентно: повторный «назад», пока карточка гаснет, не зовёт onClose
/// второй раз.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_ny_close');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? tmpDir.path
              : null,
        );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    JsonFile.resetForTesting();
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('системный «назад» уходит мягким выходом, а не кадром', (
    tester,
  ) async {
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NewYearEventBanner(onClose: () => closed++)),
      ),
    );
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(closed, 0, reason: '«назад» не должен закрывать окно одним кадром');

    await tester.pump(const Duration(milliseconds: 600));
    expect(closed, 1, reason: 'после мягкого выхода окно обязано закрыться');
  });

  testWidgets('повторный «назад» не зовёт onClose второй раз', (tester) async {
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NewYearEventBanner(onClose: () => closed++)),
      ),
    );
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 40));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 600));

    expect(
      closed,
      1,
      reason: 'двойное закрытие не должно звать onClose дважды',
    );
    expect(tester.takeException(), isNull);
  });
}
