import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/ai_model_catalog.dart';
import 'package:agysha/services/prefs.dart';

/// Бесплатные каналы живут недолго: модель выпиливают, ёмкость снимают,
/// воркеры пропадают. Эти тесты держат логику, которая за этим следит:
/// разбор каталогов, порядок моделей по живучести и кэш.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
  });

  test(
    'Актуальные версии чата отделены от генерации видео и тестовых моделей',
    () {
      final catalog = jsonEncode({
        'data': [
          for (final id in [
            'agnes-3.9-pro',
            'agnes-3.10-flash',
            'agnes-3.10-pro',
            'agnes-image-4.1-flash',
            'agnes-3.0-pro-alpha',
            'poolside/laguna-xs-2.1',
            'poolside/laguna-s-2.1',
          ])
            {'id': id},
        ],
      });
      expect(AiModelCatalog.parseChatModels(catalog, agnes: true), [
        'agnes-3.10-pro',
        'agnes-3.10-flash',
        'agnes-3.9-pro',
      ]);
      expect(AiModelCatalog.parseChatModels(catalog, agnes: false), [
        'poolside/laguna-s-2.1',
        'poolside/laguna-xs-2.1',
      ]);
      expect(
        AiModelCatalog.parseCloudflare(
          '@cf/qwen/qwen3-embedding-0.6b @cf/openai/gpt-oss-120b @cf/zai-org/glm-5.3',
        ),
        ['@cf/zai-org/glm-5.3', '@cf/openai/gpt-oss-120b'],
      );
    },
  );

  test(
    'Приоритет качества сохраняется до сбоя, рабочий резерв подхватывает запрос',
    () {
      const models = ['pro', 'mini'];
      AiModelHealth.noteOk('Agnes', 'mini');
      expect(AiModelHealth.order('Agnes', models, preferQuality: true), models);
      AiModelHealth.noteFail('Agnes', 'pro');
      expect(AiModelHealth.order('Agnes', models, preferQuality: true), [
        'mini',
      ]);
    },
  );

  group('Каталог Kilo', () {
    test('берёт только бесплатные и ставит проверенные вперёд', () {
      final body = jsonEncode({
        'data': [
          {'id': 'openai/gpt-6.2-astra', 'isFree': false, 'context_length': 32},
          {'id': 'boring/small:free', 'isFree': false, 'context_length': 8000},
          {'id': 'nvidia/nemotron-3-ultra-550b-a55b:free', 'isFree': true},
          {'id': 'upstage/solar-mini-4-5-free', 'isFree': true},
          {'id': 'kilo-auto/free', 'isFree': true},
          {
            'id': 'stealth/glyph-cluster',
            'isFree': true,
            'context_length': 2000,
          },
        ],
      });
      final models = parseKiloCatalog(body)!;
      // solar-mini отвечает 200, а nemotron-3-ultra через шлюз Kilo отдаёт
      // 400 «Provider returned error» — он не должен идти первым.
      expect(models.first, 'upstage/solar-mini-4-5-free');
      expect(
        models.indexOf('nvidia/nemotron-3-ultra-550b-a55b:free'),
        greaterThan(models.indexOf('kilo-auto/free')),
      );
      expect(models, contains('kilo-auto/free'));
      expect(models, contains('stealth/glyph-cluster'));
      expect(models, isNot(contains('openai/gpt-6.2-astra')));
      // `:free` в идентификаторе — тоже бесплатная, даже без флага.
      expect(models, contains('boring/small:free'));
    });

    test('платный каталог не подменяет запасной перечень', () {
      final body = jsonEncode({
        'data': [
          {'id': 'openai/gpt-6.2-astra', 'isFree': false},
        ],
      });
      expect(parseKiloCatalog(body), isNull);
    });
  });

  group('Каталог BlockRun', () {
    test('оставляет нулевую цену и пропускает недоступные модели', () {
      final body = jsonEncode({
        'data': [
          {
            'id': 'openai/gpt-6.2-astra',
            'pricing': {'input': 3, 'output': 15},
            'available': true,
          },
          {
            'id': 'nvidia/nemotron-3.5-bolt',
            'pricing': {'input': 0, 'output': 0},
            'available': true,
            'context_window': 131072,
          },
          {
            'id': 'nvidia/minimax-m3.1-flash',
            'pricing': {'input': 0, 'output': 0},
            'available': false,
            'context_window': 1048576,
          },
        ],
      });
      final models = AiModelCatalog.parseBlockRun(body)!;
      expect(models, ['nvidia/nemotron-3.5-bolt']);
    });
  });

  group('Каталог AI Horde', () {
    test('берёт модели с воркерами и отсеивает ролплей', () {
      final body = jsonEncode([
        {'name': 'Qwen/Qwen3.8-Flash-Next', 'count': 6, 'eta': 13},
        {'name': 'aphrodite/TheDrummer/Skyfall-31B', 'count': 9, 'eta': 5},
        {'name': 'some/Model-7B', 'count': 0, 'eta': 0},
        {'name': 'mistralai/Mistral-Small-4', 'count': 2, 'eta': 40},
      ]);
      final models = AiModelCatalog.parseHorde(body)!;
      expect(models.first, 'Qwen/Qwen3.8-Flash-Next');
      expect(models, contains('mistralai/Mistral-Small-4'));
      expect(models, isNot(contains('aphrodite/TheDrummer/Skyfall-31B')));
      expect(models, isNot(contains('some/Model-7B')));
    });

    test('мелкие модели уходят, если крупных хватает', () {
      final body = jsonEncode([
        {'name': 'Qwen/Qwen3.8-27B', 'count': 2, 'eta': 20},
        {'name': 'koboldcpp/Qwen3-14B', 'count': 1, 'eta': 30},
        {'name': 'koboldcpp/Qwen_Qwen3-0.6B-IQ4_XS', 'count': 9, 'eta': 1},
      ]);
      final models = AiModelCatalog.parseHorde(body)!;
      expect(models.first, 'Qwen/Qwen3.8-27B');
      expect(models, isNot(contains('koboldcpp/Qwen_Qwen3-0.6B-IQ4_XS')));
    });

    test('пустой пул — это «нет данных», а не «пустой список»', () {
      final body = jsonEncode([
        {'name': 'some/Model-7B', 'count': 0},
      ]);
      expect(AiModelCatalog.parseHorde(body), isNull);
    });
  });

  group('Каталог Pollinations', () {
    test('берёт только анонимный уровень', () {
      final body = jsonEncode([
        {'name': 'openai-fast', 'tier': 'anonymous'},
        {'name': 'openai-large', 'tier': 'seed'},
      ]);
      expect(AiModelCatalog.parsePollinations(body), ['openai-fast']);
    });

    test('рабочий алиас openai идёт первым, остальные — запасные', () {
      final body = jsonEncode([
        {
          'name': 'openai-fast',
          'tier': 'anonymous',
          'aliases': ['openai', 'gpt-oss', 'ovh-reasoning'],
        },
        {
          'name': 'locked',
          'tier': 'seed',
          'aliases': ['secret'],
        },
      ]);
      expect(AiModelCatalog.parsePollinations(body), [
        'openai',
        'openai-fast',
        'gpt-oss',
        'ovh-reasoning',
      ]);
    });
  });

  group('Каталог OpenRouter', () {
    test('оставляет только :free, любимые впереди, остальные по контексту', () {
      final body = jsonEncode({
        'data': [
          {'id': 'paid/model', 'context_length': 200000},
          {'id': 'small/free:free', 'context_length': 32000},
          {'id': 'google/gemma-4-31b-it:free', 'context_length': 131072},
          {'id': 'big/free:free', 'context_length': 1000000},
        ],
      });
      expect(AiModelCatalog.parseOpenRouter(body), [
        'google/gemma-4-31b-it:free',
        'big/free:free',
        'small/free:free',
      ]);
    });

    test('каталог без бесплатных моделей — null, а не пустой список', () {
      final body = jsonEncode({
        'data': [
          {'id': 'paid/model', 'context_length': 200000},
        ],
      });
      expect(AiModelCatalog.parseOpenRouter(body), isNull);
      expect(AiModelCatalog.parseOpenRouter('not json'), isNull);
    });
  });

  group('Память о живучести моделей', () {
    test('ответившая модель поднимается наверх', () {
      AiModelHealth.noteOk('Kilo', 'reflection/beam-free');
      expect(AiModelHealth.order('Kilo', ['a/free', 'b/free', 'c/free']), [
        'a/free',
        'b/free',
        'c/free',
      ]);
      expect(
        AiModelHealth.order('Kilo', [
          'a/free',
          'reflection/beam-free',
          'c/free',
        ]),
        ['reflection/beam-free', 'a/free', 'c/free'],
      );
    });

    test('упавшая модель пропускается на 45 минут', () {
      AiModelHealth.noteFail('BlockRun', 'nvidia/minimax-m3.1-flash');
      final order = AiModelHealth.order('BlockRun', [
        'nvidia/minimax-m3.1-flash',
        'nvidia/nemotron-3.5-bolt',
      ]);
      expect(order, ['nvidia/nemotron-3.5-bolt']);
    });

    test('успех снимает прежнюю отметку об отказе', () {
      AiModelHealth.noteFail('Kilo', 'a/free');
      AiModelHealth.noteOk('Kilo', 'a/free');
      expect(AiModelHealth.order('Kilo', ['a/free', 'b/free']), [
        'a/free',
        'b/free',
      ]);
    });

    test('если плохие все — перебор не пустеет', () {
      for (final model in ['a/free', 'b/free']) {
        AiModelHealth.noteFail('Cloudflare', model);
      }
      expect(AiModelHealth.order('Cloudflare', ['a/free', 'b/free']), [
        'a/free',
        'b/free',
      ]);
    });
  });

  group('Кэш каталога', () {
    test('без кэша отдаётся запасной перечень', () {
      expect(
        AiModelCatalog.load(
          'BlockRun',
          fallback: const ['nvidia/nemotron-3.5-bolt'],
          fetch: () async => null,
        ),
        ['nvidia/nemotron-3.5-bolt'],
      );
    });

    test('свежий кэш отдаётся как есть', () async {
      await globalPrefs.setStringList('ai_cat_BlockRun', ['fresh/model']);
      await globalPrefs.setInt(
        'ai_cat_at_BlockRun',
        DateTime.now().millisecondsSinceEpoch,
      );
      expect(
        AiModelCatalog.load(
          'BlockRun',
          fallback: const ['nvidia/nemotron-3.5-bolt'],
          fetch: () async => null,
        ),
        ['fresh/model'],
      );
    });
  });
}
