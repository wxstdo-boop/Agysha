import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ada_emoji.dart';

final _spokenLink = RegExp(r'\[([^\]\n]+)\]\(https?://[^\s)]+\)');
final _bareSpokenLink = RegExp(r'https?://[^\s<>]+');
final _spokenMarkup = RegExp(r'(\*{1,3}|_{1,2}|\x60{1,3})([^\n]+?)\1');
final _spokenStageDirection = RegExp(
  r'[\[(]\s*(?:сме[её]тся|вздыхает|улыбается|с усмешкой|пауза|тихо сме[её]тся|laughs|sighs|chuckles|pause)\s*[\])]',
  caseSensitive: false,
);
final _spokenListMarker = RegExp(
  r'^[ \t]*(?:#{1,6}[ \t]+|[-*•][ \t]+)',
  multiLine: true,
);
final _spokenBeatBoundary = RegExp(
  r'\r?\n(?:[ \t]*\r?\n+|(?=[ \t]*(?:#{1,6}|[-*•]|[0-9]{1,2}[.)])[ \t]+))',
);
final _spokenSpaces = RegExp(r'\s+');
final _spokenPunctuationSpacing = RegExp(r' +([,.;:!?…])');
final _spokenEndPunctuation = RegExp(r'[,.;:!?…][»”")\]]*$');
final _spokenHasContent = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Read the words, not formatting. Preserve deliberate pauses between
/// paragraphs/list items in one TTS turn, without scheduling extra utterances.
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
      .replaceAllMapped(_spokenMarkup, (m) => m[2]!);
  final beats = clean
      .split(_spokenBeatBoundary)
      .map(
        (beat) => beat
            .replaceAll(_spokenListMarker, '')
            .replaceAll(_spokenSpaces, ' ')
            .replaceAllMapped(_spokenPunctuationSpacing, (m) => m[1]!)
            .trim(),
      )
      .where(_spokenHasContent.hasMatch)
      .toList();
  if (beats.isEmpty) return '';
  final spoken = StringBuffer(beats.first);
  for (var i = 1; i < beats.length; i++) {
    // A soft line wrap is not a beat. Punctuation already present reflects
    // intent and must not be duplicated (even before a closing quote).
    spoken.write(_spokenEndPunctuation.hasMatch(beats[i - 1]) ? ' ' : '. ');
    spoken.write(beats[i]);
  }
  return spoken.toString();
}

/// Bound non-streaming answers too: the local synthesizer accepts at most
/// six sentences. Preserve short replies and avoid splitting decimal numbers.
Iterable<String> adaSpeechChunks(String text) sync* {
  // Bound the first render and interruption latency on mobile CPUs. Prefer
  // clause boundaries; never split a word, including a decimal or URL.
  final sentences = text.split(RegExp(r'(?<=[.!?…])\s+(?=[А-ЯЁA-Z])'));
  if (sentences.length <= 5 && text.length <= 95) {
    yield text;
    return;
  }
  for (final sentence in sentences) {
    var rest = sentence.trim();
    while (rest.length > 65) {
      var at = rest.lastIndexOf(RegExp(r'(?<=[,;:])\s'), 60);
      if (at < 22) at = rest.lastIndexOf(' ', 56);
      if (at < 1) at = rest.indexOf(' ', 57);
      if (at < 1) break;
      yield rest.substring(0, at);
      rest = rest.substring(at).trimLeft();
    }
    if (rest.isNotEmpty) yield rest;
  }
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
  backgroundReady,
  backgroundLost,
  backgroundHangUp,
  continuousCaptureReady,
  continuousReady,
  continuousLost,
  bargeStarted,
  bargeFinal,
}

class AdaSpeechEvent {
  final AdaSpeechEventType type;
  final String text;
  final int code;

  const AdaSpeechEvent(this.type, {this.text = '', this.code = 0});
}

enum AdaLocalVoicePack { unavailable, available, installed }

/// Голосовой канал Ады: системное распознавание речи и озвучка.
///
/// На Android русский ответ говорит скачанной Ксенией и не падает
/// в системный голос. Пока Ксения не скачана, звонок не стартует.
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

  /// Call audio is active while Ada is visible or Android grants background mic access.
  final ValueNotifier<bool> callAudioEngaged = ValueNotifier<bool>(false);

  Stream<AdaSpeechEvent> get events => _events.stream;

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<AdaLocalVoicePack> voicePackStatus() async {
    if (!supported) return AdaLocalVoicePack.unavailable;
    try {
      return switch (await _ttsChannel.invokeMethod<String>(
        'voiceAPackStatus',
      )) {
        'available' => AdaLocalVoicePack.available,
        'installed' => AdaLocalVoicePack.installed,
        _ => AdaLocalVoicePack.unavailable,
      };
    } catch (_) {
      return AdaLocalVoicePack.unavailable;
    }
  }

  Future<bool> downloadKrai() => _changeVoicePack('downloadKrai');

  // Older hosts and the system-only flavor have no downloadable voice.
  Future<bool> callToneReady() async {
    if (!supported) return true;
    try {
      return await _ttsChannel.invokeMethod<bool>('callToneReady') ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> get hasLocalTone => _changeVoicePack('hasLocalTone');

  Future<bool> setLocalTone(String? path) async {
    if (!supported) return false;
    try {
      return await _ttsChannel.invokeMethod<bool>('localTone', {
            'path': path,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Called only from the explicit Settings download button.
  Future<bool> installVoicePack() => _changeVoicePack('installVoiceAPack');
  Future<bool> removeVoicePack() => _changeVoicePack('removeVoiceAPack');

  Future<bool> _changeVoicePack(String method) async {
    if (!supported) return false;
    try {
      return await _ttsChannel.invokeMethod<bool>(method) ?? false;
    } catch (_) {
      return false;
    }
  }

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

  Future<void> setReplyPlayback(bool active, {String text = ''}) async {
    if (!supported) return;
    try {
      await _speechChannel.invokeMethod<void>('setReplyPlayback', {
        'active': active,
        if (text.isNotEmpty) 'text': prepareAdaSpokenText(text),
      });
    } catch (_) {}
  }

  int _routeGeneration = 0;
  Future<void>? _musicQuiet;
  Future<void> callRouteReady = Future<void>.value();

  // MusicService registers its pause synchronously from the engagement
  // listener. Switching Android modes sooner can cut the fade short.
  void waitForMusicPause(Future<void> quiet) => _musicQuiet = quiet;

  Future<void> setCallAudioEngaged(bool active) async {
    if (callAudioEngaged.value == active) return callRouteReady;
    final generation = ++_routeGeneration;
    final ready = Completer<void>();
    callRouteReady = ready.future;
    _musicQuiet = null;
    callAudioEngaged.value = active;
    try {
      final quiet = _musicQuiet;
      if (active && quiet != null) {
        await quiet.timeout(
          const Duration(milliseconds: 1250),
          onTimeout: () {},
        );
      }
      if (!supported || generation != _routeGeneration) return;
      await _speechChannel
          .invokeMethod<void>('setCallAudioRouteActive', {'active': active})
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // Preserve listening on devices without the route bridge.
    } finally {
      ready.complete();
    }
  }

  Future<void> endBackgroundCall() async {
    if (!supported) return;
    try {
      await _speechChannel.invokeMethod<void>('endBackgroundCall');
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
  Future<void> prefetch(String text, double rate) async {
    if (!supported) return;
    final spoken = prepareAdaSpokenText(text);
    if (!RegExp('[А-Яа-яЁё]').hasMatch(spoken)) return;
    try {
      await _ttsChannel.invokeMethod<void>('prefetch', {'text': spoken, 'rate': rate});
    } catch (_) {
      // Older voice modules can still synthesize on demand.
    }
  }

  Future<bool> speak(
    String text, {
    required String languageCode,
    double rate = 0.98,
  }) async {
    if (!supported) return false;
    final spoken = prepareAdaSpokenText(text);
    if (spoken.isEmpty) return false;
    try {
      return await _ttsChannel.invokeMethod<bool>('speak', {
            'text': spoken,
            // The input locale belongs to speech recognition. Russian answers
            // always use the bundled speaker, including in an English UI.
            'language': RegExp('[А-Яа-яЁё]').hasMatch(spoken)
                ? 'ru'
                : languageCode,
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
      case 'backgroundReady':
        _events.add(const AdaSpeechEvent(AdaSpeechEventType.backgroundReady));
      case 'backgroundLost':
        _events.add(const AdaSpeechEvent(AdaSpeechEventType.backgroundLost));
      case 'backgroundHangUp':
        _events.add(const AdaSpeechEvent(AdaSpeechEventType.backgroundHangUp));
      case 'continuousCaptureReady':
        _events.add(
          const AdaSpeechEvent(AdaSpeechEventType.continuousCaptureReady),
        );
      case 'continuousReady':
        _events.add(const AdaSpeechEvent(AdaSpeechEventType.continuousReady));
      case 'continuousLost':
        _events.add(const AdaSpeechEvent(AdaSpeechEventType.continuousLost));
      case 'bargeStarted':
        _events.add(const AdaSpeechEvent(AdaSpeechEventType.bargeStarted));
      case 'bargeFinal':
        _events.add(AdaSpeechEvent(AdaSpeechEventType.bargeFinal, text: text));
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
