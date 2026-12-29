import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/services/ada_voice_service.dart';

/// Голосовой канал Ады: контракт method-каналов и разбор событий.
/// Нативная часть (SpeechRecognizer/TTS) проверяется отдельно контрактом
/// в `ada_voice_native_test.dart` — виджет-тест Android не монтирует.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const speech = MethodChannel('com.wetcorp.agysha/speech');
  const tts = MethodChannel('com.wetcorp.agysha/tts');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(speech, (call) async {
          calls.add(call);
          if (call.method == 'available' || call.method == 'start') return true;
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(tts, (call) async {
          calls.add(call);
          if (call.method == 'speak') return true;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(speech, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(tts, null);
    debugDefaultTargetPlatformOverride = null;
    AdaVoiceService.instance.debugResetLevel();
  });

  test('Запуск загрузки ещё не открывает звонок', () async {
    var installed = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(tts, (call) async {
          if (call.method == 'downloadKrai') return true;
          if (call.method == 'callToneReady') return installed;
          return null;
        });
    final voice = AdaVoiceService.instance;
    expect(await voice.callToneReady(), isFalse);
    expect(await voice.downloadKrai(), isTrue);
    expect(await voice.callToneReady(), isFalse);
    installed = true;
    expect(await voice.callToneReady(), isTrue);
  });
  test('Русский ответ при другой локали и длинная речь', () async {
    await AdaVoiceService.instance.speak('Привет!', languageCode: 'fr');
    expect(
      calls.singleWhere((c) => c.method == 'speak').arguments['language'],
      'ru',
    );
    const text = 'Один. Два. Три. Четыре. Пять. Шесть. Семь.';
    final chunks = adaSpeechChunks(text).toList();
    expect(chunks.length, greaterThan(1));
    expect(chunks.join(' '), text);
  });

  test('доступность и старт уходят в нативный канал', () async {
    expect(await AdaVoiceService.instance.available(), isTrue);
    expect(await AdaVoiceService.instance.start(languageCode: 'ru'), isTrue);

    expect(calls.map((c) => c.method), containsAll(['available', 'start']));
    final start = calls.firstWhere((c) => c.method == 'start');
    expect(start.arguments, {'language': 'ru'});
  });

  test('стоп, отмена, уничтожение и TTS идут своими каналами', () async {
    await AdaVoiceService.instance.stop();
    await AdaVoiceService.instance.cancel();
    await AdaVoiceService.instance.destroy();
    await AdaVoiceService.instance.prepareTts(languageCode: 'en');
    expect(
      await AdaVoiceService.instance.speak('Привет', languageCode: 'ru'),
      isTrue,
    );
    await AdaVoiceService.instance.stopSpeaking();

    expect(
      calls.map((c) => c.method),
      containsAll([
        'stop',
        'cancel',
        'destroy',
        'prepare',
        'speak',
        'stopSpeaking',
      ]),
    );
    final speak = calls.firstWhere((c) => c.method == 'speak');
    expect(speak.arguments, {'text': 'Привет', 'language': 'ru'});
  });

  test('звонок читает слова, не эмодзи и ремарки', () async {
    expect(
      await AdaVoiceService.instance.speak(
        '**Поняла.** [вздыхает] Ты прав 😊. [Подробнее](https://example.test) '
        'в 07:25 (по Москве).',
        languageCode: 'ru',
      ),
      isTrue,
    );
    final spoken = calls.singleWhere((c) => c.method == 'speak');
    expect(
      spoken.arguments['text'],
      'Поняла. Ты прав. Подробнее в 07:25 (по Москве).',
    );
    calls.clear();
    expect(
      await AdaVoiceService.instance.speak('[пауза] 😊', languageCode: 'ru'),
      isFalse,
    );
    expect(calls, isEmpty);
  });

  test('одна озвучка сохраняет паузы между абзацами и пунктами', () async {
    const raw =
        'Сегодня можно отдохнуть\n'
        'без спешки\n\n'
        '• Сделай чай\n'
        '• ✨\n'
        '• Включи музыку!\n\n'
        'Как тебе такой план?';
    expect(
      await AdaVoiceService.instance.speak(raw, languageCode: 'ru'),
      isTrue,
    );
    final speak = calls.singleWhere((c) => c.method == 'speak');
    expect(
      speak.arguments['text'],
      'Сегодня можно отдохнуть без спешки. Сделай чай. '
      'Включи музыку! Как тебе такой план?',
    );
    expect(calls.where((c) => c.method == 'speak'), hasLength(1));
  });

  test('нативные события превращаются в поток и уровень микрофона', () async {
    final events = <AdaSpeechEvent>[];
    final sub = AdaVoiceService.instance.events.listen(events.add);
    addTearDown(sub.cancel);

    await AdaVoiceService.instance.debugHandleSpeechCall(
      const MethodCall('onSpeech', {'type': 'partial', 'text': 'привет'}),
    );
    await AdaVoiceService.instance.debugHandleSpeechCall(
      const MethodCall('onSpeech', {'type': 'final', 'text': 'привет, Ада'}),
    );
    await AdaVoiceService.instance.debugHandleSpeechCall(
      const MethodCall('onSpeech', {'type': 'error', 'code': 7}),
    );
    await AdaVoiceService.instance.debugHandleSpeechCall(
      const MethodCall('onSpeech', {'type': 'level', 'level': 0.7}),
    );
    await AdaVoiceService.instance.debugHandleTtsCall(
      const MethodCall('onTtsDone'),
    );
    await AdaVoiceService.instance.debugHandleTtsCall(
      const MethodCall('onTtsError'),
    );
    await Future<void>.delayed(Duration.zero);

    expect(events.map((e) => e.type), [
      AdaSpeechEventType.partial,
      AdaSpeechEventType.finalResult,
      AdaSpeechEventType.error,
      AdaSpeechEventType.ttsDone,
      AdaSpeechEventType.ttsError,
    ]);
    expect(events[0].text, 'привет');
    expect(events[1].text, 'привет, Ада');
    expect(events[2].code, 7);
    expect(AdaVoiceService.instance.level.value, 0.7);
  });

  test('на других платформах голосовой канал — тихий no-op', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    calls.clear();
    expect(await AdaVoiceService.instance.available(), isFalse);
    expect(await AdaVoiceService.instance.start(languageCode: 'ru'), isFalse);
    expect(
      await AdaVoiceService.instance.speak('x', languageCode: 'ru'),
      isFalse,
    );
    expect(calls, isEmpty);
  });
}
