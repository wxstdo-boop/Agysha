import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/ada_voice_service.dart';
import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/utils/date_keys.dart';
import 'package:agysha/widgets/ada_call_overlay.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<int> _frame(String content, {String? finish, String? reasoning}) =>
    utf8.encode(
      'data: ${jsonEncode({
        'choices': [
          {
            'delta': {'content': content, 'reasoning_content': ?reasoning},
            'finish_reason': finish,
          },
        ],
      })}\r\n\r\n',
    );

void main() {
  test('Законченную фразу слышно до первого слова следующей', () async {
    final frames = StreamController<List<int>>();
    final first = Completer<String>();
    final reply = readAdaSpeechStreamForTest(frames.stream, (chunk) {
      if (!first.isCompleted) first.complete(chunk);
    });
    frames.add(_frame('Сначала проверь кабель. '));
    expect(
      await first.future.timeout(const Duration(seconds: 2)),
      'Сначала проверь кабель.',
    );
    frames.add(_frame('Затем проверь разъём.', finish: 'stop'));
    await frames.close();
    expect(await reply, 'Сначала проверь кабель. Затем проверь разъём.');
  });

  test(
    'stream reads split UTF-8 but never speaks provider reasoning',
    () async {
      final played = <String>[];
      final bytes = _frame(
        'Сначала проверь кабель. Потом пе',
        reasoning: 'Вот скрытые рассуждения, их не озвучиваем.',
      );
      final output = await readAdaSpeechStreamForTest(
        Stream.fromIterable([
          bytes.sublist(0, 3),
          bytes.sublist(3, 35),
          for (final byte in bytes.skip(35)) [byte],
          _frame('резагрузи компьютер.', finish: 'stop'),
        ]),
        played.add,
      );
      expect(played, [
        'Сначала проверь кабель.',
        'Потом перезагрузи компьютер.',
      ]);
      expect(output, 'Сначала проверь кабель. Потом перезагрузи компьютер.');
    },
  );

  test('inline reasoning is not voiced early, even across chunks', () async {
    final played = <String>[];
    final output = await readAdaSpeechStreamForTest(
      Stream.fromIterable([
        _frame('<thi'),
        _frame('nk>Чужие рассуждения. Еще немного.'),
        _frame('</think>Сначала проверь кабель.', finish: 'stop'),
      ]),
      played.add,
    );
    expect(played, isEmpty);
    expect(output, 'Сначала проверь кабель.');
  });

  final documents = Directory.systemTemp.createTempSync('ada-stream-test-');
  tearDownAll(() => documents.deleteSync(recursive: true));
  for (final scenario in [
    'finish',
    'interrupt',
    'disconnect',
    'background',
    'backgroundService',
  ]) {
    testWidgets('call emits real early audio and can $scenario', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'ada_proactive_day': localDayKey(),
        'ada_track_morning': localDayKey(),
        'ada_track_evening': localDayKey(),
        'ai_cat_Kilo': ['test-model'],
        'ai_cat_at_Kilo': DateTime.now().millisecondsSinceEpoch,
      });
      FlutterSecureStorage.setMockInitialValues({});
      JsonFile.resetForTesting();
      JsonFile.useEncryptionKeyForTesting(List.filled(32, 99));
      await initPrefs();
      AiGuideService.clearCooldownsForTest();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = const Size(1290, 2796);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final messenger = tester.binding.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(paths, (call) async => documents.path);
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
      final calls = <MethodCall>[];
      for (final name in ['speech', 'tts']) {
        final channel = MethodChannel('com.wetcorp.agysha/$name');
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return ['start', 'speak'].contains(call.method) ? true : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }

      final response = StreamController<List<int>>(sync: true);
      final seen = <http.BaseRequest>[];
      final client = MockClient.streaming((request, _) async {
        if (request.url.path.endsWith('/chat/completions')) {
          seen.add(request);
          return http.StreamedResponse(
            response.stream,
            200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'},
          );
        }
        return http.StreamedResponse(const Stream.empty(), 404);
      });

      await http.runWithClient(() async {
        // The global tap guard measures real time, not the widget test clock.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 320)),
        );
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
        await voice.debugHandleSpeechCall(
          const MethodCall('onSpeech', {
            'type': 'final',
            'text': 'Как починить монитор',
          }),
        );
        Future<void> waitFor(bool Function() finished) async {
          for (var i = 0; i < 100 && !finished(); i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump(const Duration(milliseconds: 10));
          }
        }

        await waitFor(() => seen.isNotEmpty);
        expect(
          seen,
          hasLength(1),
          reason:
              'providers: ${AiGuideService.providerTrace.value}; '
              'lastUser: ${overlay.state.value.lastUser}; '
              'status: ${overlay.state.value.status}; '
              'error: ${overlay.state.value.error}; '
              'calls: ${calls.map((c) => c.method).toList()}',
        );

        final request = seen.single as http.Request;
        expect(jsonDecode(request.body)['stream'], isTrue);
        const first = 'Сначала проверь кабель.';
        const second = 'Потом перезагрузи компьютер.';
        response.add(_frame('Слышу тебя чисто, связь ста'));
        response.add(_frame('бильная. $first Потом пе'));
        await tester.pump();
        List<String> spoken() => [
          for (final c in calls)
            if (c.method == 'speak') c.arguments['text'] as String,
        ];
        expect(spoken(), [first], reason: 'response still open');
        await voice.debugHandleTtsCall(const MethodCall('onTtsStarted'));
        await tester.pump();
        expect(overlay.state.value.status, AdaCallStatus.speaking);
        expect(calls.where((c) => c.method == 'start'), hasLength(1));

        if (scenario == 'finish') {
          response.add(_frame('резагрузи компьютер.', finish: 'stop'));
          unawaited(response.close());
          await tester.pump();
          await waitFor(() => calls.any((c) => c.method == 'prefetch'));
          expect(
            calls.firstWhere((c) => c.method == 'prefetch').arguments['text'],
            second,
            reason: 'render the next sentence before the first ends',
          );
          expect(spoken(), [first], reason: 'do not overlap utterances');
          await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
          await waitFor(() => spoken().length == 2);
          expect(
            spoken(),
            [first, second],
            reason:
                'providers: ${AiGuideService.providerTrace.value}; '
                'last answer: ${overlay.state.value.lastAnswer}; '
                'status: ${overlay.state.value.status}; '
                'error: ${overlay.state.value.error}',
          );
          expect(calls.where((c) => c.method == 'start'), hasLength(1));
          await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
          await tester.pump();
        } else if (scenario == 'interrupt') {
          overlay.onInterrupt!();
          await tester.pump();
          response.add(_frame('резагрузи компьютер.', finish: 'stop'));
          unawaited(response.close());
          await tester.pump();
          expect(spoken(), [first], reason: 'late speech after interruption');
          expect(
            calls.where(
              (c) =>
                  c.method == 'stopSpeaking' &&
                  (c.arguments as Map?)?['gentle'] == true,
            ),
            hasLength(1),
          );
        } else if (scenario == 'disconnect') {
          unawaited(response.close());
          await tester.pump();
          await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
          await tester.pump();
          expect(spoken(), [
            first,
          ], reason: 'no fallback repeats audible answer');
          expect(seen, hasLength(1));
        } else {
          final backgroundService = scenario == 'backgroundService';
          if (backgroundService) {
            await voice.debugHandleSpeechCall(
              const MethodCall('onSpeech', {'type': 'backgroundReady'}),
            );
            await tester.pump();
          }
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.pump();
          response.add(_frame('резагрузи компьютер.', finish: 'stop'));
          unawaited(response.close());
          await waitFor(
            () => overlay.state.value.lastAnswer == '$first $second',
          );
          expect(overlay.state.value.lastAnswer, '$first $second');
          expect(spoken(), [first], reason: 'second phrase cannot overlap');
          if (backgroundService) {
            await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
            await tester.pump();
            expect(spoken(), [
              first,
              second,
            ], reason: 'continues in background');
          }
          for (final state in [
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.pump();
          expect(spoken(), [
            first,
            backgroundService ? second : '$first $second',
          ]);
          await voice.debugHandleTtsCall(const MethodCall('onTtsDone'));
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 300));
        expect(calls.where((c) => c.method == 'start'), hasLength(2));
        overlay.onEnd();
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.byType(AdaCallButton))).pop();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 4));
      }, () => client);
    });
  }
}
