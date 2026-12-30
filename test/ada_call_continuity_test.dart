import 'dart:async';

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
  testWidgets(
    'same Ada call survives app pause, alarm route, PIN and closing Ada',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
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
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        LocaleProvider(
          locale: const Locale('ru'),
          child: MaterialApp(
            navigatorKey: navigator,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showAiGuideChat(context),
                  child: const Text('open Ada'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> openAda() async {
        await tester.tap(find.text('open Ada'));
        await tester.pumpAndSettle();
      }

      int count(String method) => calls.where((c) => c.method == method).length;
      AdaCallOverlay view() =>
          tester.widget<AdaCallOverlay>(find.byType(AdaCallOverlay));

      await openAda();
      await tester.tap(find.byType(AdaCallButton));
      await tester.pump();
      final original = view().state.value.startedAt;
      expect(original, isNotNull);
      expect(count('start'), 1);
      expect(voice.callAudioEngaged.value, isTrue);

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(view().state.value.status, AdaCallStatus.paused);
      expect(view().state.value.active, isTrue);
      expect(view().state.value.startedAt, original);
      expect(voice.callAudioEngaged.value, isFalse);
      expect(count('cancel'), 1);
      await voice.debugHandleSpeechCall(
        const MethodCall('onSpeech', {'type': 'final', 'text': 'Лишняя речь'}),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(count('start'), 1);
      expect(count('speak'), 0);

      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(count('start'), 2);
      expect(view().state.value.startedAt, original);
      expect(voice.callAudioEngaged.value, isTrue);

      final retainedUi = view().state;
      unawaited(
        navigator.currentState!.push<void>(
          MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Alarm')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Alarm'), findsOneWidget);
      expect(retainedUi.value.status, AdaCallStatus.paused);
      expect(retainedUi.value.startedAt, original);
      expect(voice.callAudioEngaged.value, isFalse);
      expect(count('cancel'), 2);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 300));
      expect(count('start'), 3);

      aiLockScreenVisible.value = true;
      await tester.pump();
      expect(view().state.value.status, AdaCallStatus.paused);
      expect(voice.callAudioEngaged.value, isFalse);
      aiLockScreenVisible.value = false;
      await tester.pump(const Duration(milliseconds: 300));
      expect(count('start'), 4);

      view().onMute();
      await tester.pump();
      final cancelledBeforeClosing = count('cancel');
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(aiGuideChatOpen, isFalse);
      expect(voice.callAudioEngaged.value, isFalse);
      expect(count('cancel'), cancelledBeforeClosing + 1);
      expect(count('speak'), 0);
      expect(find.byType(AdaCallOverlay), findsNothing);
      // The product's fast-tap guard uses wall time, not the test clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 350)),
      );

      await openAda();
      expect(view().state.value.active, isTrue);
      expect(view().state.value.startedAt, original);
      expect(view().state.value.status, AdaCallStatus.muted);
      expect(count('start'), 4);
      expect(count('speak'), 0);
      expect(find.byKey(const ValueKey('ada_call_feedback_1')), findsNothing);

      view().onMute();
      await tester.pump(const Duration(milliseconds: 300));
      expect(count('start'), 5);
      final resumed = view();
      resumed.onEnd();
      await tester.pumpAndSettle();
      expect(resumed.state.value.active, isFalse);
      expect(voice.callAudioEngaged.value, isFalse);
      expect(find.byKey(const ValueKey('ada_call_feedback_1')), findsOneWidget);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'confirmed Android background call keeps listening through repeated silence',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = const Size(1290, 2796);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final messenger = tester.binding.defaultBinaryMessenger;
      const tts = MethodChannel('com.wetcorp.agysha/tts');
      messenger.setMockMethodCallHandler(
        tts,
        (call) async => call.method == 'callToneReady' ? true : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(tts, null));

      const speech = MethodChannel('com.wetcorp.agysha/speech');
      final calls = <String>[];
      final callRoutes = <bool>[];
      messenger.setMockMethodCallHandler(speech, (call) async {
        calls.add(call.method);
        if (call.method == 'setCallAudioRouteActive') {
          callRoutes.add(call.arguments['active'] as bool);
        }
        return call.method == 'start' ? true : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(speech, null));
      final voice = AdaVoiceService.instance;
      Future<void> emit(String type, {int? code}) =>
          voice.debugHandleSpeechCall(
            MethodCall('onSpeech', {'type': type, 'code': ?code}),
          );

      await tester.pumpWidget(
        LocaleProvider(
          locale: const Locale('ru'),
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showAiGuideChat(context),
                  child: const Text('open Ada'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 350)),
      );
      await tester.tap(find.text('open Ada'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AdaCallButton));
      await tester.pump();
      await emit('backgroundReady');
      await emit('ready');
      await tester.pump();
      final ui = tester
          .widget<AdaCallOverlay>(find.byType(AdaCallOverlay))
          .state;
      final startedAt = ui.value.startedAt;
      Navigator.of(tester.element(find.byType(AdaCallOverlay))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(voice.callAudioEngaged.value, isTrue);
      expect(ui.value.status, AdaCallStatus.listening);
      await tester.tap(find.byKey(const ValueKey('ada_restore_call')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        tester.widget<AdaCallOverlay>(find.byType(AdaCallOverlay)).state,
        same(ui),
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(ui.value.status, AdaCallStatus.listening);
      expect(callRoutes, [true], reason: 'background preserves the call route');
      expect(calls, containsAllInOrder(['setCallAudioRouteActive', 'start']));
      expect(voice.callAudioEngaged.value, isTrue);
      expect(calls.where((method) => method == 'cancel'), isEmpty);

      for (var i = 0; i < 4; i++) {
        await emit('error', code: i.isEven ? 6 : 7);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(calls.where((method) => method == 'start'), hasLength(i + 1));
        await tester.pump(const Duration(milliseconds: 50));
        expect(calls.where((method) => method == 'start'), hasLength(i + 2));
        await emit('ready');
        await tester.pump();
        expect(ui.value.status, AdaCallStatus.listening);
        expect(ui.value.startedAt, startedAt);
      }

      final starts = calls.where((method) => method == 'start').length;
      await emit('error', code: 10);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(calls.where((method) => method == 'start'), hasLength(starts));
      await tester.pump(const Duration(seconds: 1));
      expect(calls.where((method) => method == 'start'), hasLength(starts + 1));
      await emit('ready');
      await tester.pump();
      expect(ui.value.status, AdaCallStatus.listening);
      await emit('error', code: 3);
      await tester.pump(const Duration(milliseconds: 610));
      expect(ui.value.status, isNot(AdaCallStatus.error));
      await emit('ready');
      await tester.pump();
      expect(ui.value.status, AdaCallStatus.listening);
      await emit('backgroundHangUp');
      await tester.pump();
      expect(ui.value.active, isFalse);
      expect(voice.callAudioEngaged.value, isFalse);
      expect(callRoutes, [true, false], reason: 'hang-up restores media route');
      expect(calls, containsAllInOrder(['endBackgroundCall', 'cancel']));
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    },
  );
}
