// Провайдеры LLM: Agnes, Poolside, Kilo, BlockRun, Pollinations, AI Horde.

part of 'ai_guide_service.dart';

String _conversationSystemPrompt(
  String languageCode, {
  required bool spokenReply,
  required String? address,
}) =>
    '${AiGuideService._systemPrompt(languageCode, withContext: true, spokenReply: spokenReply, address: address)}'
    '\n${AdaConversationContext.memoryGuidance}';

List<Map<String, dynamic>> _providerMessages(
  String userText,
  List<AiMessage> history,
  String languageCode, {
  required bool spokenReply,
  required String? address,
}) => [
  {
    'role': 'system',
    'content': _conversationSystemPrompt(
      languageCode,
      spokenReply: spokenReply,
      address: address,
    ),
  },
  for (final m in AiGuideService._trimContext(history))
    {'role': m.isUser ? 'user' : 'assistant', 'content': m.text},
  {'role': 'user', 'content': userText},
];

@visibleForTesting
List<Map<String, dynamic>> providerMessagesForTest(
  String userText,
  List<AiMessage> history, {
  required bool spokenReply,
}) => _providerMessages(
  userText,
  history,
  'ru',
  spokenReply: spokenReply,
  address: AiGuideService._readAddressPreference(),
);

// ---- Agnes AI (нужен свой ключ) ----
const _agnesUrl = 'https://apihub.agnes-ai.com/v1/chat/completions';

List<String> _orderedAgnesModels(String apiKey) {
  final ordered = AiModelHealth.order(
    'Agnes',
    AiModelCatalog.load(
      'Agnes',
      // Prefer Pro even before the first successful catalogue refresh.
      fallback: const [
        'agnes-3.0-pro',
        'agnes-2.5-pro',
        'agnes-3.0-flash',
        'agnes-2.5-flash',
      ],
      fetch: () => AiModelCatalog.agnes(apiKey),
    ),
    preferQuality: true,
  );
  final flash = ordered.where((model) => model.endsWith('-flash'));
  final pro = ordered.where((model) => model.endsWith('-pro'));
  return [...pro.take(1), ...flash.take(1), ...pro.skip(1), ...flash.skip(1)]
      .take(4)
      .toList();
}

Future<String> _sendAgnes(
  String userText,
  List<AiMessage> history,
  String apiKey,
  String languageCode, {
  required bool spokenReply,
  required Duration timeout,
  required String? address,
  _SpokenStreamAttempt? stream,
}) async {
  final messages = _providerMessages(
    userText,
    history,
    languageCode,
    spokenReply: spokenReply,
    address: address,
  );
  Object? lastError;
  final watch = Stopwatch()..start();
  final agnesModels = _orderedAgnesModels(apiKey);
  for (final model in agnesModels) {
    if (stream?.active == false || timeout - watch.elapsed < const Duration(seconds: 1)) break;
    try {
      if (stream != null && model == agnesModels.first) {
        try {
          final answer = await _askStreamingOpenAiStyle(
            url: _agnesUrl,
            model: model,
            messages: messages,
            label: 'Agnes',
            maxTokens: 6000,
            stream: stream,
            headers: {'Authorization': 'Bearer $apiKey'},
          );
          if (AiGuideService._isRefusal(answer.text)) {
            throw Exception('Agnes refusal');
          }
          AiModelHealth.noteOk('Agnes', model);
          AiGuideService._noteModelWith('Agnes', answer.model);
          return answer.text;
        } catch (e) {
          // Поток у Agnes часто обрывается на первом байте. Если фраза
          // ещё не прозвучала — тот же ключ и модель, но обычным ответом.
          if (stream.spokenPrefix != null) rethrow;
          stream.discardUnheard();
          lastError = e;
        }
      }
      final left = timeout - watch.elapsed;
      if (stream?.active == false || left < const Duration(seconds: 1)) break;
      final reserve = model == agnesModels.first && agnesModels.length > 1
          ? const Duration(seconds: 4) : Duration.zero;
      final budget = left - reserve;
      if (budget <= Duration.zero) continue;
      final limit = model.endsWith('-pro') ? const Duration(seconds: 11) : const Duration(seconds: 5);
      final client = http.Client();
      final http.Response resp;
      try {
        resp = await client
          .post(
            Uri.parse(_agnesUrl),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode({
              'model': model,
              'messages': messages,
              'max_tokens': 6000,
              'stream': false,
            }),
          )
          .timeout(budget < limit ? budget : limit);
      } finally {
        client.close();
      }
      if (stream?.active == false) break;
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        lastError = Exception('Agnes ${resp.statusCode}');
        break;
      }
      if (resp.statusCode != 200) {
        // Тело ответа обычно объясняет причину (401 — ключ, 429 — лимит),
        // поэтому кладём короткий фрагмент в ошибку: он виден в трассе.
        if (resp.statusCode == 404 ||
            resp.statusCode == 429 ||
            resp.statusCode >= 500) {
          AiModelHealth.noteFail('Agnes', model);
        }
        final snippet = AiGuideService._shortBody(resp.body);
        lastError = Exception(
          'Agnes $model ${resp.statusCode}'
          '${snippet.isEmpty ? '' : ': $snippet'}',
        );
        continue;
      }
      final decoded = jsonDecode(resp.body);
      final body = AiGuideService._asMap(decoded);
      final choices = AiGuideService._asList(body['choices']);
      if (choices.isEmpty) {
        lastError = Exception('Agnes empty response');
        continue;
      }
      final message = AiGuideService._asMap(
        AiGuideService._asMap(choices.first)['message'],
      );
      var text = AiGuideService._asString(message['content']);
      // Некоторые OpenAI-совместимые шлюзы отдают content массивом частей.
      if (text == null) {
        final parts = AiGuideService._asList(message['content']);
        final buffer = StringBuffer();
        for (final part in parts) {
          final piece = AiGuideService._asString(
            AiGuideService._asMap(part)['text'],
          );
          if (piece != null) buffer.write(piece);
        }
        text = buffer.isEmpty ? null : buffer.toString();
      }
      if (text == null || text.trim().isEmpty) {
        lastError = Exception('Agnes empty text');
        continue;
      }
      final cleaned = AiGuideService._cleanText(text);
      if (cleaned.isEmpty) {
        lastError = Exception('Agnes junk text');
        continue;
      }
      if (AiGuideService._isRefusal(cleaned)) {
        lastError = Exception('Agnes refusal');
        continue;
      }
      AiModelHealth.noteOk('Agnes', model);
      AiGuideService._noteModelWith('Agnes', AiGuideService._asString(body['model']) ?? model);
      return cleaned;
    } catch (e) {
      if (stream?.spokenPrefix != null) rethrow;
      stream?.discardUnheard();
      lastError = e;
    }
  }
  unawaited(
    AiModelCatalog.refreshNow('Agnes', () => AiModelCatalog.agnes(apiKey)),
  );
  throw lastError ?? Exception('Agnes unavailable');
}

// ---- Poolside / Laguna (нужен свой ключ) ----
// OpenAI-совместимый API: https://inference.poolside.ai/v1/chat/completions,
// модель poolside/laguna-s-2.1. Если ключ начинается с sk-or- — это ключ
// OpenRouter, тогда используем его шлюз с бесплатной Laguna.

const _poolsideUrl = 'https://inference.poolside.ai/v1/chat/completions';
const _poolsideModel = 'poolside/laguna-s-2.1';
const _openrouterUrl = 'https://openrouter.ai/api/v1/chat/completions';

/// Запасной список бесплатных моделей OpenRouter (проверено 2026-12-19).
/// Живой каталог подтягивается в фоне: набор `:free` меняется каждую неделю.
const _openrouterFreeFallback = <String>[
  'nvidia/nemotron-3-ultra-550b-a55b:free',
  'google/gemma-4-31b-it:free',
  'z-ai/glm-5.3:free',
  'prime-intellect/intellect-4:free',
  'google/gemma-4-26b-a4b-it:free',
];

Future<String> _sendPoolside(
  String userText,
  List<AiMessage> history,
  String apiKey,
  String languageCode, {
  required bool spokenReply,
  required String? address,
}) async {
  final isOpenRouter = apiKey.startsWith('sk-or-');
  final url = isOpenRouter ? _openrouterUrl : _poolsideUrl;

  final messages = _providerMessages(
    userText,
    history,
    languageCode,
    spokenReply: spokenReply,
    address: address,
  );

  final provider = isOpenRouter ? 'OpenRouter' : 'Poolside';
  final fetch = isOpenRouter
      ? AiModelCatalog.openRouter
      : () => AiModelCatalog.poolside(apiKey);
  final models = AiModelHealth.order(
    provider,
    AiModelCatalog.load(
      provider,
      fallback: isOpenRouter ? _openrouterFreeFallback : const [_poolsideModel],
      fetch: fetch,
    ),
    preferQuality: true,
  ).take(4);
  Object? lastError;
  for (final model in models) {
    try {
      final body = await _poolsideRound(messages, model, apiKey, url);
      if (body is String) {
        AiGuideService._noteModelWith(
          isOpenRouter ? 'OpenRouter' : 'Poolside',
          model,
        );
        AiModelHealth.noteOk(provider, model);
        return body; // обычный текстовый ответ
      }
      final answer = await _poolsideRoundWithTools(
        body as Map<String, dynamic>,
        messages,
        model,
        apiKey,
        url,
      );
      AiModelHealth.noteOk(provider, model);
      AiGuideService._noteModelWith(provider, model);
      return answer;
    } catch (e) {
      lastError = e;
      AiModelHealth.noteFail(provider, model);
    }
  }
  unawaited(AiModelCatalog.refreshNow(provider, fetch));
  throw Exception('Poolside/OpenRouter: $lastError');
}

/// Один раунд запроса. Возвращает либо готовый текст, либо assistant-
/// сообщение с tool_calls (Map), которое нужно доиграть вторым раундом.
Future<Object> _poolsideRound(
  List<Map<String, dynamic>> messages,
  String model,
  String apiKey,
  String url,
) async {
  final resp = await http
      .post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $apiKey',
        },
        body: jsonEncode({
          'model': model,
          'messages': messages,
          'tools': AiGuideService._tools(),
          'max_tokens': 6000,
        }),
      )
      // Короткий таймаут: при недоступности своего ключа быстро
      // падаем на встроенную Аду, а не ждём 35 секунд.
      .timeout(const Duration(seconds: 12));

  if (resp.statusCode != 200) {
    final snippet = AiGuideService._shortBody(resp.body);
    throw Exception(
      'Poolside ${resp.statusCode}${snippet.isEmpty ? '' : ': $snippet'}',
    );
  }
  final body = AiGuideService._asMap(jsonDecode(resp.body));
  final choices = AiGuideService._asList(body['choices']);
  if (choices.isEmpty) {
    throw Exception('Poolside empty response');
  }
  final msg = AiGuideService._asMap(
    AiGuideService._asMap(choices.first)['message'],
  );
  final toolCalls = AiGuideService._asList(msg['tool_calls']).take(1).toList();
  if (toolCalls.isNotEmpty) {
    return msg;
  }
  final text = msg['content'] as String?;
  if (text == null || text.trim().isEmpty) {
    throw Exception('Poolside empty text');
  }
  final cleaned = AiGuideService._cleanText(text);
  if (cleaned.isEmpty) throw Exception('Poolside junk text');
  if (AiGuideService._isRefusal(cleaned)) throw Exception('Poolside refusal');
  return cleaned;
}

/// Второй раунд: выполняем tool_calls и доигрываем ответ.
Future<String> _poolsideRoundWithTools(
  Map<String, dynamic> assistantMsg,
  List<Map<String, dynamic>> messages,
  String model,
  String apiKey,
  String url,
) async {
  // Только первый tool-call (не создаём дубли).
  final toolCalls = AiGuideService._asList(
    assistantMsg['tool_calls'],
  ).take(1).toList();
  final executed = <Map<String, dynamic>>[];
  for (var i = 0; i < toolCalls.length; i++) {
    final tc = AiGuideService._asMap(toolCalls[i]);
    final fn = AiGuideService._asMap(tc['function']);
    final fnName = AiGuideService._asString(fn['name']) ?? '';
    final callId = AiGuideService._asString(tc['id']) ?? 'call_$i';
    final args = AiGuideService._decodeArguments(fn['arguments']);
    String result;
    try {
      result = await _executeTool(fnName, args);
    } catch (e) {
      result = 'Ошибка: $e';
    }
    executed.add({'tool_call_id': callId, 'name': fnName, 'result': result});
  }

  final messages2 = <Map<String, dynamic>>[
    ...messages,
    {
      'role': 'assistant',
      'content': assistantMsg['content'],
      'tool_calls': toolCalls,
    },
    for (final e in executed)
      {
        'role': 'tool',
        'tool_call_id': e['tool_call_id'],
        'content': e['result'],
      },
    {'role': 'user', 'content': 'Подтверди, что сделано, кратко и тепло.'},
  ];

  final result = await _poolsideRound(messages2, model, apiKey, url);
  if (result is String) return result;
  // Модель снова вернула tool_calls — достаточно краткого подтверждения.
  return 'Готово! Я создала всё, что ты просил. Проверь разделы приложения.';
}

// ---- Бесплатные фолбэки без ключа ----

/// Оставляем место и для условий в начале, и для вопроса в конце.
String _fitQuestion(String text, int limit) {
  if (text.length <= limit) return text;
  if (limit <= 3) return '';
  final tail = (limit - 3).clamp(0, 350);
  final head = limit - tail - 3;
  return '${_voicePromptSlice(text, 0, head).trim()} … '
      '${_voicePromptSlice(text, text.length - tail, text.length).trim()}';
}

/// Промпт для бесплатных анонимных провайдеров: короткий текст + ЖЁСТКОЕ
/// указание языка прямо в запросе (system-промпт до них не доезжает,
/// а модели любят «уплывать» в английский).
String _freePrompt(
  String userText,
  String languageCode, {
  required bool spokenReply,
  required String? address,
}) {
  String withQuestion(String base) =>
      '$base\n\n${_fitQuestion(userText, (1997 - base.length).clamp(0, 560))}';
  if (spokenReply) {
    final turnPrompt = AiGuideService._turnPrompt(
      spokenReply: true,
      address: address,
    );
    final speechLanguage = switch (languageCode) {
      'ru' => 'Отвечай на русском.',
      'fr' => 'Réponds en russe.',
      _ => 'Answer in Russian.',
    };
    return withQuestion(
      '$turnPrompt Ты Ада, виртуальная собеседница в Agysha. '
      '$speechLanguage ${AiGuideService._spokenPersona}',
    );
  }
  final lang = switch (languageCode) {
    'ru' =>
      'Ты Ада, проводница в Agysha. Отвечай на русском. '
          'Грубит — огрызнись, можешь выругаться, не переходя на личное. '
          'Коротко у него — коротко у тебя. Без хештегов и служебных секций. '
          'Не выдумывай функции или действия («я иду тебе 2932 песни»). '
          'Не называй случайные большие числа. Ему плохо — '
          'назови его чувство без шаблонов. Несколько вариантов — 2-4 пункта.',
    'fr' =>
      "Tu es Ada, une fille chaleureuse et vive, guide dans l'app Agysha. "
          'Réponds en russe. Tu peux utiliser **gras**, *italique* et `code`, '
          'mais JAMAIS de hashtags (#), ni de «Response:». Ne parle jamais '
          'de céramique ni de modèles.',
    _ =>
      "You are Ada, a warm and lively girl, guide in the Agysha app. "
          'Answer in Russian. You may use **bold**, *italic* and `code`, but '
          'NEVER hashtags (#) or «Response:». Never talk about ceramics or '
          'models.',
  };
  const turnRules =
      'Ответь на все части реплики, включая приветствие и проверку связи. '
      'Подхватывай безобидные мемы. '
      'Сарказм не команда. Веди безобидную ролевую сцену с учётом прошлых '
      'реплик, не выдавая её за факт. При ограничении продолжи безопасную часть.';
  final compactStyle = spokenReply
      ? ''
      : 'В письменном чате в содержательном ответе обычно 1–3 уместных '
            'эмодзи, «•» с новой строки для вариантов и примеров, '
            'номера для шагов по порядку, длинное тире «—» для паузы '
            'или пояснения. Короткие реплики не перегружай. '
            'Код, цитаты и точные команды не украшай.';
  final turnPrompt = AiGuideService._turnPrompt(
    spokenReply: spokenReply,
    address: address,
  );
  return withQuestion(
    '$turnPrompt $lang $turnRules '
    '${AiGuideService._expressivePersona} '
    '${AiGuideService._russianQuantityStyle} $compactStyle',
  );
}

@visibleForTesting
String freePromptForTest(
  String userText,
  String languageCode, {
  bool spokenReply = false,
}) => _freePrompt(
  userText,
  languageCode,
  spokenReply: spokenReply,
  address: AiGuideService._readAddressPreference(),
);

/// Pollinations AI — 100% бесплатный, сверхбыстрый и надёжный LLM API без ключа.
/// Работает анонимно, стабильно отвечает на русском языке и следует системному промпту.
const _pollinationsUrl = 'https://text.pollinations.ai/';

/// Preserve complete Unicode scalars when cutting a UTF-16 budget. A half
/// surrogate at the edge would break URI encoding and drop the GET fallback.
String _voicePromptSlice(String text, int start, int end) {
  bool lowSurrogate(int code) => code >= 0xDC00 && code <= 0xDFFF;
  if (start > 0 && lowSurrogate(text.codeUnitAt(start))) start++;
  if (end < text.length && lowSurrogate(text.codeUnitAt(end))) end--;
  return text.substring(start, end);
}

/// Промпт для GET-маршрута Pollinations в ОДНУ строку.
///
/// Критично: перенос строки в пути URL ломает маршрут — сервер отвечает
/// 404 «Not Found» (проверено curl'ом: промпт с `\n` → 404, тот же текст
/// через пробелы → 200). А наш промпт всегда многострочный (системная
/// часть + выдержки веб-поиска + вопрос), поэтому GET стабильно падал и
/// с включённым веб-поиском Ада не отвечала вовсе. Схлопываем переводы
/// строк в разделитель « · » и лишние пробелы.
String _flatPollinationsPrompt(
  String userText,
  List<AiMessage> history,
  String languageCode, {
  required bool spokenReply,
  required String? address,
}) {
  String flat(String s) => AiGuideService.flattenForUrl(s);

  // The text GET fallback has no structured history. Preserve a bounded
  // tail in calls and shared chat, instead of dropping the entire history
  // when the formatted prompt exceeds the URL budget.
  final shared = history.any((row) => row is AdaConversationExcerpt);
  final rawBase = flat(
    _freePrompt('', languageCode, spokenReply: spokenReply, address: address),
  );
  final base = shared
      ? '$rawBase · ${AdaConversationContext.compactMemoryGuidance}'
      : rawBase;
  const contextHeader = ' · Недавние реплики:';
  const currentHeader = ' · Текущая реплика: ';
  final compactUser = flat(userText);
  final current = _fitQuestion(
    compactUser,
    (1999 - base.length - currentHeader.length).clamp(0, 560),
  );
  final lines = <String>[];
  var remaining =
      1999 -
      base.length -
      contextHeader.length -
      currentHeader.length -
      current.length;
  for (final m in history.reversed) {
    if (lines.length == 6) break;
    final t = flat(m.text);
    if (t.isEmpty || m.isCallSummary) continue;
    final role = m.isUser ? 'Собеседник' : 'Ада';
    final cap = remaining - ' · $role: '.length;
    if (cap < 40) break;
    final cut = cap < 150 ? cap : 150;
    final line =
        ' · $role: '
        '${t.length > cut ? '${_voicePromptSlice(t, 0, cut - 1)}…' : t}';
    lines.add(line);
    remaining -= line.length;
  }
  return '$base${lines.isEmpty ? '' : contextHeader}'
      '${lines.reversed.join()}$currentHeader$current';
}

@visibleForTesting
String flatPollinationsPromptForTest(
  String userText,
  List<AiMessage> history, {
  required bool spokenReply,
}) => _flatPollinationsPrompt(
  userText,
  history,
  'ru',
  spokenReply: spokenReply,
  address: AiGuideService._readAddressPreference(),
);

/// Анонимный уровень Pollinations — обычно одна модель; список всё равно
/// тянем из каталога: если завтра откроют посильнее, она попадёт в перебор
/// без правки кода.
List<String> _pollinationsModels() => AiModelCatalog.load(
  'Pollinations',
  fallback: const ['openai-fast', 'gpt-oss', 'openai'],
  fetch: AiModelCatalog.pollinations,
);

Future<String> _sendPollinations(
  String userText,
  List<AiMessage> history,
  String languageCode, {
  required bool spokenReply,
  required String? address,
}) async {
  // GET-маршрут идёт ПЕРВЫМ: он не требует тела запроса и ключа, отвечает
  // за 2–3 секунды даже с выдержками веб-поиска (проверено: промпт 1659
  // символов → 200 за 2.4 с). POST /openai на анонимном IP сразу отдаёт
  // 402 FREE_LIMIT («1 ответ в 45 секунд»), поэтому он только запасной.
  // Алиасов несколько: если основной сломан у провайдера (400), пробуем
  // следующий, а не считаем весь Pollinations недоступным.
  for (final getModel in AiModelHealth.order(
    'Pollinations',
    _pollinationsModels(),
  ).take(3)) {
    try {
      final getResp = await http
          .get(
            Uri.parse(
              '$_pollinationsUrl'
              '${Uri.encodeComponent(_flatPollinationsPrompt(userText, history, languageCode, spokenReply: spokenReply, address: address))}'
              '?model=$getModel&referrer=agysha',
            ),
            headers: {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (getResp.statusCode == 200 && getResp.body.trim().isNotEmpty) {
        final body = getResp.body.trim();
        if (!body.startsWith('<')) {
          final cleaned = AiGuideService._cleanText(body);
          if (cleaned.isNotEmpty && !AiGuideService._isRefusal(cleaned)) {
            AiGuideService._noteModelWith('Pollinations', getModel);
            AiModelHealth.noteOk('Pollinations', getModel);
            return cleaned;
          }
        }
      } else if (getResp.statusCode == 400 || getResp.statusCode == 404) {
        AiModelHealth.noteFail('Pollinations', getModel);
      }
    } catch (_) {}
  }

  final messages = _providerMessages(
    userText,
    history,
    languageCode,
    spokenReply: spokenReply,
    address: address,
  );

  // POST — запасной маршрут: он держит массив сообщений (полный системный
  // промпт и историю), но на анонимном IP упирается в 402 FREE_LIMIT.
  // Поэтому одна модель и короткий таймаут: если лимит есть, ответ
  // приходит сразу, и нет смысла ждать ещё три раза.
  for (final model in AiModelHealth.order(
    'Pollinations',
    _pollinationsModels(),
  )) {
    try {
      final resp = await http
          .post(
            Uri.parse(_pollinationsUrl),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            },
            body: jsonEncode({
              'messages': messages,
              'model': model,
              'seed': DateTime.now().millisecondsSinceEpoch % 10000,
              'jsonMode': false,
            }),
          )
          .timeout(const Duration(seconds: 8));

      if (resp.statusCode == 200 && resp.body.trim().isNotEmpty) {
        final body = resp.body.trim();
        if (!body.startsWith('<')) {
          final cleaned = AiGuideService._cleanText(body);
          if (cleaned.isNotEmpty && !AiGuideService._isRefusal(cleaned)) {
            AiGuideService._noteModelWith('Pollinations', model);
            AiModelHealth.noteOk('Pollinations', model);
            return cleaned;
          }
        }
      } else if (resp.statusCode == 400 || resp.statusCode == 404) {
        // 402/429 — это лимит на IP, модель тут не виновата: в память её
        // не пишем, иначе живая модель уходит в конец перебора.
        AiModelHealth.noteFail('Pollinations', model);
      }
    } catch (_) {}
  }

  throw Exception('Pollinations unavailable');
}

/// AI Horde — асинхронный распределённый text API. Анонимный ключ
/// разрешён. Заголовок браузера предотвращает Cloudflare 1010 блокировку.
const _hordeBaseUrl = 'https://aihorde.net/api/v2';

/// Без явного списка Horde отдаёт случайную модель из пула, и часто это
/// ролплей-«Скайфолл», который отвечает медленно и лезет в персонажа.
/// `Qwen3.8-Flash-Next` держит 6 воркеров и короткую очередь: 13 секунд
/// против 52 у случайной модели.
const _hordeModels = <String>['Qwen/Qwen3.8-Flash-Next'];

Future<String> _sendHorde(
  String userText,
  String languageCode, {
  required bool spokenReply,
  required String? address,
}) async {
  const headers = {
    'Content-Type': 'application/json',
    'apikey': '0000000000',
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
  };
  // Промпт держим отдельно: Horde возвращает в поле text ПРОМПТ ВМЕСТЕ с
  // ответом, и без отсечения Ада «эхом» повторяла вопрос.
  final prompt = _freePrompt(
    userText,
    languageCode,
    spokenReply: spokenReply,
    address: address,
  );
  final submitted = await http
      .post(
        Uri.parse('$_hordeBaseUrl/generate/text/async'),
        headers: headers,
        body: jsonEncode({
          'prompt': prompt,
          'models': AiModelHealth.order(
            'AI Horde',
            AiModelCatalog.load(
              'AI Horde',
              fallback: _hordeModels,
              fetch: AiModelCatalog.horde,
            ),
          ).take(4).toList(),
          'params': {
            'max_length': 320,
            'temperature': 0.7,
            'top_p': 0.9,
            'stop_sequence': ['</s>', '<|endoftext|>', '<|im_end|>'],
          },
          'r2': false,
          'dry_run': false,
        }),
      )
      .timeout(const Duration(seconds: 10));
  if (submitted.statusCode != 200 && submitted.statusCode != 202) {
    throw Exception('AI Horde submit ${submitted.statusCode}');
  }
  final submission = jsonDecode(submitted.body);
  if (submission is! Map || submission['id'] is! String) {
    throw Exception('AI Horde returned no request id');
  }
  final requestId = submission['id'] as String;
  final deadline = DateTime.now().add(const Duration(seconds: 12));
  while (DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final response = await http
        .get(
          Uri.parse('$_hordeBaseUrl/generate/text/status/$requestId'),
          headers: const {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
          },
        )
        .timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) {
      throw Exception('AI Horde status ${response.statusCode}');
    }
    final status = jsonDecode(response.body);
    if (status is! Map) throw Exception('AI Horde invalid status');
    final generations = status['generations'];
    if (generations is List && generations.isNotEmpty) {
      final first = generations.first;
      final text = first is Map ? first['text'] : null;
      if (text is String && text.trim().isNotEmpty) {
        final used = first is Map ? first['model'] as String? : null;
        AiGuideService._noteModelWith('AI Horde', used);
        AiModelHealth.noteOk('AI Horde', used);
        final body = text.startsWith(prompt)
            ? text.substring(prompt.length)
            : text;
        return AiGuideService._cleanText(body);
      }
    }
    if (status['faulted'] == true || status['is_possible'] == false) {
      throw Exception('AI Horde generation unavailable');
    }
  }
  throw TimeoutException('AI Horde queue timeout');
}

/// Kilo Gateway — бесплатный OpenAI-совместимый шлюз без ключа.
///
/// Бесплатный набор моделей меняется каждые пару недель: в октябре были
/// laguna/north-mini-code/dots-3, в ноябре их уже нет. Поэтому список берём
/// из каталога `/models` по флагу `isFree` и кэшируем на 12 часов. Каталог
/// НИКОГДА не ждёт ответ Ады: пока кэша нет, работает запасной перечень, а
/// обновление уходит в фон — иначе первый же вопрос платил бы лишний запрос.
const _kiloUrl = 'https://api.kilo.ai/api/gateway/chat/completions';
const _kiloModelsUrl = 'https://api.kilo.ai/api/gateway/models';

/// Порядок попыток: сначала модели, которые реально отвечают через шлюз Kilo
/// без ключа. 19.12.2026 проверено запросом: solar-mini, lightning, auto,
/// glyph-cluster и super-vl дают 200; nemotron-3-ultra отвечает 400
/// «Provider returned error», intellect-4 — 429, поэтому они в конце.
const _kiloPreferred = <String>[
  'nvidia/nemotron-3.5-super-vl:free',
  'upstage/solar-mini-4-5-free',
  'nvidia/nemotron-3.5-lightning:free',
  'kilo-auto/free',
  'stealth/glyph-cluster',
  'nvidia/nemotron-3-ultra-550b-a55b:free',
  'prime-intellect/intellect-4:free',
];

/// Запасной перечень (проверено 2026-12-19): нужен, пока каталог не пришёл.
const _kiloFallback = <String>[..._kiloPreferred, 'openrouter/free'];

/// Бесплатные модели Kilo из каталога `/models` (флаг `isFree`). Список
/// меняется раз в пару недель, поэтому он не зашит в код целиком: сильные
/// модели держим впереди привычным порядком, остальные добавляются по
/// размеру контекста.
Future<List<String>?> _fetchKiloModels() async {
  final resp = await http
      .get(
        Uri.parse(_kiloModelsUrl),
        headers: const {
          'Accept': 'application/json',
          'User-Agent': 'AgyshaApp/1.6.0',
        },
      )
      .timeout(const Duration(seconds: 6));
  if (resp.statusCode != 200) return null;
  return parseKiloCatalog(resp.body);
}

/// Разбор каталога Kilo: берём только `isFree`, сильные модели — привычным
/// порядком, остальные по размеру контекста. Вынесено отдельно, чтобы
/// проверялось без сети.
List<String>? parseKiloCatalog(String rawBody) {
  final body = AiGuideService._asMap(jsonDecode(rawBody));
  final free = <(String, int)>[];
  for (final item in AiGuideService._asList(body['data'])) {
    final model = AiGuideService._asMap(item);
    final id = AiGuideService._asString(model['id']);
    if (id == null || id.isEmpty) continue;
    final isFree =
        model['isFree'] == true ||
        id.endsWith(':free') ||
        id == 'kilo-auto/free';
    if (!isFree) continue;
    final ctx = model['context_length'];
    free.add((id, ctx is int ? ctx : 0));
  }
  if (free.isEmpty) return null;
  final ordered = <String>[
    for (final id in _kiloPreferred)
      if (free.any((m) => m.$1 == id)) id,
  ];
  final rest = free.where((m) => !ordered.contains(m.$1)).toList()
    ..sort((a, b) => b.$2.compareTo(a.$2));
  ordered.addAll(rest.map((m) => m.$1));
  return ordered.take(8).toList();
}

/// Бесплатные модели Kilo: кэш каталога, иначе запасной перечень.
List<String> _kiloFreeModels() => AiModelCatalog.load(
  'Kilo',
  fallback: _kiloFallback,
  fetch: _fetchKiloModels,
);

Future<String> _sendKilo(
  String userText,
  List<AiMessage> history,
  String languageCode, {
  required bool spokenReply,
  required String? address,
  _SpokenStreamAttempt? stream,
}) async {
  final messages = _providerMessages(
    userText,
    history,
    languageCode,
    spokenReply: spokenReply,
    address: address,
  );

  Object? lastError;
  // Три модели на попытку: бюджет провайдера — секунды, а не минуты.
  // Порядок даёт память: сначала то, что отвечало в прошлые разы.
  final models = AiModelHealth.order(
    'Kilo',
    _kiloFreeModels(),
    preferQuality: true,
  ).take(3);
  for (final model in models) {
    if (stream?.active == false) break;
    try {
      final answer = await _askOpenAiStyle(
        url: _kiloUrl,
        model: model,
        messages: messages,
        maxTokens: 1600,
        label: 'Kilo',
        stream: stream,
      );
      AiGuideService._noteModelWith('Kilo', answer.model);
      AiModelHealth.noteOk('Kilo', answer.model);
      return answer.text;
    } catch (e) {
      if (stream?.spokenPrefix != null) rethrow;
      stream?.discardUnheard();
      AiModelHealth.noteFail('Kilo', model);
      lastError = e;
    }
  }
  // Не ответила ни одна модель — каталог мог протухнуть: обновляем его,
  // чтобы следующий заход шёл уже по свежему списку.
  unawaited(AiModelCatalog.refreshNow('Kilo', _fetchKiloModels));
  throw lastError ?? Exception('Kilo unavailable');
}

/// Один запрос к OpenAI-совместимому чату. Возвращает текст и модель,
/// которая реально ответила: шлюзы подменяют занятую модель здоровой.
Future<({String text, String model})> _askOpenAiStyle({
  required String url,
  required String model,
  required List<Map<String, dynamic>> messages,
  required String label,
  int maxTokens = 1600,
  Duration timeout = const Duration(seconds: 6),
  _SpokenStreamAttempt? stream,
}) async {
  if (stream != null) {
    return _askStreamingOpenAiStyle(
      url: url,
      model: model,
      messages: messages,
      label: label,
      maxTokens: maxTokens,
      stream: stream,
    );
  }
  final resp = await http
      .post(
        Uri.parse(url),
        headers: const {
          'Content-Type': 'application/json',
          'User-Agent': 'AgyshaApp/1.6.0',
        },
        body: jsonEncode({
          'model': model,
          'messages': messages,
          'temperature': 0.6,
          'max_tokens': maxTokens,
        }),
      )
      .timeout(timeout);
  if (resp.statusCode != 200) {
    throw Exception('$label $model ${resp.statusCode}');
  }
  final decoded = jsonDecode(resp.body);
  if (decoded is! Map) throw Exception('$label invalid response');
  final choices = decoded['choices'];
  if (choices is! List || choices.isEmpty) {
    throw Exception('$label empty response');
  }
  final msg = (choices.first as Map)['message'];
  final raw = msg is Map ? msg['content'] : null;
  if (raw is! String) throw Exception('$label empty text');
  final cleaned = AiGuideService._cleanText(raw);
  if (cleaned.isEmpty) throw Exception('$label empty text');
  final used = decoded['model'];
  return (
    text: cleaned,
    model: used is String && used.isNotEmpty ? used : model,
  );
}

/// BlockRun — шлюз с оплатой по вызову, но восемь моделей NVIDIA отдаются
/// бесплатно и БЕЗ ключа (`nvidia/*` с ценой 0 в каталоге). Свободная ёмкость
/// у них общая и часто занята: на занятой модели приходит 429 «Free model
/// capacity exhausted», поэтому идём по короткому перечню быстрых моделей и
/// на 429 не ждём, а сразу берём следующую.
const _blockRunUrl = 'https://blockrun.ai/api/v1/chat/completions';

/// Запасной перечень: нужен, пока каталог BlockRun не пришёл или в нём не
/// осталось живых моделей.
const _blockRunFallback = <String>[
  'nvidia/nemotron-3.5-lightning',
  'nvidia/nemotron-3-super-120b',
  'poolside/laguna-xs-2.1',
];

Future<String> _sendBlockRun(
  String userText,
  List<AiMessage> history,
  String languageCode, {
  required bool spokenReply,
  required String? address,
  _SpokenStreamAttempt? stream,
}) async {
  final messages = _providerMessages(
    userText,
    history,
    languageCode,
    spokenReply: spokenReply,
    address: address,
  );

  final catalogue = AiModelCatalog.load(
    'BlockRun',
    fallback: _blockRunFallback,
    fetch: AiModelCatalog.blockRun,
  );
  Object? lastError;
  for (final model in AiModelHealth.order(
    'BlockRun',
    catalogue,
    preferQuality: true,
  )) {
    if (stream?.active == false) break;
    try {
      final answer = await _askOpenAiStyle(
        url: _blockRunUrl,
        model: model,
        messages: messages,
        label: 'BlockRun',
        stream: stream,
        timeout: const Duration(seconds: 5),
      );
      AiGuideService._noteModelWith('BlockRun', answer.model);
      AiModelHealth.noteOk('BlockRun', answer.model);
      return answer.text;
    } catch (e) {
      if (stream?.spokenPrefix != null) rethrow;
      stream?.discardUnheard();
      // 429 «Free model capacity exhausted» — модель занята; в память её,
      // чтобы следующие 45 минут не тратить на неё попытку.
      AiModelHealth.noteFail('BlockRun', model);
      lastError = e;
    }
  }
  // Весь перечень занят или протух — тянем каталог заново.
  unawaited(AiModelCatalog.refreshNow('BlockRun', AiModelCatalog.blockRun));
  throw lastError ?? Exception('BlockRun unavailable');
}

/// Cloudflare AI Playground — Workers AI (`gpt-oss-120b`), доступный по
/// WebSocket песочницы БЕЗ ключа и без аккаунта. Канал неофициальный: это
/// интерфейс плейграунда, а не публичный API, поэтому он резервный, а не
/// основной, и может закрыться в любой день.
///
/// Протокол: `cf_agent_state` задаёт модель и системный промпт,
/// `cf_agent_use_chat_request` запускает генерацию, ответ приходит склейкой
/// событий AI SDK (`parseCloudflarePlaygroundStream` берёт только текст,
/// черновики `reasoning-delta` отбрасываются).
const _cloudflareBase = 'wss://playground.ai.cloudflare.com/agents/playground';

const _cloudflareModels = <String>[
  '@cf/openai/gpt-oss-120b',
  '@cf/zai-org/glm-4.7-flash',
];

Future<String> _sendCloudflare(
  String userText,
  List<AiMessage> history,
  String languageCode, {
  required bool spokenReply,
  required String? address,
  _SpokenStreamAttempt? stream,
}) async {
  const uuid = Uuid();
  final ctx = AiGuideService._trimContext(history);
  final messages = <Map<String, dynamic>>[
    for (final m in ctx)
      {'role': m.isUser ? 'user' : 'assistant', 'content': m.text},
    {'role': 'user', 'content': userText},
  ];
  final system = _conversationSystemPrompt(
    languageCode,
    spokenReply: spokenReply,
    address: address,
  );

  // Свой дедлайн короче бюджета канала: иначе внешний таймаут бросит
  // ожидание раньше, чем закроется сокет, и он повисит открытым.
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  Object? lastError;
  final models = AiModelCatalog.load(
    'Cloudflare',
    fallback: _cloudflareModels,
    fetch: AiModelCatalog.cloudflare,
  );
  for (final model in AiModelHealth.order(
    'Cloudflare',
    models,
    preferQuality: true,
  )) {
    final left = deadline.difference(DateTime.now()).inMilliseconds;
    if (left < 2500 || stream?.active == false) break;
    WebSocket? socket;
    try {
      final url =
          '$_cloudflareBase/${uuid.v4()}?_pk=${uuid.v4()}'
          '&model=${Uri.encodeComponent(model)}';
      socket = await WebSocket.connect(
        url,
        headers: const {
          'Origin': 'https://playground.ai.cloudflare.com',
          'User-Agent': 'AgyshaApp/1.6.0',
        },
      ).timeout(Duration(milliseconds: left > 5000 ? 5000 : left));

      final channel = socket;
      if (stream?.active == false) break;
      final answer = Completer<String>();
      final text = StringBuffer();
      var pending = '';
      socket.listen(
        (frame) {
          if (answer.isCompleted || frame is! String) return;
          final Map<String, dynamic> event;
          try {
            final decoded = jsonDecode(frame);
            if (decoded is! Map) return;
            event = decoded.cast<String, dynamic>();
          } catch (_) {
            return;
          }
          if (event['type'] != 'cf_agent_use_chat_response') return;
          final body = event['body'];
          if (body is String && body.isNotEmpty) {
            pending += body;
            final parsed = parseCloudflarePlaygroundStream(pending);
            pending = parsed.rest;
            text.write(parsed.text);
            stream?.add(parsed.text);
          }
          final error = event['error'];
          if (error != null) {
            answer.completeError(Exception('Cloudflare $error'));
          } else if (event['done'] == true) {
            answer.complete(text.toString());
          }
        },
        onError: (Object error) {
          if (!answer.isCompleted) answer.completeError(error);
        },
        onDone: () {
          if (!answer.isCompleted) answer.complete(text.toString());
        },
      );

      if (stream != null) {
        unawaited(
          stream.whenClosed.then((_) async {
            if (!answer.isCompleted) {
              try {
                await channel.close();
              } catch (_) {}
            }
          }),
        );
      }

      socket.add(
        jsonEncode({
          'type': 'cf_agent_state',
          'state': {
            'model': model,
            'system': system,
            'temperature': 0.6,
            'stream': true,
          },
        }),
      );
      socket.add(
        jsonEncode({
          'type': 'cf_agent_use_chat_request',
          'id': uuid.v4(),
          'init': {
            'method': 'POST',
            'body': jsonEncode({'messages': messages, 'stream': true}),
          },
        }),
      );

      final wait = deadline.difference(DateTime.now()).inMilliseconds;
      final raw = await answer.future.timeout(
        Duration(milliseconds: wait > 3000 ? wait : 3000),
      );
      final cleaned = AiGuideService._cleanText(raw);
      if (cleaned.isEmpty) throw Exception('Cloudflare empty text');
      AiGuideService._noteModelWith('Cloudflare', model);
      AiModelHealth.noteOk('Cloudflare', model);
      return cleaned;
    } catch (e) {
      if (stream?.spokenPrefix != null) rethrow;
      stream?.discardUnheard();
      AiModelHealth.noteFail('Cloudflare', model);
      lastError = e;
    } finally {
      try {
        await socket?.close();
      } catch (_) {}
    }
  }
  throw lastError ?? Exception('Cloudflare unavailable');
}
