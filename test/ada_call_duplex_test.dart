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
    'voice',
    'voiceBackground',
    'voiceStop',
    'voiceBeforePlayback',
    'greetingBeforeFirstSegment',
    'mute',
    'fallback',
  ]) {
    testWidgets('confirmed Android continuous capture: $scenario', (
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
          if (call.method == 'stopSpeaking' &&
              (call.arguments as Map?)?['gentle'] == true) {
            await Future<void>.delayed(const Duration(milliseconds: 152));
          }
          return ['start', 'speak'].contains(call.method) ? true : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }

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

      final voice = AdaVoiceService.instance;
      final overlay = tester.widget<AdaCallOverlay>(
        find.byType(AdaCallOverlay),
      );
      int count(String method) => calls.where((c) => c.method == method).length;
      Future<void> speech(String type, [String text = '']) async {
        await voice.debugHandleSpeechCall(
          MethodCall('onSpeech', {'type': type, 'text': text}),
        );
        await tester.pump();
      }

      final greeting = scenario == 'greetingBeforeFirstSegment';
      if (greeting) await speech('continuousCaptureReady');
      await speech('ready');
      if (greeting) {
        // The OEM says its microphone is ready before the first segmented
        // result. Playing the first greeting must not cancel that recorder.
        await tester.pump(const Duration(milliseconds: 1850));
        await tester.pump();
      } else {
        if (scenario != 'fallback') await speech('continuousReady');
        if (scenario == 'fallback') {
          await speech('partial', 'Ты видишь мой экран?');
          await tester.pump(const Duration(milliseconds: 900));
          await speech('partial', 'Ты видишь мой экран?');
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pump();
        } else {
          await speech('final', 'Ты видишь мой экран?');
        }
      }
      expect(count('speak'), 1);
      expect(count('start'), 1);
      final beforePlayback = scenario == 'voiceBeforePlayback';
      if (!beforePlayback) {
        await voice.debugHandleTtsCall(const MethodCall('onTtsStarted'));
        await tester.pump();
      }
      expect(
        overlay.state.value.status,
        beforePlayback ? AdaCallStatus.thinking : AdaCallStatus.speaking,
      );
      final playbackState = calls.where((c) => c.method == 'setReplyPlayback');

      if (greeting) {
        expect(count('cancel'), 0);
        expect(playbackState.single.arguments['active'], true);
        await speech('bargeStarted');
        expect(count('stopSpeaking'), 0, reason: 'segmentation still unproven');
        await speech('continuousReady');
        await speech('bargeStarted');
        await speech('bargeFinal', 'Ты меня слышишь?');
        expect(count('stopSpeaking'), 1);
        await tester.pump(const Duration(milliseconds: 160));
        expect(count('speak'), 2);
        expect(overlay.state.value.lastUser, 'Ты меня слышишь?');
        await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(count('start'), 1, reason: 'first greeting keeps the recorder');
        expect(overlay.state.value.status, AdaCallStatus.listening);
      } else if (scenario.startsWith('voice')) {
        final inBackground = scenario == 'voiceBackground';
        if (inBackground) {
          await speech('backgroundReady');
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.pump();
          expect(overlay.state.value.status, AdaCallStatus.speaking);
          expect(count('cancel'), 0);
        }
        expect(playbackState.single.arguments['active'], true);
        await speech('bargeStarted');
        final stopOnly = scenario == 'voiceStop';
        await speech('bargeFinal', stopOnly ? '' : 'Ты меня слышишь?');
        expect(count('stopSpeaking'), 1);
        expect(
          count('speak'),
          1,
          reason: 'wait for gentle fade, not recognition',
        );
        await tester.pump(const Duration(milliseconds: 160));
        if (stopOnly) {
          expect(count('speak'), 1, reason: 'exact stop is not a new prompt');
          expect(overlay.state.value.status, AdaCallStatus.listening);
        } else {
          expect(count('speak'), 2);
          expect(overlay.state.value.lastUser, 'Ты меня слышишь?');
          await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
        }
        await tester.pump(const Duration(milliseconds: 400));
        expect(count('start'), 1, reason: 'never restart a live recorder');
        expect(playbackState.last.arguments['active'], false);
        expect(overlay.state.value.status, AdaCallStatus.listening);
        if (inBackground) {
          for (final state in [
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.pump();
          expect(count('start'), 1);
        }
      } else if (scenario == 'mute') {
        overlay.onMute();
        await tester.pump();
        expect(
          count('cancel'),
          1,
          reason: 'mute immediately closes continuous capture',
        );
        await speech('bargeStarted');
        await speech('bargeFinal', 'Ты меня слышишь?');
        expect(count('stopSpeaking'), 0);
        expect(count('speak'), 1);
        await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(count('start'), 1);
        expect(overlay.state.value.status, AdaCallStatus.muted);
      } else {
        expect(playbackState, isEmpty);
        await speech('continuousLost');
        await speech('bargeStarted');
        await speech('bargeFinal', 'Ты меня слышишь?');
        expect(count('stopSpeaking'), 0);
        expect(count('speak'), 1);
        await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(count('start'), 2, reason: 'only legacy mode restarts');
      }

      final navigator = Navigator.of(
        tester.element(find.byType(AdaCallOverlay)),
      );
      overlay.onEnd();
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    });
  }
}
