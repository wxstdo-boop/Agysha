part of 'ai_guide_service.dart';

/// Holds only finalized sentences. Once a provider has spoken, a network
/// error keeps that prefix instead of playing an unrelated fallback answer.
class _SpokenStreamAttempt {
  _SpokenStreamAttempt(this.reply, this.languageCode, this.address);

  final String? address;

  final AdaLiveReply reply;
  final String languageCode;
  final _closed = Completer<void>();
  final _spoken = <String>[];
  String _pending = '';
  bool _needsFullValidation = false;
  static final _boundary = RegExp(r'[.!?…]+[»”")]*\s+');
  static final _structured = RegExp(
    r'[<>{}\x60\[\]#*_«»“”„"]|(?:https?://|www\.)|'
    r'^\s*(?:thinking|thoughts?|reasoning|analysis|размышления|рассуждения)\s*:',
    caseSensitive: false,
  );
  static final _abbreviation = RegExp(
    r'(?:^|\s)(?:[а-яa-z]|ул|гг|им|напр|рис|см|стр|руб|мин|сек|etc|mr|mrs)\.$',
    caseSensitive: false,
  );

  bool get active => !_closed.isCompleted && !reply.cancelled;
  Future<void> get whenClosed => _closed.future;
  String? get spokenPrefix => _spoken.isEmpty ? null : _spoken.join(' ');

  void add(String delta) {
    if (!active || delta.isEmpty || _needsFullValidation) return;
    _pending += delta;
    // Never speak partial tags, code, sources or purported reasoning; the
    // regular final-answer cleaning still gets the complete provider answer.
    if (_pending.length > 3000 || _structured.hasMatch(_pending)) {
      _needsFullValidation = true;
      return;
    }
    while (_pending.isNotEmpty) {
      RegExpMatch? cut;
      for (final boundary in _boundary.allMatches(_pending)) {
        final piece = AdaCallChannel.withoutStatusFiller(
          _pending.substring(0, boundary.end).trim(),
        );
        if (piece.isEmpty) {
          cut = boundary;
          break;
        }
        if (_abbreviation.hasMatch(piece)) continue;
        if (_spoken.isEmpty && AiGuideService._tooShortAnswer(piece)) continue;
        if (!_emit(piece)) {
          _needsFullValidation = true;
          return;
        }
        cut = boundary;
        break;
      }
      if (cut == null) return;
      _pending = _pending.substring(cut.end);
    }
  }

  bool _emit(String raw) {
    final text = AdaAddress.repairReply(
      AdaCallChannel.ground(
        AdaCallChannel.withoutStatusFiller(AiGuideService._cleanText(raw)),
      ),
      address,
    );
    if (text.isEmpty ||
        AiGuideService._isRefusal(text) ||
        AiGuideService._isNonsense(text) ||
        (languageCode.startsWith('ru') &&
            AiGuideService._isMostlyEnglish(text))) {
      return false;
    }
    if (!reply.emit(text)) return false;
    _spoken.add(text);
    return true;
  }

  void finish(String validatedAnswer) {
    if (!active || _spoken.isEmpty) return;
    if (_needsFullValidation) {
      // Markup later in an otherwise valid reply (e.g. a link) must not
      // swallow the rest of the answer or repeat already audible words.
      final answer = AdaAddress.repairReply(
        AdaCallChannel.ground(validatedAnswer),
        address,
      ).replaceAll(RegExp(r'\s+'), ' ').trim();
      final prefix = spokenPrefix!.replaceAll(RegExp(r'\s+'), ' ');
      if (answer.startsWith('$prefix ')) {
        _emit(answer.substring(prefix.length).trim());
      }
    } else if (_pending.trim().isNotEmpty) {
      _emit(_pending.trim());
    }
  }

  void discardUnheard() {
    if (_spoken.isNotEmpty) return;
    _pending = '';
    _needsFullValidation = false;
  }

  void close() {
    if (!_closed.isCompleted) _closed.complete();
  }
}

Future<({String text, String model})> _askStreamingOpenAiStyle({
  required String url,
  required String model,
  required List<Map<String, dynamic>> messages,
  required String label,
  required int maxTokens,
  required _SpokenStreamAttempt stream,
  Map<String, String> headers = const {},
}) async {
  final client = http.Client();
  // Close on both a local error and the parent provider/turn deadline.
  var closed = false;
  void close() {
    if (closed) return;
    closed = true;
    client.close();
  }

  unawaited(stream.whenClosed.then((_) => close()));
  try {
    Future<http.StreamedResponse> send({required bool streaming}) {
      final request = http.Request('POST', Uri.parse(url))
        ..headers.addAll({
          'Content-Type': 'application/json',
          'Accept': streaming
              ? 'text/event-stream, application/json'
              : 'application/json',
          'User-Agent': 'AgyshaApp/1.6.0',
          ...headers,
        })
        ..body = jsonEncode({
          'model': model,
          'messages': messages,
          'temperature': 0.6,
          'max_tokens': maxTokens,
          'stream': streaming,
        });
      return client.send(request).timeout(const Duration(seconds: 5));
    }

    var response = await send(streaming: true);
    // Preserve this same route if its compatible gateway rejects SSE
    // options outright; never restart an already accepted generation.
    if ({400, 405, 415, 422}.contains(response.statusCode) && stream.active) {
      await response.stream.listen(null).cancel();
      if (stream.active) response = await send(streaming: false);
    }
    if (response.statusCode != 200) {
      throw Exception('$label $model ${response.statusCode}');
    }
    if (!(response.headers['content-type'] ?? '').toLowerCase().contains(
      'text/event-stream',
    )) {
      // A compatible server may ignore stream=true and return plain JSON.
      final body = AiGuideService._asMap(
        jsonDecode(await response.stream.bytesToString()),
      );
      final choices = AiGuideService._asList(body['choices']);
      final message = choices.isEmpty
          ? const <String, dynamic>{}
          : AiGuideService._asMap(
              AiGuideService._asMap(choices.first)['message'],
            );
      final content = message['content'];
      final raw = content is String
          ? content
          : AiGuideService._asList(content)
                .map(
                  (part) =>
                      AiGuideService._asString(
                        AiGuideService._asMap(part)['text'],
                      ) ??
                      '',
                )
                .join();
      final text = AiGuideService._cleanText(raw);
      if (text.isEmpty) throw Exception('$label empty text');
      final used = AiGuideService._asString(body['model']);
      return (text: text, model: used ?? model);
    }
    return await _readOpenAiSpeechStream(
      label == 'Agnes' ? response.stream.timeout(const Duration(seconds: 4)) : response.stream,
      model: model,
      onDelta: stream.add,
    );
  } finally {
    close();
  }
}

Future<({String text, String model})> _readOpenAiSpeechStream(
  Stream<List<int>> body, {
  required String model,
  required void Function(String) onDelta,
}) async {
  final text = StringBuffer();
  var used = model;
  var finished = false;
  await for (final line
      in body.transform(utf8.decoder).transform(const LineSplitter())) {
    if (!line.startsWith('data:')) continue;
    final data = line.substring(5).trim();
    if (data.isEmpty) continue;
    if (data == '[DONE]') {
      finished = true;
      break;
    }
    final event = AiGuideService._asMap(jsonDecode(data));
    if (event['error'] != null) throw StateError('AI stream failed');
    used = AiGuideService._asString(event['model']) ?? used;
    final choices = AiGuideService._asList(event['choices']);
    if (choices.isEmpty) continue;
    final choice = AiGuideService._asMap(choices.first);
    if (choice['finish_reason'] == 'content_filter') {
      throw StateError('AI stream refused');
    }
    final delta = AiGuideService._asMap(choice['delta']);
    if (delta['refusal'] != null) {
      throw StateError('AI stream refused');
    }
    final content = AiGuideService._asString(delta['content']);
    if (content != null && content.isNotEmpty) {
      text.write(content);
      if (text.length > 36000) throw StateError('AI stream too large');
      onDelta(content);
    }
    if (choice['finish_reason'] == 'stop' ||
        choice['finish_reason'] == 'length') {
      finished = true;
      break;
    }
  }
  if (!finished) throw StateError('AI stream disconnected before completion');
  final cleaned = AiGuideService._cleanText(text.toString());
  if (cleaned.isEmpty) throw StateError('AI stream returned empty text');
  return (text: cleaned, model: used);
}

@visibleForTesting
Future<String> readAdaSpeechStreamForTest(
  Stream<List<int>> body,
  void Function(String) onChunk, {
  String? address,
}) async {
  final attempt = _SpokenStreamAttempt(
    AdaLiveReply((chunk) {
      onChunk(chunk);
      return true;
    }),
    'ru',
    address,
  );
  try {
    final reply = await _readOpenAiSpeechStream(
      body,
      model: 'test',
      onDelta: attempt.add,
    );
    attempt.finish(reply.text);
    return reply.text;
  } finally {
    attempt.close();
  }
}
