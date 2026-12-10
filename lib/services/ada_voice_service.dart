import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ada_emoji.dart';
import 'prefs.dart';

final _spokenLink = RegExp(r'\[([^\]\n]+)\]\(https?://[^\s)]+\)');
final _bareSpokenLink = RegExp(r'https?://[^\s<>]+');
final _spokenMarkup = RegExp(r'(\*{1,3}|_{1,2}|\x60{1,3})([^\n]+?)\1');
final _spokenStageDirection = RegExp(
  r'[\[(]\s*(?:сме[её]тся|вздыхает|улыбается|с усмешкой|пауза|тихо сме[её]тся|laughs|sighs|chuckles|pause)\s*[\])]',
  caseSensitive: false,
);
final _spokenListMarker = RegExp(
  r'^\s*(?:#{1,6}\s+|[-*•]\s+)',
  multiLine: true,
);
final _spokenSpaces = RegExp(r'\s+');
final _spokenPunctuationSpacing = RegExp(r' +([,.;:!?…])');
final _spokenHasContent = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Make TTS read the words, not the formatting. Input/history stays intact.
@visibleForTesting
String prepareAdaSpokenText(String text) {
  final clean = text
      .replaceAllMapped(_spokenLink, (m) => m[1]!)
      .replaceAllMapped(_bareSpokenLink, (m) {
        final tail = RegExp(r'[,.;:!?…]+$').firstMatch(m[0]!);
        return tail?[0] ?? ' ';
      })
      .replaceAll(_spokenStageDirection, ' ')
      .replaceAll(kAdaEmojiRe, ' ')
      .replaceAll(_spokenListMarker, '')
      .replaceAllMapped(_spokenMarkup, (m) => m[2]!)
      .replaceAll(_spokenSpaces, ' ')
      .replaceAllMapped(_spokenPunctuationSpacing, (m) => m[1]!)
      .trim();
  return _spokenHasContent.hasMatch(clean) ? clean : '';
}

/// События системного распознавания речи и озвучки.
enum AdaSpeechEventType {
  ready,
  speaking,
  partial,
  finalResult,
  end,
  error,
  ttsStarted,
  ttsDone,
  ttsError,
}

class AdaSpeechEvent {
  final AdaSpeechEventType type;
  final String text;
  final int code;

  const AdaSpeechEvent(this.type, {this.text = '', this.code = 0});
}

class AdaLocalVoice {
  const AdaLocalVoice(
    this.id, {
    required this.locale,
    required this.female,
    this.automatic = false,
  });

  final String id;
  final String locale;
  final bool female;
  final bool automatic;
}

/// Голосовой канал Ады: системное распознавание речи и TTS.
///
/// Работает через нативные `SpeechRecognizer` и `TextToSpeech` (Android).
/// На других платформах методы — тихие no-op: у приложения нет веб-сборки,
/// а виджет-тесты не должны трогать платформу.
class AdaVoiceService {
  AdaVoiceService._() {
    _speechChannel.setMethodCallHandler(_onSpeechCall);
    _ttsChannel.setMethodCallHandler(_onTtsCall);
  }

  static final AdaVoiceService instance = AdaVoiceService._();

  static const MethodChannel _speechChannel = MethodChannel(
    'com.wetcorp.agysha/speech',
  );
  static const MethodChannel _ttsChannel = MethodChannel(
    'com.wetcorp.agysha/tts',
  );

  final StreamController<AdaSpeechEvent> _events =
      StreamController<AdaSpeechEvent>.broadcast();

  /// Уровень микрофона 0..1 для пульсации кольца. Обновляется с нативной
  /// стороны не чаще ~12 раз в секунду.
  final ValueNotifier<double> level = ValueNotifier<double>(0);

  Stream<AdaSpeechEvent> get events => _events.stream;

  final _previewErrors = StreamController<void>.broadcast();
  Stream<void> get previewErrors => _previewErrors.stream;

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> available() async {
    if (!supported) return false;
    try {
      return await _speechChannel.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> start({required String languageCode}) async {
    if (!supported) return false;
    try {
      return await _speechChannel.invokeMethod<bool>('start', {
            'language': languageCode,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    if (!supported) return;
    try {
      await _speechChannel.invokeMethod<void>('stop');
    } catch (_) {}
  }

  Future<void> cancel() async {
    if (!supported) return;
    try {
      await _speechChannel.invokeMethod<void>('cancel');
    } catch (_) {}
  }

  Future<void> destroy() async {
    if (!supported) return;
    try {
      await _speechChannel.invokeMethod<void>('destroy');
    } catch (_) {}
  }

  /// Прогревает TTS до первого ответа, чтобы он не терял первые слова.
  Future<void> prepareTts({required String languageCode}) async {
    if (!supported) return;
    try {
      await _ttsChannel.invokeMethod<void>('prepare', {
        'language': languageCode,
      });
    } catch (_) {}
  }

  String _voiceKey(String code) =>
      'ada_local_voice_${code.toLowerCase().split(RegExp(r'[-_]')).first}';

  String? selectedVoice(String languageCode) {
    try {
      return globalPrefs.getString(_voiceKey(languageCode));
    } catch (_) {
      return null;
    }
  }

  Future<void> selectVoice(String languageCode, String? id) async {
    final key = _voiceKey(languageCode);
    if (id == null) {
      await globalPrefs.remove(key);
    } else {
      await globalPrefs.setString(key, id);
    }
  }

  Future<List<AdaLocalVoice>> listLocalVoices(String languageCode) async {
    if (!supported) return const [];
    try {
      final rows = await _ttsChannel
          .invokeListMethod<Object?>('listLocalVoices', {
            'language': languageCode,
          })
          .timeout(const Duration(seconds: 5));
      return [
        for (final row in rows ?? const [])
          if (row is Map && row['id'] is String && row['locale'] is String)
            AdaLocalVoice(
              row['id'] as String,
              locale: row['locale'] as String,
              female: row['female'] == true,
              automatic: row['automatic'] == true,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<bool> previewVoice(String languageCode, String id) async {
    if (!supported) return false;
    try {
      return await _ttsChannel.invokeMethod<bool>('previewVoice', {
            'language': languageCode,
            'voiceId': id,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopVoicePreview() async {
    if (!supported) return;
    try {
      await _ttsChannel.invokeMethod<void>('stopVoicePreview');
    } catch (_) {}
  }

  /// true — текст принят (сразу или после инициализации TTS); false —
  /// синтез недоступен, и звонку нужно вернуться к прослушиванию.
  Future<bool> speak(
    String text, {
    required String languageCode,
    double rate = 0.98,
  }) async {
    if (!supported) return false;
    final spoken = prepareAdaSpokenText(text);
    if (spoken.isEmpty) return false;
    final voiceId = selectedVoice(languageCode);
    try {
      return await _ttsChannel.invokeMethod<bool>('speak', {
            'text': spoken,
            'language': languageCode,
            if (rate != 0.98) 'rate': rate,
            'voiceId': ?voiceId,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopSpeaking({bool gentle = false}) async {
    if (!supported) return;
    try {
      await _ttsChannel.invokeMethod<void>(
        'stopSpeaking',
        gentle ? {'gentle': true} : null,
      );
    } catch (_) {}
  }

  Future<void> _onSpeechCall(MethodCall call) async {
    if (call.method != 'onSpeech') return;
    final args = (call.arguments as Map?)?.cast<Object?, Object?>() ?? const {};
    final type = args['type']?.toString() ?? '';
    final text = args['text']?.toString() ?? '';
    final code = (args['code'] as num?)?.toInt() ?? 0;
    switch (type) {
      case 'ready':
        _events.add(const AdaSpeechEvent(AdaSpeechEventType.ready));
      case 'speaking':
        _events.add(const AdaSpeechEvent(AdaSpeechEventType.speaking));
      case 'partial':
        _events.add(AdaSpeechEvent(AdaSpeechEventType.partial, text: text));
      case 'final':
        _events.add(AdaSpeechEvent(AdaSpeechEventType.finalResult, text: text));
      case 'end':
        _events.add(const AdaSpeechEvent(AdaSpeechEventType.end));
      case 'error':
        _events.add(AdaSpeechEvent(AdaSpeechEventType.error, code: code));
      case 'level':
        level.value = ((args['level'] as num?)?.toDouble() ?? 0).clamp(
          0.0,
          1.0,
        );
    }
  }

  Future<void> _onTtsCall(MethodCall call) async {
    if (call.method == 'onTtsStarted') {
      _events.add(const AdaSpeechEvent(AdaSpeechEventType.ttsStarted));
    } else if (call.method == 'onTtsDone') {
      _events.add(const AdaSpeechEvent(AdaSpeechEventType.ttsDone));
    } else if (call.method == 'onTtsError') {
      _events.add(const AdaSpeechEvent(AdaSpeechEventType.ttsError));
    } else if (call.method == 'onVoicePreviewError') {
      _previewErrors.add(null);
    }
  }

  /// Для виджет-тестов: нативные события приходят метод-каналом, который
  /// тест подменить не может, не потеряв сам обработчик сервиса.
  @visibleForTesting
  Future<void> debugHandleSpeechCall(MethodCall call) => _onSpeechCall(call);

  @visibleForTesting
  Future<void> debugHandleTtsCall(MethodCall call) => _onTtsCall(call);

  @visibleForTesting
  void debugResetLevel() => level.value = 0;
}
