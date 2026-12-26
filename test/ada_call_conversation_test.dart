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
  for (final (mode, expected) in [('system', 'ru'), ('fr', 'fr')]) {
    testWidgets(
      'звонок из чата распознаёт вопрос, озвучивает ответ и слушает снова ($mode)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await initPrefs();
        tester.platformDispatcher.localeTestValue = const Locale('ru', 'RU');
        addTearDown(tester.platformDispatcher.clearLocaleTestValue);
        tester.view.physicalSize = const Size(1290, 2796);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final calls = <MethodCall>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        for (final name in ['speech', 'tts']) {
          final channel = MethodChannel('com.wetcorp.agysha/$name');
          messenger.setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'stopSpeaking' &&
                (call.arguments as Map?)?['gentle'] == true) {
              await Future<void>.delayed(const Duration(milliseconds: 232));
            }
            return ['start', 'speak'].contains(call.method) ? true : null;
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        }
        await tester.pumpWidget(
          LocaleProvider(
            locale: LocaleProvider.resolve(mode),
            child: MaterialApp(
              home: Builder(
                builder: (context) {
                  return Scaffold(
                    body: TextButton(
                      onPressed: () => showAiGuideChat(context),
                      child: const Text('Ада'),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.tap(find.text('Ада'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(AdaCallButton));
        await tester.pump();
        expect(calls.where((c) => c.method == 'start'), hasLength(1));
        expect(
          calls.singleWhere((c) => c.method == 'start').arguments['language'],
          expected,
        );
        final voice = AdaVoiceService.instance;
        const question = 'Ты видишь мой экран?';
        await voice.debugHandleSpeechCall(
          const MethodCall('onSpeech', {
            'type': 'partial',
            'text': 'Ты видишь',
          }),
        );
        await tester.pump();
        final overlay = tester.widget<AdaCallOverlay>(
          find.byType(AdaCallOverlay),
        );
        expect(overlay.state.value.partial, 'Ты видишь');
        await voice.debugHandleSpeechCall(
          const MethodCall('onSpeech', {'type': 'final', 'text': question}),
        );
        for (var i = 0; i < 60 && !calls.any((c) => c.method == 'speak'); i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(overlay.state.value.lastUser, question);
        final answer = overlay.state.value.lastAnswer;
        expect(answer, isNotEmpty);
        expect(
          calls.singleWhere((c) => c.method == 'speak').arguments['text'],
          answer,
        );
        await tester.pump(const Duration(milliseconds: 320));
        await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
        await tester.pump();
        expect(overlay.state.value.resumingMic, isTrue);
        expect(
          find.byKey(const ValueKey('ada_call_status_speaking')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('ada_call_status_connecting')),
          findsNothing,
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(calls.where((c) => c.method == 'start'), hasLength(2));
        await voice.debugHandleSpeechCall(
          const MethodCall('onSpeech', {'type': 'ready'}),
        );
        await tester.pump();
        expect(overlay.state.value.resumingMic, isFalse);
        expect(
          find.byKey(const ValueKey('ada_call_status_listening')),
          findsOneWidget,
        );
        for (final call in calls.where(
          (call) => ['prepare', 'start', 'speak'].contains(call.method),
        )) {
          // Recognition follows the UI. The built-in voice is preheated
          // independently and speaks Russian answers even in a French UI.
          final locale = switch (call.method) {
            'prepare' => 'ru',
            'speak' when RegExp('[А-Яа-яЁё]').hasMatch(answer) => 'ru',
            _ => expected,
          };
          expect(call.arguments['language'], locale, reason: call.method);
        }
        final navigator = Navigator.of(
          tester.element(find.byType(AdaCallOverlay)),
        );
        if (mode == 'fr') {
          await tester.pump(
            adaCallMaximumDuration - const Duration(seconds: 10),
          );
          expect(overlay.state.value.active, isTrue);
          await tester.pump(const Duration(seconds: 10));
          expect(overlay.state.value.active, isFalse);
        } else {
          final callState = overlay.state as ValueNotifier<AdaCallUiState>;
          callState.value = callState.value.copyWith(
            startedAt: DateTime.now().subtract(const Duration(seconds: 10)),
          );
          overlay.onEnd();
        }
        await tester.pumpAndSettle();
        expect(find.text(question), findsNothing);
        expect(find.text(answer), findsNothing);
        expect(find.byKey(const ValueKey('ada_call_feedback_1')), findsWidgets);
        final feedback = find.byKey(const ValueKey('ada_call_feedback_-1'));
        expect(feedback, findsWidgets);
        if (mode == 'system') {
          expect(find.text('Звонок с Адой • 0.10'), findsOneWidget);
          final like = find.byKey(const ValueKey('ada_call_feedback_1')).first;
          await tester.ensureVisible(like);
          final hold = await tester.startGesture(tester.getCenter(like));
          await tester.pump(const Duration(milliseconds: 550));
          expect(find.text('Понравилось'), findsNothing);
          await hold.up();
          await tester.pumpAndSettle();
          expect(find.text('Понравилось'), findsNothing);
          expect(globalPrefs.getInt('ada_call_tone'), 1);
          await tester.ensureVisible(feedback.first);
          await tester.tap(feedback.first);
          await tester.pumpAndSettle();
          expect(globalPrefs.getInt('ada_call_tone'), -1);
          calls.clear();
          await tester.tap(find.byType(AdaCallButton));
          await tester.pump();
          await voice.debugHandleSpeechCall(
            const MethodCall('onSpeech', {'type': 'final', 'text': question}),
          );
          for (
            var i = 0;
            i < 60 && !calls.any((c) => c.method == 'speak');
            i++
          ) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          final spoken = calls.singleWhere((c) => c.method == 'speak');
          expect(spoken.arguments['rate'], 0.91);
          expect(overlay.state.value.status, AdaCallStatus.thinking);
          await voice.debugHandleTtsCall(const MethodCall('onTtsStarted'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 380));
          final interrupt = find.byKey(const ValueKey('ada_call_interrupt'));
          expect(interrupt, findsOneWidget);
          expect(overlay.state.value.status, AdaCallStatus.speaking);
          await tester.ensureVisible(interrupt);
          await tester.pump();
          expect(interrupt.hitTestable(), findsOneWidget);
          await tester.tap(interrupt);
          await tester.pump();
          expect(
            calls.singleWhere((c) => c.method == 'stopSpeaking').arguments,
            {'gentle': true},
          );
          // While native playback is fading, stay in the current turn and
          // keep the microphone closed so it doesn't pick up Ada's own tail.
          await tester.pump(const Duration(milliseconds: 200));
          expect(overlay.state.value.status, AdaCallStatus.speaking);
          expect(calls.where((c) => c.method == 'start'), hasLength(1));
          await tester.pump(const Duration(milliseconds: 35));
          await tester.pump(const Duration(milliseconds: 350));
          expect(calls.where((c) => c.method == 'start'), hasLength(2));
          await voice.debugHandleSpeechCall(
            const MethodCall('onSpeech', {'type': 'ready'}),
          );
          // An old completion must not start a second listener.
          await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
          await tester.pump(const Duration(milliseconds: 400));
          expect(calls.where((c) => c.method == 'start'), hasLength(2));
          final second = tester.widget<AdaCallOverlay>(
            find.byType(AdaCallOverlay),
          );
          final callState = second.state as ValueNotifier<AdaCallUiState>;
          callState.value = callState.value.copyWith(
            startedAt: DateTime.now().subtract(const Duration(seconds: 24)),
          );
          second.onEnd();
          await tester.pumpAndSettle();
          expect(find.text('Звонок с Адой • 0.10'), findsNothing);
          expect(find.text('Звонок с Адой • 0.24'), findsOneWidget);
          expect(feedback, findsOneWidget);
        }
        navigator.pop();
        await tester.pumpAndSettle();
        // showAiGuideChat uses wall time for its post-dismiss tap guard.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 350)),
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 4));
      },
    );
  }
}
