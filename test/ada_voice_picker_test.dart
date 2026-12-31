import 'dart:io';

import 'package:agysha/main.dart';
import 'package:agysha/screens/settings_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/ada_voice_service.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'в чате и настройках нет выбора голоса, старый выбор игнорируется',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(411, 891);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      JsonFile.resetForTesting();
      JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 11));
      SharedPreferences.setMockInitialValues({
        'ada_local_voice_ru': 'legacy-other-voice',
      });
      await initPrefs();
      const tts = MethodChannel('com.wetcorp.agysha/tts');
      final calls = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      final temp = Directory.systemTemp.createTempSync('agysha_voice_settings');
      messenger.setMockMethodCallHandler(
        paths,
        (call) async => call.method == 'getApplicationDocumentsDirectory'
            ? temp.path
            : null,
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(paths, null);
        temp.deleteSync(recursive: true);
      });
      messenger.setMockMethodCallHandler(tts, (call) async {
        calls.add(call);
        return call.method == 'speak' ? true : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(tts, null));

      await tester.pumpWidget(const AgyshaApp(initialLanguageCode: 'ru'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 2500));

      final chatContext = navigatorKey.currentState!.overlay!.context;
      showAiGuideChat(chatContext);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('ada_clear_chat')), findsOneWidget);
      expect(find.byIcon(Icons.record_voice_over_outlined), findsNothing);
      navigatorKey.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 600));

      navigatorKey.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      final adaSection = find.text('Ада');
      final settingsScroll = find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.byType(Scrollable),
      );
      for (var i = 0; i < 30 && adaSection.evaluate().isEmpty; i++) {
        final rect = tester.getRect(settingsScroll.first);
        await tester.dragFrom(
          Offset(rect.left + 12, rect.center.dy),
          const Offset(0, -320),
        );
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.ensureVisible(adaSection);
      await tester.pump(const Duration(milliseconds: 250));
      expect(adaSection.hitTestable(), findsOneWidget);
      expect(find.text('Голос Ады'), findsNothing);
      expect(find.text('Звук клавиш'), findsNothing);

      final voice = AdaVoiceService.instance;
      expect(await voice.speak('Привет.', languageCode: 'ru'), isTrue);
      expect(calls.singleWhere((c) => c.method == 'speak').arguments, {
        'language': 'ru',
        'text': 'Привет.',
      });
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    },
  );
}
