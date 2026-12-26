import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Контракт нативной части голосового звонка: разрешение, каналы и
/// системные SpeechRecognizer/TextToSpeech. Виджет-тест Android не монтирует,
/// поэтому проверяем манифест и MainActivity строками.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('манифест разрешает запись звука для звонка', () {
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(manifest.contains('android.permission.RECORD_AUDIO'), isTrue);
  });

  test('MainActivity поднимает каналы речи и TTS', () {
    final activity = read(
      'android/app/src/main/kotlin/com/wetcorp/agysha/MainActivity.kt',
    );
    expect(
      activity.contains('com.wetcorp.agysha/speech'),
      isTrue,
      reason: 'Dart-сервис ждёт именно этот канал',
    );
    expect(activity.contains('com.wetcorp.agysha/tts'), isTrue);
    expect(
      activity.contains('SpeechRecognizer.createSpeechRecognizer'),
      isTrue,
    );
    expect(activity.contains('TextToSpeech(this)'), isTrue);
    expect(activity.contains('onRequestPermissionsResult'), isTrue);
    expect(activity.contains('UtteranceProgressListener'), isTrue);
  });

  test('нативный звонок смягчает только предпочитаемый офлайн-голос', () {
    const native = 'android/app/src/main/kotlin/com/wetcorp/agysha/';
    final activity = read('${native}MainActivity.kt');
    final playback = read('${native}AdaCallPlayback.kt');
    expect(activity.contains('softenVoice = ttsSoftVoiceId != null'), isTrue);
    expect(playback, contains('AdaVoiceTone.soften'));
    expect(playback, contains('generation != waveGeneration'));
    expect(activity, contains('else tryDirectTts(fallback)'));
  });

  test('русский голос берёт лучший женский тембр, а не пятый из списка', () {
    final activity = read(
      'android/app/src/main/kotlin/com/wetcorp/agysha/MainActivity.kt',
    );
    expect(activity.contains('default_ru_voice_v1'), isFalse);
    expect(activity.contains('default_ru_voice_v2'), isFalse);
    expect(activity.contains('default_ru_voice_v3'), isTrue);
    expect(activity.contains('voices.getOrNull(4)'), isFalse);
    expect(activity, contains('voices.firstOrNull { isFeminineVoice(it) }'));
    expect(
      activity,
      contains('ttsSoftVoiceId != voice.name || !isFeminineVoice(voice)'),
    );
    expect(activity, contains('if (locale.language == "ru") return'));
    // Прежний выбор: запомненный голос возвращается как есть, а при первом
    // запуске берётся лучший установленный тембр из отсортированного списка.
    expect(activity.contains('it.name == previousId'), isTrue);
    expect(activity.contains('it == "rud" || it == "ruc"'), isFalse);
    expect(
      activity.contains('engine.setPitch(if (selected) 1.02f else 1.0f)'),
      isTrue,
    );
    // Встроенный голос доступен без скачивания.
    expect(
      activity.contains('isRussianTts(language) && adaVoiceA.downloaded'),
      isFalse,
    );
    // Теперь русскую речь ведёт встроенный TinyVoca F, и prepare() греет
    // его в фоне заранее, чтобы первый ответ не ждал загрузки модели.
    expect(activity, contains("isRussianTts(language) && adaVoiceA.supported"));
    expect(activity.contains('adaVoiceA.prepare()'), isTrue);
    expect(activity.contains('FEMININE_VOICE_NAMES'), isTrue);
  });

  test('голос Ады: тёплая «сладкая» тональная правка без металла', () {
    final neural = read(
      'android/app/src/neuralVoice/kotlin/com/wetcorp/agysha/voice/AdaNeuralTone.kt',
    );
    final tone = read(
      'android/app/src/main/kotlin/com/wetcorp/agysha/AdaVoiceTone.kt',
    );
    expect(neural, contains('FilterType.LOW_SHELF, 210.0, 0.707, 1.2'));
    expect(neural, contains('FilterType.PEAKING, 2600.0, 0.9, 1.0'));
    expect(neural, contains('FilterType.HIGH_SHELF, 6200.0, 0.707, 0.8'));
    expect(tone, contains('sample + low[channel] * 0.12'));
    expect(tone, contains('5600 / rate'));
  });

  test(
    'Android finishes one shared fade before acknowledging interruption',
    () {
      const native = 'android/app/src/main/kotlin/com/wetcorp/agysha/';
      final activity = read('${native}MainActivity.kt');
      final playback = read('${native}AdaCallPlayback.kt');
      expect(playback, contains('shaper.replace('));
      expect(playback, contains('/* join = */ true'));
      expect(
        playback,
        contains('Build.VERSION.SDK_INT >= Build.VERSION_CODES.O'),
      );
      expect(playback, contains('if (interruptCallbacks.size > 1) return'));
      expect(playback, contains('callbacks.forEach { it() }'));
      expect(activity, contains('runCatching { tts?.stop() }'));
    },
  );

  test('Dart-сервис использует те же имена каналов', () {
    final service = read('lib/services/ada_voice_service.dart');
    expect(service.contains("'com.wetcorp.agysha/speech'"), isTrue);
    expect(service.contains("'com.wetcorp.agysha/tts'"), isTrue);
  });
}
