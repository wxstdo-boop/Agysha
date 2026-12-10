import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/ada_voice_service.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('локальный голос можно прослушать и выбрать только для языка', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(300, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    const tts = MethodChannel('com.wetcorp.agysha/tts');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(tts, (call) async {
      calls.add(call);
      return switch (call.method) {
        'listLocalVoices' => [
          {'id': 'voice-one', 'locale': 'ru-RU', 'female': true},
          {'id': 'voice-two', 'locale': 'ru-RU', 'female': false},
          {'id': 'voice-three', 'locale': 'ru-RU', 'female': false},
          {'id': 'voice-four', 'locale': 'ru-RU', 'female': false},
          {'id': 'oem-private-id', 'locale': 'ru-RU', 'female': false},
        ],
        'speak' || 'previewVoice' => true,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(tts, null));

    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showAiGuideChat(context),
                child: const Text('Открыть Аду'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть Аду'));
    await tester.pumpAndSettle();
    final voiceAction = find.byIcon(Icons.record_voice_over_outlined);
    await tester.tap(voiceAction);
    await tester.pumpAndSettle();
    expect(find.text('Голос Ады'), findsOneWidget);
    expect(find.text('Женский голос 1'), findsOneWidget);
    final fifth = find.text('Голос 5');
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
  });
}
