import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

  /// true — текст принят (сразу или после инициализации TTS); false —
  /// синтез недоступен, и звонку нужно вернуться к прослушиванию.
  Future<bool> speak(
    String text, {
    required String languageCode,
    double rate = 0.98,
  }) async {
    if (!supported || text.trim().isEmpty) return false;
    try {
      return await _ttsChannel.invokeMethod<bool>('speak', {
            'text': text,
            'language': languageCode,
            if (rate != 0.98) 'rate': rate,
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
