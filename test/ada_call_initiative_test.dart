import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/ada_voice_service.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ada_call_overlay.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final scenario in [
    'quiet',
    'userFirst',
    'background',
    'muted',
    'inactive',
  ]) {
    testWidgets('call initiative stays within the call: $scenario', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 350)),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = const Size(1290, 2796);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      for (final name in ['speech', 'tts']) {
        final channel = MethodChannel('com.wetcorp.agysha/$name');
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return ['start', 'speak'].contains(call.method) ? true : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      final voice = AdaVoiceService.instance;
      Future<void> speech(String type, [String text = '']) async {
        await voice.debugHandleSpeechCall(
          MethodCall('onSpeech', {'type': type, 'text': text}),
        );
        await tester.pump();
      }

      Future<void> ttsDone() async {
        await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
        await tester.pump();
      }

      List<String> spoken() => [
        for (final c in calls)
          if (c.method == 'speak') c.arguments['text'] as String,
      ];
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
      await tester.tap(find.byType(AdaCallButton));
      await tester.pump();
      final overlay = tester.widget<AdaCallOverlay>(
        find.byType(AdaCallOverlay),
      );

      // No speech before Android has actually started listening.
      await tester.pump(const Duration(seconds: 2));
      expect(spoken(), isEmpty);
      await speech('ready');
      await speech('continuousReady');

      switch (scenario) {
        case 'quiet':
          await speech('speaking');
          voice.level.value = .17; // room noise without any words
          await tester.pump(const Duration(milliseconds: 1799));
          expect(spoken(), isEmpty);
          await tester.pump(const Duration(milliseconds: 1));
          expect(spoken(), ['Привет! Рада тебя слышать.']);
          await ttsDone();
          await tester.pump(const Duration(seconds: 45));
          expect(spoken(), hasLength(1), reason: 'do not nag an idle caller');
          overlay.onEnd();
          await tester.pumpAndSettle();
          await tester.tap(find.byType(AdaCallButton));
          await tester.pump();
          await speech('ready');
          await speech('continuousReady');
          await tester.pump(const Duration(milliseconds: 1800));
          expect(spoken(), [
            'Привет! Рада тебя слышать.',
            'Привет! Как твой день?',
          ]);
          await ttsDone();
        case 'userFirst':
          await tester.pump(const Duration(milliseconds: 1000));
          voice.level.value = 0.26;
          await tester.pump(const Duration(milliseconds: 850));
          expect(spoken(), isEmpty, reason: 'mic energy comes before words');
          await speech('partial', 'Ты видишь');
          await speech('final', 'Ты видишь мой экран?');
          expect(spoken(), hasLength(1), reason: 'only reply to the user');
          expect(spoken().single, isNot(contains('Рада тебя слышать')));
          voice.level.value = 0;
          await ttsDone();
          await tester.pump(const Duration(milliseconds: 34999));
          expect(spoken(), hasLength(1));
          await tester.pump(const Duration(milliseconds: 1));
          expect(spoken().last, 'Продолжим с того места или сменим тему?');
          await ttsDone();
          await tester.pump(const Duration(seconds: 75));
          expect(spoken(), hasLength(2), reason: 'only one idle check-in');
        case 'background':
          await speech('backgroundReady');
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.pump(const Duration(seconds: 40));
          expect(overlay.state.value.status, AdaCallStatus.listening);
          expect(spoken(), isEmpty, reason: 'no unsolicited background voice');
          for (final state in [
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.pump(const Duration(seconds: 2));
          expect(spoken(), isEmpty, reason: 'no stale greeting on return');
        case 'inactive':
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump(const Duration(seconds: 3));
          expect(spoken(), isEmpty, reason: 'do not speak over a system sheet');
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump(const Duration(milliseconds: 1800));
          expect(spoken(), hasLength(1));
          await tester.pump(const Duration(seconds: 24));
          expect(overlay.state.value.status, AdaCallStatus.thinking);
          await voice.debugHandleTtsCall(const MethodCall('onTtsError'));
          await tester.pump();
          expect(overlay.state.value.status, isNot(AdaCallStatus.error));
          await tester.pump(const Duration(milliseconds: 420));
          expect(spoken(), hasLength(2));
          await voice.debugHandleTtsCall(const MethodCall('onTtsError'));
          await tester.pump();
          expect(overlay.state.value.status, AdaCallStatus.error);
          overlay.onRetry();
          await tester.pump();
          expect(spoken(), hasLength(3));
          expect(spoken().last, spoken().first);
          await ttsDone();
        case 'muted':
          overlay.onMute();
          await tester.pump(const Duration(seconds: 40));
          expect(overlay.state.value.muted, isTrue);
          expect(spoken(), isEmpty);
      }

      overlay.onEnd();
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(AdaCallButton))).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    });
  }
}
