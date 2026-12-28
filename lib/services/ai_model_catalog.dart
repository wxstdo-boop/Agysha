import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'prefs.dart';

/// Каталоги моделей бесплатных провайдеров и память об их живучести.
///
/// У бесплатных каналов набор моделей меняется за пару недель: модель
/// выпиливают из каталога, добавляют новую, у BlockRun занятая помечается
/// `available: false`, у Horde пропадают воркеры. Список, зашитый в код, к
/// этому моменту уже врёт. Поэтому перечень берётся у самого сервиса,
/// кэшируется в prefs и обновляется в фоне, а провайдер никогда не ждёт
/// каталог: пока кэша нет, работает запасной список из кода.
class AiModelCatalog {
  AiModelCatalog._();

  static const _ttl = Duration(hours: 12);
  static const _retryGap = Duration(minutes: 10);
  static const _userAgent = 'AgyshaApp/1.6.0';

  static final _refreshing = <String>{};
  static final _nextAttempt = <String, DateTime>{};

  static String _cacheKey(String provider) => 'ai_cat_$provider';
  static String _cacheAtKey(String provider) => 'ai_cat_at_$provider';

  /// Список «как есть»: кэш, если он есть, иначе запасной перечень.
  /// Устаревший кэш не выбрасывается — он обновляется в фоне.
  static List<String> load(
    String provider, {
    required List<String> fallback,
    required Future<List<String>?> Function() fetch,
    Duration ttl = _ttl,
  }) {
    List<String>? cached;
    var at = 0;
    try {
      cached = globalPrefs.getStringList(_cacheKey(provider));
      at = globalPrefs.getInt(_cacheAtKey(provider)) ?? 0;
    } catch (_) {
      // prefs ещё не подняты — живём на запасном перечне.
    }
    final fresh =
        cached != null &&
        cached.isNotEmpty &&
        DateTime.now().millisecondsSinceEpoch - at <= ttl.inMilliseconds;
    if (!fresh) unawaited(_refresh(provider, fetch));
    return cached != null && cached.isNotEmpty ? cached : fallback;
  }

  /// Принудительное обновление (например, после серии отказов провайдера).
  static Future<void> refreshNow(
    String provider,
    Future<List<String>?> Function() fetch,
  ) {
    _nextAttempt.remove(provider);
    return _refresh(provider, fetch);
  }

  static Future<void> _refresh(
    String provider,
    Future<List<String>?> Function() fetch,
  ) async {
    if (_refreshing.contains(provider)) return;
    final next = _nextAttempt[provider];
    if (next != null && DateTime.now().isBefore(next)) return;
    _nextAttempt[provider] = DateTime.now().add(_retryGap);
    _refreshing.add(provider);
    try {
      final models = await fetch();
      if (models == null || models.isEmpty) return;
      await globalPrefs.setStringList(_cacheKey(provider), models);
      await globalPrefs.setInt(
        _cacheAtKey(provider),
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      // Каталог недоступен — остаёмся на прежнем списке.
    } finally {
      _refreshing.remove(provider);
    }
  }

  static Future<String?> _getText(String url) async {
    final resp = await http
        .get(
          Uri.parse(url),
          headers: const {
            'Accept': 'application/json',
            'User-Agent': _userAgent,
          },
        )
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) return null;
    return resp.body;
  }

  static Future<List<String>?> agnes([String key = '']) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': _userAgent,
      if (key.isNotEmpty) 'Authorization': 'Bearer $key',
    };
    final resp = await http
        .get(
          Uri.parse('https://apihub.agnes-ai.com/v1/models'),
          headers: headers,
        )
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) return null;
    return parseChatModels(resp.body, agnes: true);
  }

  static Future<List<String>?> poolside(String key) async {
    final response = await http
        .get(
          Uri.parse('https://inference.poolside.ai/v1/models'),
          headers: {
            'Authorization': 'Bearer $key',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return null;
    return parseChatModels(response.body, agnes: false);
  }

  /// Только стабильные чат-модели соответствующего семейства. Версии
  /// сравниваем по числам, чтобы 3.10 не оказалась старше 3.9 в списке.
  static List<String>? parseChatModels(String body, {required bool agnes}) {
    final root = jsonDecode(body);
    final data = root is Map ? root['data'] : null;
    if (data is! List) return null;
    final pattern = agnes
        ? RegExp(r'^agnes-(\d+)\.(\d+)-(pro|flash)$')
        : RegExp(r'^(?:poolside/)?laguna-(xs|s|m|l|xl)-(\d+)\.(\d+)$');
    final rows = <(String, int, int, int)>[];
    for (final item in data) {
      if (item is! Map || item['available'] == false) continue;
      final id = item['id'];
      if (id is! String) continue;
      final match = pattern.firstMatch(id);
      if (match == null) continue;
      final quality = agnes
          ? (match[3] == 'pro' ? 1 : 0)
          : const ['xs', 's', 'm', 'l', 'xl'].indexOf(match[1]!);
      rows.add((
        id,
        int.parse(match[agnes ? 1 : 2]!),
        int.parse(match[agnes ? 2 : 3]!),
        quality,
      ));
    }
    rows.sort((a, b) {
      final major = b.$2.compareTo(a.$2);
      if (major != 0) return major;
      final minor = b.$3.compareTo(a.$3);
      return minor != 0 ? minor : b.$4.compareTo(a.$4);
    });
    return rows.isEmpty ? null : rows.map((r) => r.$1).toSet().toList();
  }

  static Future<List<String>?> ovh() async {
    final body = await _getText(
      'https://oai.endpoints.kepler.ai.cloud.ovh.net/v1/models',
    );
    if (body == null) return null;
    final root = jsonDecode(body);
    final data = root is Map ? root['data'] : null;
    if (data is! List) return null;
    final ids = data
        .whereType<Map>()
        .map((row) => row['id'])
        .whereType<String>();
    final chat = ids
        .where(
          (id) => RegExp(
            r'^(Qwen[0-9.]+-\d+B(-A\d+B)?|gpt-oss-\d+b|Mistral-Small-[\d.]+-\d+B-Instruct-\d+)$',
            caseSensitive: false,
          ).hasMatch(id),
        )
        .toList();
    int size(String id) =>
        int.tryParse(RegExp(r'-(\d+)[Bb]').firstMatch(id)?[1] ?? '') ?? 0;
    chat.sort((a, b) => size(b).compareTo(size(a)));
    return chat.isEmpty ? null : chat;
  }

  /// У Playground нет открытого /models. Выбираем только известные
  /// текстовые семейства из публичного каталога Workers AI.
  static Future<List<String>?> cloudflare() async {
    final response = await http
        .get(Uri.parse('https://developers.cloudflare.com/workers-ai/models/'))
        .timeout(const Duration(seconds: 6));
    return response.statusCode == 200 ? parseCloudflare(response.body) : null;
  }

  static List<String>? parseCloudflare(String html) {
    final ids = RegExp(
      r'@cf/[a-z0-9-]+/[a-z0-9._-]+',
    ).allMatches(html).map((m) => m[0]!).toSet();
    final selected = <String>[];
    for (final family in [
      RegExp(r'^@cf/zai-org/glm-\d+\.\d+$'),
      RegExp(r'^@cf/openai/gpt-oss-120b$'),
      RegExp(r'^@cf/deepseek-ai/deepseek-v[\d.]+-flash-\d+$'),
      RegExp(r'^@cf/qwen/qwen[\d.]+-\d+b$'),
      RegExp(r'^@cf/zai-org/glm-[\d.]+-flash$'),
    ]) {
      final matches = ids.where(family.hasMatch).toList()
        ..sort((a, b) => b.compareTo(a));
      if (matches.isNotEmpty) selected.add(matches.first);
    }
    return selected.isEmpty ? null : selected;
  }

  /// BlockRun: бесплатные модели — те, у кого цена 0 по входу и выходу.
  /// `available: false` значит «прямо сейчас ёмкость снята»: держать такую
  /// в ротации бессмысленно, каталог её пропускает — но запасной перечень
  /// из кода её всё равно попробует, если живых не осталось.
  static Future<List<String>?> blockRun() async {
    final body = await _getText('https://blockrun.ai/api/v1/models');
    return body == null ? null : parseBlockRun(body);
  }

  /// Разбор каталога BlockRun: бесплатная модель — та, у которой обе цены 0.
  /// `available: false` значит, что ёмкость снята прямо сейчас.
  static List<String>? parseBlockRun(String body) {
    final decoded = jsonDecode(body);
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) return null;
    final free = <(String, int)>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final id = raw['id'];
      final pricing = raw['pricing'];
      if (id is! String || id.isEmpty || pricing is! Map) continue;
      final zero = pricing['input'] == 0 && pricing['output'] == 0;
      if (!zero || raw['available'] == false) continue;
      final ctx = raw['context_window'];
      free.add((id, ctx is int ? ctx : 0));
    }
    if (free.isEmpty) return null;
    final ordered = <String>[
      for (final id in _blockRunPreferred)
        if (free.any((m) => m.$1 == id)) id,
    ];
    final rest = free.where((m) => !ordered.contains(m.$1)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    ordered.addAll(rest.map((m) => m.$1));
    return ordered;
  }

  static const _blockRunPreferred = <String>[
    'nvidia/nemotron-3-ultra-550b',
    'nvidia/nemotron-3-super-120b',
    'nvidia/nemotron-3.5-lightning',
    'poolside/laguna-xs-2.1',
  ];

  /// OpenRouter: бесплатные модели помечены суффиксом `:free`. Набор меняется
  /// почти каждую неделю, поэтому берём его из каталога, а не из кода.
  static Future<List<String>?> openRouter() async {
    final body = await _getText('https://openrouter.ai/api/v1/models');
    return body == null ? null : parseOpenRouter(body);
  }

  static List<String>? parseOpenRouter(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) return null;
    final free = <(String, int)>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final id = raw['id'];
      if (id is! String || !id.endsWith(':free')) continue;
      final ctx = raw['context_length'];
      free.add((id, ctx is int ? ctx : 0));
    }
    if (free.isEmpty) return null;
    final ordered = <String>[
      for (final id in _openRouterPreferred)
        if (free.any((m) => m.$1 == id)) id,
    ];
    final rest = free.where((m) => !ordered.contains(m.$1)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    ordered.addAll(rest.map((m) => m.$1));
    return ordered.take(8).toList();
  }

  static const _openRouterPreferred = <String>[
    'nvidia/nemotron-3-ultra-550b-a55b:free',
    'z-ai/glm-5.3:free',
    'google/gemma-4-31b-it:free',
    'prime-intellect/intellect-4:free',
    'google/gemma-4-26b-a4b-it:free',
  ];

  /// Pollinations: анонимному IP доступны только модели уровня `anonymous`.
  static Future<List<String>?> pollinations() async {
    final body = await _getText('https://text.pollinations.ai/models');
    return body == null ? null : parsePollinations(body);
  }

  static List<String>? parsePollinations(String body) {
    final decoded = jsonDecode(body);
    final items = decoded is List
        ? decoded
        : (decoded is Map ? decoded['data'] : null);
    if (items is! List) return null;
    final anonymous = <String>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final name = raw['name'] ?? raw['id'];
      final tier = raw['tier'];
      if (name is! String || name.isEmpty) continue;
      if (tier is String && tier.toLowerCase() != 'anonymous') continue;
      anonymous.add(name);
      // Алиасы того же тарифа. 28.12.2026: `openai` на анонимном IP
      // сразу 402 и сжигает лимит, а `openai-fast` отвечает. Поэтому
      // быстрый алиас пробуем первым, `openai` оставляем в конце.
      final aliases = raw['aliases'];
      if (aliases is List) {
        for (final alias in aliases) {
          if (alias is String && alias.isNotEmpty) anonymous.add(alias);
        }
      }
    }
    if (anonymous.isEmpty) return null;
    // `openai-fast` отвечает без ключа. Голый `openai` на том же IP
    // чаще всего 402, поэтому он не должен съедать первую попытку.
    if (anonymous.remove('openai-fast')) anonymous.insert(0, 'openai-fast');
    if (anonymous.remove('openai')) anonymous.add('openai');
    return anonymous.take(6).toList();
  }

  /// AI Horde: живая модель — та, у которой есть воркеры и короткая очередь.
  /// Без явного списка Horde берёт случайную, и это часто ролплей-модель,
  /// которая отвечает медленно и лезет в персонажа.
  static Future<List<String>?> horde() async {
    final body = await _getText(
      'https://aihorde.net/api/v2/status/models?type=text',
    );
    return body == null ? null : parseHorde(body);
  }

  /// Живая модель Horde — та, у которой есть воркеры. Ролплей и NSFW-пул
  /// отсеиваются: с промптом Ады они уходят в персонажа.
  static List<String>? parseHorde(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! List) return null;
    final rows = <(String, int, int)>[];
    for (final raw in decoded) {
      if (raw is! Map) continue;
      final name = raw['name'];
      final count = raw['count'];
      if (name is! String || name.isEmpty || count is! int || count < 1) {
        continue;
      }
      if (_hordeBlocked(name)) continue;
      final eta = raw['eta'];
      rows.add((name, count, eta is num ? eta.toInt() : 999));
    }
    if (rows.isEmpty) return null;
    rows.sort((a, b) {
      final byPinned = _hordePinnedRank(a.$1).compareTo(_hordePinnedRank(b.$1));
      if (byPinned != 0) return byPinned;
      final byFamily = _hordeFamilyRank(a.$1).compareTo(_hordeFamilyRank(b.$1));
      if (byFamily != 0) return byFamily;
      final bySize = _hordeSizeRank(a.$1).compareTo(_hordeSizeRank(b.$1));
      if (bySize != 0) return bySize;
      final byWorkers = b.$2.compareTo(a.$2);
      if (byWorkers != 0) return byWorkers;
      return a.$3.compareTo(b.$3);
    });
    // Мелкие модели в Horde — «лишь бы воркер был»: 0.6B по-русски не
    // рассуждает. Если крупных хватает, мелких в списке не держим вовсе.
    final big = rows.where((r) => _hordeSizeRank(r.$1) == 0).toList();
    final chosen = big.length >= 2 ? big : rows;
    return chosen.take(4).map((r) => r.$1).toList();
  }

  /// Семейства, которые держат инструкции и русский: их ставим первыми.
  static const _hordeFamilies = <String>[
    'qwen',
    'mistral',
    'llama',
    'gemma',
    'deepseek',
    'nousresearch',
    'nvidia',
    'microsoft',
    'openai',
  ];

  /// Модель, которая уже отвечала Аде: её и просим первой.
  static const _hordePinned = <String>['qwen/qwen3.8-flash-next'];

  /// Ролплей и NSFW-пул: с промптом Ады они уходят в персонажа. «Uncensored»
  /// и «aggressive» — те же небольшие дообучения, ответы у них рваные.
  static const _hordeBanned = <String>[
    'nsfw',
    'horny',
    'hentai',
    'lewd',
    'futa',
    'loli',
    'unfiltered',
    'uncensored',
    'aggressive',
    'abliterated',
    'skyfall',
    'cydonia',
    'magnum',
    'stheno',
    'euryale',
    'rocinante',
    'mythomax',
    'behemoth',
    'dolphin',
    'lumimaid',
    'psyfighter',
    'noromaid',
    'heretic',
    'unleashed',
  ];

  static int _hordePinnedRank(String name) {
    final lower = name.toLowerCase();
    return _hordePinned.any(lower.contains) ? 0 : 1;
  }

  static int _hordeFamilyRank(String name) {
    final lower = name.toLowerCase();
    for (var i = 0; i < _hordeFamilies.length; i++) {
      if (lower.contains(_hordeFamilies[i])) return i;
    }
    return _hordeFamilies.length;
  }

  /// Размер в миллиардах параметров из имени модели. Мелкие (< 7B) нужны
  /// только чтобы воркер был: рассуждать по-русски они не умеют, поэтому
  /// идут после крупных. Неизвестный размер — между ними.
  static int _hordeSizeRank(String name) {
    final match = RegExp(r'(\d+(?:\.\d+)?)\s*[bB](?![a-z])').firstMatch(name);
    if (match == null) return 1;
    final size = double.tryParse(match.group(1)!) ?? 0;
    if (size >= 7) return 0;
    return 2;
  }

  static bool _hordeBlocked(String name) {
    final lower = name.toLowerCase();
    return _hordeBanned.any(lower.contains);
  }
}

/// Что реально отвечало, а что нет. Провайдер перебирает модели по порядку,
/// и без этой памяти мёртвая модель продолжала бы занимать первую попытку
/// в каждом запросе: пользователь платил бы за неё секундой ожидания.
///
/// Ключи в prefs: `ai_ok_<провайдер>` (stringList, свежие впереди) и
/// `ai_bad_<провайдер>` (JSON-карта «модель → время отказа»).
class AiModelHealth {
  AiModelHealth._();

  static const _badSkip = Duration(minutes: 45);
  static const _maxRemembered = 8;

  static String _okKey(String provider) => 'ai_ok_$provider';
  static String _badKey(String provider) => 'ai_bad_$provider';

  /// Рабочие модели — вперёд, недавно упавшие — в конец перебора.
  /// Если после отсева не осталось ни одной, отдаём список как есть:
  /// лучше попробовать «плохую», чем не ответить вовсе.
  static List<String> order(
    String provider,
    List<String> models, {
    bool preferQuality = false,
  }) {
    if (models.length < 2) return models;
    final bad = _badMap(provider);
    final now = DateTime.now().millisecondsSinceEpoch;
    bool blocked(String model) {
      final at = bad[model];
      return at != null && now - at < _badSkip.inMilliseconds;
    }

    final healthy = models.where((m) => !blocked(m)).toList();
    final use = healthy.isEmpty ? models : healthy;
    // Последний успешный резерв не закрепляется навсегда перед флагманом.
    if (preferQuality) return use;
    final ok = _okList(provider);
    final known = <String>[
      for (final model in ok)
        if (use.contains(model)) model,
    ];
    return <String>[
      ...known,
      for (final model in use)
        if (!known.contains(model)) model,
    ];
  }

  static void noteOk(String provider, String? model) {
    if (model == null || model.isEmpty) return;
    try {
      final ok = _okList(provider)..remove(model);
      ok.insert(0, model);
      globalPrefs.setStringList(
        _okKey(provider),
        ok.take(_maxRemembered).toList(),
      );
      final bad = _badMap(provider);
      if (bad.remove(model) != null) _writeBad(provider, bad);
    } catch (_) {}
  }

  static void noteFail(String provider, String? model) {
    if (model == null || model.isEmpty) return;
    try {
      final bad = _badMap(provider);
      bad[model] = DateTime.now().millisecondsSinceEpoch;
      // Держим только свежие отметки, иначе карта растёт годами.
      final cutoff =
          DateTime.now().millisecondsSinceEpoch -
          const Duration(days: 3).inMilliseconds;
      bad.removeWhere((_, at) => at < cutoff);
      _writeBad(provider, bad);
    } catch (_) {}
  }

  static List<String> _okList(String provider) {
    try {
      return globalPrefs.getStringList(_okKey(provider)) ?? <String>[];
    } catch (_) {
      return <String>[];
    }
  }

  static Map<String, int> _badMap(String provider) {
    try {
      final raw = globalPrefs.getString(_badKey(provider));
      if (raw == null || raw.isEmpty) return <String, int>{};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, int>{};
      return {
        for (final entry in decoded.entries)
          if (entry.value is num)
            entry.key.toString(): (entry.value as num).toInt(),
      };
    } catch (_) {
      return <String, int>{};
    }
  }

  static void _writeBad(String provider, Map<String, int> bad) {
    globalPrefs.setString(_badKey(provider), jsonEncode(bad));
  }
}
