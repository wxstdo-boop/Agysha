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
