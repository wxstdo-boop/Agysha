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
  testWidgets('голос выбирается в настройках, а не в чате Ады', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 11));
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    const tts = MethodChannel('com.wetcorp.agysha/tts');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final temp = Directory.systemTemp.createTempSync('agysha_voice_settings');
    messenger.setMockMethodCallHandler(
      paths,
      (call) async =>
          call.method == 'getApplicationDocumentsDirectory' ? temp.path : null,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      temp.deleteSync(recursive: true);
    });
    messenger.setMockMethodCallHandler(tts, (call) async {
      calls.add(call);
      return switch (call.method) {
        'listLocalVoices' => [
          {'id': 'voice-one', 'locale': 'ru-RU', 'female': true},
          {'id': 'voice-two', 'locale': 'ru-RU', 'female': false},
          {'id': 'voice-three', 'locale': 'ru-RU', 'female': false},
          {'id': 'voice-four', 'locale': 'ru-RU', 'female': false},
          {
            'id': 'oem-private-id',
            'locale': 'ru-RU',
            'female': false,
            'automatic': true,
          },
        ],
        'speak' || 'previewVoice' => true,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(tts, null));

    await tester.pumpWidget(const AgyshaApp(initialLanguageCode: 'ru'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 2500));

    final chatContext = navigatorKey.currentState!.overlay!.context;
    showAiGuideChat(chatContext);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byIcon(Icons.delete_sweep_outlined), findsOneWidget);
    expect(find.byIcon(Icons.record_voice_over_outlined), findsNothing);
    navigatorKey.currentState!.pop();
    await tester.pump(const Duration(milliseconds: 600));

    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));
    final voiceAction = find.byKey(const ValueKey('settings_ada_voice'));
    final settingsScroll = find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.byType(Scrollable),
    );
    for (var i = 0; i < 30 && voiceAction.evaluate().isEmpty; i++) {
      final rect = tester.getRect(settingsScroll.first);
      await tester.dragFrom(
        Offset(rect.left + 12, rect.center.dy),
        const Offset(0, -320),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.ensureVisible(voiceAction);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(voiceAction);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('Голос Ады')),
      findsOneWidget,
    );
    expect(find.text('Женский голос 1'), findsOneWidget);
    final automatic = find.byKey(const ValueKey('ada_voice_automatic'));
    expect(
      find.descendant(of: automatic, matching: find.text('Голос 5')),
      findsOneWidget,
    );
    final fifth = find.byKey(const ValueKey('ada_voice_oem-private-id'));
    final voicesScroll = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(fifth, 120, scrollable: voicesScroll);
    await tester.tap(
      find.byKey(const ValueKey('ada_voice_preview_oem-private-id')),
    );
    await tester.pump();
    expect(calls.singleWhere((c) => c.method == 'previewVoice').arguments, {
      'language': 'ru',
      'voiceId': 'oem-private-id',
    });
    expect(AdaVoiceService.instance.selectedVoice('ru'), isNull);
    final callEvents = <AdaSpeechEvent>[];
    final callSub = AdaVoiceService.instance.events.listen(callEvents.add);
    addTearDown(callSub.cancel);
    await AdaVoiceService.instance.debugHandleTtsCall(
      const MethodCall('onVoicePreviewError'),
    );
    await tester.pump();
    final error = find.text('Не удалось воспроизвести пример.');
    await tester.scrollUntilVisible(error, 80, scrollable: voicesScroll);
    expect(error, findsOneWidget);
    expect(callEvents, isEmpty);

    await tester.tap(fifth);
    await tester.pump();
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();

    final voice = AdaVoiceService.instance;
    expect(voice.selectedVoice('ru-RU'), 'oem-private-id');
    expect(voice.selectedVoice('en'), isNull);
    expect(calls.where((c) => c.method == 'stopVoicePreview'), hasLength(1));
    expect(await voice.speak('Привет.', languageCode: 'ru'), isTrue);
    expect(
      calls.singleWhere((c) => c.method == 'speak').arguments['voiceId'],
      'oem-private-id',
    );

    await tester.tap(voiceAction);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Автоматически'));
    await tester.pump();
    expect(voice.selectedVoice('ru'), isNull);
    expect(await voice.speak('Привет.', languageCode: 'ru'), isTrue);
    expect(
      (calls.lastWhere((c) => c.method == 'speak').arguments as Map)
          .containsKey('voiceId'),
      isFalse,
    );
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}
