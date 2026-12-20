import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/prefs.dart';

/// Промпт Ады — то, что реально уходит в бесплатные модели. Слабые модели
/// «тупеют» не сами по себе: они пересказывают вопрос, повторяют мысль и
/// выдумывают функции приложения. Эти правила должны быть в промпте всегда.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory fakeDocuments;

  setUpAll(() {
    fakeDocuments = Directory.systemTemp.createTempSync('ada-prompt-test');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => fakeDocuments.path,
    );
  });

  tearDownAll(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    await fakeDocuments.delete(recursive: true);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
  });

  test(
    'Ада описывает свои возможности от первого лица и меняет пример',
    () async {
      const question = AiMessage(isUser: true, text: 'Что ты умеешь?');
      final history = <AiMessage>[];
      final replies = <String>{};
      for (var i = 0; i < 3; i++) {
        final reply = await AiGuideService.send(
          userText: question.text,
          history: history,
          languageCode: 'ru',
        );
        expect(reply, startsWith('Я '));
        expect(reply, contains('будильник'));
        expect(replies.add(reply), isTrue);
        history.addAll([question, AiMessage(isUser: false, text: reply)]);
      }
      expect(AiGuideService.systemPrompt('ru'), contains('от первого лица'));
    },
  );

  test('замечание с опечатками относится к предыдущему ответу Ады', () async {
    for (final (source, corrected) in [
      (
        'Приводит в порядок хаос: создаём задачи, будильники или привычки.',
        'привожу',
      ),
      ('Доводит дела до конца.', 'довожу'),
    ]) {
      final reply = await AiGuideService.send(
        userText: 'негрвмотная тф',
        history: [
          const AiMessage(isUser: true, text: 'что ты умеешь'),
          AiMessage(isUser: false, text: source),
        ],
        languageCode: 'ru',
      );
      expect(reply, contains(corrected));
      expect(reply, isNot(contains('по делу')));
    }
  });

  test('в промпте есть блок качества и правила против «воды»', () {
    final prompt = AiGuideService.systemPrompt('ru');
    expect(prompt, contains('КАЧЕСТВО'));
    expect(prompt, contains('не пересказывай сообщение'));
    expect(prompt, contains('Не выдумывай разделы'));
    expect(prompt, contains('Не больше одного вопроса'));
    expect(prompt, contains('обрыв на полуслове'));
  });

  test(
    'промпт отвечает на целую реплику и сохраняет контекст ролевой сцены',
    () {
      final prompt = AiGuideService.systemPrompt('ru');
      expect(
        prompt,
        contains('ответь на все явно высказанные части сообщения'),
      );
      expect(prompt, contains('Привет, ты меня слышишь?'));
      expect(prompt, contains('Привет! Я на связи.'));
      expect(prompt, contains('если получила только текст'));
      expect(prompt, contains('продолжай сюжет с учётом прошлых реплик'));
      expect(prompt, contains('продолжи безопасную часть сцены'));
      for (final lang in ['ru', 'fr', 'en']) {
        final free = freePromptForTest('Привет, ты меня слышишь?', lang);
        expect(free, contains('приветствие и проверку связи'));
        expect(free, contains('с учётом прошлых реплик'));
        expect(free, contains('продолжи безопасную часть'));
        expect(free, endsWith('Привет, ты меня слышишь?'));
      }
    },
  );

  test('промпты подхватывают рофлы, не принимая сарказм за команду', () {
    final prompt = AiGuideService.systemPrompt('ru');
    expect(prompt, contains('подхвати шутку короткой живой репликой'));
    expect(prompt, contains('Сарказм сам по себе не команда'));
    expect(prompt, contains('уточни перед действием'));
    for (final lang in ['ru', 'fr', 'en']) {
      final free = freePromptForTest('Ну всё, мем дня', lang);
      expect(free, contains('Подхватывай безобидные мемы'));
      expect(free, contains('Сарказм не команда'));
      expect(free, endsWith('Ну всё, мем дня'));
    }
  });

  test('Ада не обрезает слова и завершает простые фразы', () {
    expect(AiGuideService.cleanAnswerText('Приве!'), 'Привет!');
    expect(AiGuideService.cleanAnswerText('слышу'), 'Слышу.');
    expect(
      AiGuideService.cleanAnswerText('Привет, как дела?'),
      'Привет, как дела?',
    );
    final intro = List.filled(8, 'Я остаюсь рядом.').join(' ');
    final text = '$intro Сегодня будет хороший вечер';
    expect(AiGuideService.cleanAnswerText(text), '$text.');
    expect(
      AiGuideService.cleanAnswerText('Команда: `приве`'),
      'Команда: `приве`',
    );
  });

  test('Ада согласует числительные в чате и звонке', () {
    for (final (raw, expected) in [
      ('Вернусь через 3 дней.', 'Вернусь через 3 дня.'),
      ('Вернусь через 12 дня.', 'Вернусь через 12 дней.'),
      ('Вернусь через 21 дней.', 'Вернусь через 21 день.'),
      ('Я подожду в течение 3 дня.', 'Я подожду в течение 3 дней.'),
      ('Успею в течение 1 дней.', 'Успею в течение 1 дня.'),
      ('Вернусь через 1 минуты.', 'Вернусь через 1 минуту.'),
      ('На 2 день стало лучше.', 'На 2 день стало лучше.'),
      ('Это займёт около 2 час.', 'Это займёт около 2 часов.'),
      ('Осталось не более 3 дней.', 'Осталось не более 3 дней.'),
      ('Осталось 3 дней.', 'Осталось 3 дня.'),
      ('Остаётся 1 минута.', 'Остаётся 1 минута.'),
      ('Жду ответ уже 3 недели.', 'Жду ответ уже 3 недели.'),
      ('Поставь на 3 дней.', 'Поставь на 3 дня.'),
      ('Проверю после 21 день.', 'Проверю после 21 дня.'),
      ('Меньше 3 дней осталось.', 'Меньше 3 дней осталось.'),
      ('Приблизительно через 1,5 дня.', 'Приблизительно через 1,5 дня.'),
      ('Пример: «через 3 дней».', 'Пример: «через 3 дней».'),
      ('Пример: `через 3 дней`.', 'Пример: `через 3 дней`.'),
    ]) {
      expect(AiGuideService.cleanAnswerText(raw), expected, reason: raw);
    }
  });

  test('в полном и резервном промптах у Ады живой тон без давления', () {
    for (final spoken in [false, true]) {
      final full = AiGuideService.systemPrompt('ru', spokenReply: spoken);
      for (final prompt in [
        full,
        freePromptForTest('Улыбнись', 'ru', spokenReply: spoken),
      ]) {
        expect(prompt, contains('Подхвати деталь'));
        if (!spoken) {
          expect(prompt, contains('лёгкий флирт — только в ответ'));
        }
        expect(prompt, contains('без давления и откровенных сцен'));
        expect(prompt, contains('через 3 дня'));
        expect(prompt, contains('в течение 3 дней'));
        if (spoken) {
          expect(prompt, contains('на шутку ответь с юмором'));
          expect(prompt, contains('когда тяжело — мягче'));
          expect(prompt, contains('один конкретный следующий шаг'));
        }
      }
    }
  });

  test('характер уровня Grok: своё мнение, без морализаторства', () {
    final prompt = AiGuideService.systemPrompt('ru');
    expect(prompt, contains('ХАРАКТЕР'));
    expect(prompt, contains('Никакого морализаторства'));
    expect(prompt, contains('Не поддакивай ради вежливости'));
    expect(prompt, contains('с панчем'));
    // Пошлый, тёплый тон подружки не должен пострадать от правки.
    expect(prompt, contains('ГОРЯЧАЯ ПОДРУЖКА'));
    expect(prompt, contains('флиртуй'));
  });

  test('стиль уровня Grok: вывод первым, без канцелярита и списков', () {
    final prompt = AiGuideService.systemPrompt('ru');
    expect(prompt, contains('СТИЛЬ GROK'));
    expect(prompt, contains('Сначала ВЫВОД'));
    expect(prompt, contains('зависит от ситуации'));
    expect(prompt, contains('ОДИН конкретный шаг'));
    expect(prompt, contains('ноль канцелярита'));
  });

  test('в промпте запрещены дежурные фразы и обрубки', () {
    final prompt = AiGuideService.systemPrompt('ru');
    expect(prompt, contains('БЕЗ ШАБЛОНОВ'));
    expect(prompt, contains('Ready to assist'));
    expect(prompt, contains('с ЗАГЛАВНОЙ буквы'));
  });

  test('живая фраза со словом ready не вырезается как служебка', () {
    final cleaned = AiGuideService.cleanAnswerText(
      'Ready to assist — милый, я уже рядом.\n'
      'status: ok\n'
      'Будильник на 7 утра поставлен.',
    );
    // Раньше строка, начинавшаяся с «ready», исчезала целиком.
    expect(cleaned, contains('Ready to assist'));
    expect(cleaned, isNot(contains('status: ok')));
    expect(cleaned, contains('Будильник на 7 утра поставлен.'));
  });

  test('опечатки Ады исправляются до показа', () {
    final cleaned = AiGuideService.cleanAnswerText(
      'Милый, я сидю дома и жду тебя. Прийду через десять минут.',
    );
    expect(cleaned, contains('сижу'));
    expect(cleaned, isNot(contains('сидю')));
    expect(cleaned.toLowerCase(), contains('приду'));
    expect(cleaned, isNot(contains('прийду')));
  });

  test('суржик и «радая» исправляются до показа', () {
    final cleaned = AiGuideService.cleanAnswerText(
      'Я радая тебе, дуже скучала. Привіт, як справи?',
    );
    expect(cleaned, contains('рада тебе'));
    expect(cleaned, isNot(contains('радая')));
    expect(cleaned, contains('очень'));
    expect(cleaned, isNot(contains('дуже')));
    expect(cleaned, contains('Привет'));
    expect(cleaned, isNot(contains('Привіт')));
  });

  test('женский род Ады: «я рад» превращается в «я рада»', () {
    final cleaned = AiGuideService.cleanAnswerText(
      'Я рад тебе помочь, очень рад тебя видеть.',
    );
    expect(cleaned, contains('Я рада тебе помочь'));
    expect(cleaned, contains('очень рада тебя видеть'));
    expect(cleaned, isNot(contains('рад тебе')));
  });

  test('в промпте есть словарь частых ошибок', () {
    final prompt = AiGuideService.systemPrompt('ru');
    expect(prompt, contains('сидю'));
    expect(prompt, contains('сижу'));
    expect(prompt, contains('ОРФОГРАФИЯ'));
  });

  test('жёсткое требование русского языка сохранено', () {
    final prompt = AiGuideService.systemPrompt('ru');
    expect(prompt, contains('ТОЛЬКО НА РУССКОМ'));
    // Служебные секции запрещены и не должны встречаться как заголовок.
    expect(prompt, isNot(contains('\n### ')));
  });

  test('бредовое «я йду тебе 2932 песни» не показывается', () {
    expect(
      AiGuideService.looksLikeNonsense('Милый, я йду тебе 2932 песни'),
      isTrue,
    );
    expect(
      AiGuideService.looksLikeNonsense('Я уже купила тебе 120 роз, встречай'),
      isTrue,
    );
  });

  test('честные числа из данных пользователя не режутся', () {
    expect(
      AiGuideService.looksLikeNonsense('У тебя 120 сообщений в чате с Адой'),
      isFalse,
    );
    expect(
      AiGuideService.looksLikeNonsense(
        'Сегодня 300 шагов и 4 привычки закрыто',
      ),
      isFalse,
    );
  });

  test('анти-бред есть и в коротком промпте бесплатных моделей', () {
    final src = File(
      'lib/services/ai_guide_service_providers.dart',
    ).readAsStringSync();
    expect(src, contains('я иду тебе 2932 песни'));
    expect(src, contains('Не называй случайные большие числа'));
  });

  test('Pollinations сначала GET: он не упирается в лимит POST', () {
    final src = File(
      'lib/services/ai_guide_service_providers.dart',
    ).readAsStringSync();
    final fn = src.indexOf('Future<String> _sendPollinations(');
    expect(fn, greaterThan(0));
    final body = src.substring(fn);
    final get = body.indexOf('.get(');
    final post = body.indexOf('.post(');
    expect(get, greaterThan(0));
    expect(post, greaterThan(0));
    // GET-маршрут стоит ПЕРВЫМ, POST — только запасной.
    expect(get, lessThan(post));
    expect(body, contains('_flatPollinationsPrompt('));
  });

  test('Pollinations не шлёт мёртвый параметр model', () {
    final src = File(
      'lib/services/ai_guide_service_providers.dart',
    ).readAsStringSync();
    final start = src.indexOf('Future<String> _sendPollinations(');
    final end = src.indexOf('/// AI Horde — асинхронный', start);
    expect(start, greaterThan(0));
    expect(end, greaterThan(start));
    final body = src.substring(start, end);
    // 20.12.2026 анонимные алиасы (openai-fast, openai, ...) сервер
    // отвергает с 400 «Invalid model or alias»; без параметра model
    // отвечает штатно и GET, и POST.
    expect(body, isNot(contains('?model=')));
    expect(body, isNot(contains('&model=')));
    expect(body, isNot(contains("'model':")));
    expect(body, contains('?referrer=agysha'));
  });

  test('Kilo Gateway идёт в цепочке первым, Horde — последним', () {
    // Kilo без ключа отдаёт 12 бесплатных моделей и держит ~200 запросов в
    // час на IP, Pollinations — лучшую модель, но один ответ в 45 секунд,
    // BlockRun — занятую чужую ёмкость, Horde — очередь. Порядок обязан
    // отражать эту живучесть, иначе Ада тратит бюджет на мёртвые попытки.
    final src = File('lib/services/ai_guide_service.dart').readAsStringSync();
    // Порядок ищем только внутри самой цепочки: имена провайдеров
    // встречаются и в _knownProviders выше по файлу.
    final chain = src.indexOf('final providers = <(String, int,');
    expect(chain, greaterThan(0), reason: 'цепочка провайдеров не найдена');
    final kilo = src.indexOf("'Kilo',", chain);
    expect(kilo, greaterThan(chain), reason: 'Kilo пропал из цепочки');
    for (final later in [
      "'Pollinations',",
      "'BlockRun',",
      "'Cloudflare',",
      "'AI Horde',",
    ]) {
      expect(
        src.indexOf(later, chain),
        greaterThan(kilo),
        reason: '$later должен идти после Kilo',
      );
    }
    // Выпиленные каналы не должны вернуться в цепочку.
    for (final gone in ["'LLM7',", "'OVHcloud',"]) {
      expect(src.indexOf(gone, chain), -1, reason: '$gone больше не в цепочке');
    }
  });

  test('Cloudflare работает через WebSocket плейграунда, без ключа', () {
    final src = File(
      'lib/services/ai_guide_service_providers.dart',
    ).readAsStringSync();
    // Канал неофициальный: если Cloudflare прикроет песочницу, провайдер
    // просто упадёт в кулдаун — но URL и протокол должны быть на месте.
    expect(
      src,
      contains('wss://playground.ai.cloudflare.com/agents/playground'),
    );
    expect(src, contains("'cf_agent_use_chat_request'"));
    expect(src, contains('@cf/openai/gpt-oss-120b'));
    // Ключа тут нет и быть не может: только Origin песочницы.
    expect(src, contains("'Origin': 'https://playground.ai.cloudflare.com'"));
  });

  test('BlockRun перебирает бесплатные модели NVIDIA и чтит подмену', () {
    final src = File(
      'lib/services/ai_guide_service_providers.dart',
    ).readAsStringSync();
    expect(src, contains('https://blockrun.ai/api/v1/chat/completions'));
    expect(src, contains("'nvidia/nemotron-3-super-120b'"));
    // Шлюз отвечает моделью, которая реально обслужила запрос.
    expect(
      src,
      contains("AiGuideService._noteModelWith('BlockRun', answer.model)"),
    );
    // Список моделей — из каталога, а не зашит: ёмкость у них снимают.
    expect(src, contains('AiModelCatalog.blockRun'));
  });

  test('Agnes перебирает актуальные модели, а не удалённую 2.0', () {
    // С рабочим ключом Agnes отвечал ошибкой: модели agnes-2.0-flash больше
    // нет в каталоге, и запрос падал, после чего цепочка уходила на
    // бесплатные модели. Теперь модель перебирается из списка.
    final src = File(
      'lib/services/ai_guide_service_providers.dart',
    ).readAsStringSync();
    expect(src, contains("'agnes-3.0-flash'"));
    expect(src, contains('for (final model in _agnesModels)'));
    expect(
      RegExp(r"'agnes-2\.0-flash'").hasMatch(src),
      isFalse,
      reason: 'удалённой модели не должно быть в списке',
    );
  });

  test('Пустое приветствие при веб-поиске заменяется сводкой', () {
    // «Поищи про акул» → «Привет! Чем помочь?» — веб-выдача была, а ответ
    // терялся. Такой ответ считаем не-ответом.
    expect(
      AiGuideService.isJustGreetingForTest('Привет! Чем я могу помочь?'),
      isTrue,
    );
    expect(
      AiGuideService.isJustGreetingForTest('Hello! How can I help?'),
      isTrue,
    );
    // Ответ с конкретикой не трогаем.
    expect(
      AiGuideService.isJustGreetingForTest(
        'Привет! Акулы — хрящевые рыбы, известно около 530 видов.',
      ),
      isFalse,
    );
    expect(
      AiGuideService.isJustGreetingForTest('Акулы бывают 5-6 метров длиной.'),
      isFalse,
    );
  });

  test('GET-промпт Pollinations схлопывается в одну строку', () {
    // Перевод строки в пути URL ломает маршрут: сервер отдаёт 404, и с
    // включённым веб-поиском (многострочный промпт) Ада не отвечала.
    const raw =
        'Ты Ада.\n\nВЫДЕРЖКИ:\n1. Кофе бодрит [healthline.com]\n\n'
        'Вопрос: расскажи про кофе';
    final flat = AiGuideService.flattenForUrl(raw);
    expect(flat.contains('\n'), isFalse);
    expect(flat.contains('  '), isFalse);
    expect(flat, contains('Ты Ада.'));
    expect(flat, contains('Вопрос: расскажи про кофе'));
  });

  test('длинный промпт с веб-выдачей сохраняет вопрос в хвосте', () {
    // С веб-поиском вопрос стоит в конце: голова на 260 символов + хвост.
    // Раньше резали первые 500 — модель видела только выдержки и здоровалась.
    final excerpts = List.filled(
      20,
      'Выдержка из статьи про акул и океан.',
    ).join(' ');
    final question = 'Чем питаются акулы и сколько видов живёт в тёплых морях?';
    final prompt = freePromptForTest('$excerpts\n\n$question', 'ru');
    expect(prompt, contains(question));
    // Голова вопроса (260) + хвост с самим вопросом (300), плюс инструкции.
    expect(prompt.length, lessThan(2000));
  });

  test('Аде разрешено огрызаться и подстраиваться под речь', () {
    // Системный промпт до бесплатных провайдеров доезжает не всегда, поэтому
    // тон задан и в коротком промпте — иначе на Kilo/Pollinations Ада снова
    // становилась вежливой справочной.
    final short = freePromptForTest('братан, как дела?', 'ru');
    expect(short, contains('огрызнись'));
    expect(short, contains('выругаться'));
    expect(short, contains('Коротко у него'));
  });

  test('тон берётся из последнего сообщения, а не из старой обиды', () {
    // Друг мог ругаться пять реплик назад и уже перешёл на тёплый тон.
    // Раньше Ада продолжала грубить, потому что видела мат во всей истории.
    AiGuideService.rememberUserStyle(<String>[
      'ты дурак',
      'как дела, солнышко?',
    ]);
    final friendly = AiGuideService.styleSectionForTesting();
    expect(friendly, contains('в ПОСЛЕДНЕМ сообщении грубости нет'));
    expect(friendly, isNot(contains('ОН(А) ТОЛЬКО ЧТО ГРУБИТ')));

    // Ласковое сообщение с шутливым «бесишь» — не повод огрызаться.
    AiGuideService.rememberUserStyle(<String>['ты бесишь, но я тебя люблю']);
    final playful = AiGuideService.styleSectionForTesting();
    expect(playful, contains('в ПОСЛЕДНЕМ сообщении грубости нет'));
    expect(playful, isNot(contains('ОН(А) ТОЛЬКО ЧТО ГРУБИТ')));

    // Отрицание — тоже не оскорбление.
    AiGuideService.rememberUserStyle(<String>['ты не дурак, всё нормально']);
    final denied = AiGuideService.styleSectionForTesting();
    expect(denied, contains('в ПОСЛЕДНЕМ сообщении грубости нет'));

    AiGuideService.rememberUserStyle(<String>[
      'как дела, солнышко?',
      'ты дурак',
    ]);
    final angry = AiGuideService.styleSectionForTesting();
    expect(angry, contains('ОН(А) ТОЛЬКО ЧТО ГРУБИТ'));
    expect(angry, isNot(contains('в ПОСЛЕДНЕМ сообщении грубости нет')));
    // Заготовленных реплик в промпте больше нет — только указание
    // сформулировать ответ самому.
    expect(angry, isNot(contains('КРЕПКИЕ ОБОРОТЫ')));
  });

  test('списки в ответе выравниваются в аккуратные строки', () {
    final cleaned = AiGuideService.cleanAnswerText(
      'План на вечер:\n- выключить ноутбук\n\n- налить чай\n2) позвонить другу',
    );
    expect(
      cleaned,
      'План на вечер:\n\n• Выключить ноутбук\n• Налить чай\n2. Позвонить другу',
    );

    // Пункты, склеенные в одну строку, разносятся по строкам.
    expect(
      AiGuideService.cleanAnswerText('1. попить воды 2. открыть окно'),
      '1. Попить воды\n2. Открыть окно',
    );

    // Проза без списка не меняется по структуре.
    expect(
      AiGuideService.cleanAnswerText(
        'Я рядом. Давай просто выдохнем вместе, без планов.',
      ),
      'Я рядом. Давай просто выдохнем вместе, без планов.',
    );
  });

  test('в чате остаются живые тире и пункты, команды не меняются', () {
    expect(
      AiGuideService.cleanAnswerText(
        'У меня два варианта: • чай - если хочется тепла • кофе - если хочется бодрости',
      ),
      'У меня два варианта:\n\n• Чай — если хочется тепла\n• Кофе — если хочется бодрости',
    );
    expect(
      AiGuideService.cleanAnswerText(
        'Посчитай 7 - 2. Формат: `слово - слово`.',
      ),
      'Посчитай 7 - 2. Формат: `слово - слово`.',
    );
    for (final prompt in [
      AiGuideService.systemPrompt('ru'),
      freePromptForTest('Дай варианты', 'ru'),
    ]) {
      expect(prompt, contains('длинное тире «—»'));
      expect(prompt, contains('«•» с новой строки'));
    }
  });

  test('выразительный чат сохраняет эмодзи и точный код', () {
    const code =
        '```sh\n# локальный комментарий\n'
        'printf "начало - конец 💛\\n"\n  echo "• в строке"\n```';
    final cleaned = AiGuideService.cleanAnswerText(
      'Два варианта ☕: ▪ чай - чтобы согреться ◦ кофе - чтобы взбодриться ✨'
      '\n\nКод: `приве - дом`\n$code',
    );
    expect(
      cleaned,
      startsWith(
        'Два варианта ☕:\n\n• Чай — чтобы согреться\n'
        '• Кофе — чтобы взбодриться ✨',
      ),
    );
    expect(cleaned, contains('`приве - дом`'));
    expect(cleaned, endsWith(code));
    expect(AiGuideService.cleanAnswerText('Угу'), 'Угу.');
  });

  test('основная и запасная модели украшают чат, но не речь', () {
    for (final prompt in [
      AiGuideService.systemPrompt('ru'),
      freePromptForTest('Дай варианты', 'ru'),
    ]) {
      expect(prompt, contains('1–3 уместных'));
      expect(prompt, contains('эмодзи'));
      expect(prompt, contains('номера'));
    }
    final call = freePromptForTest('Дай варианты', 'ru', spokenReply: true);
    expect(call, contains('без эмодзи, списков'));
    expect(call, isNot(contains('1–3 уместных')));
  });

  test('голосовой и текстовый запрос передают реальный канал отдельно', () {
    const phrase = 'Я говорю с тобой голосом. Ты меня слышишь?';
    final chat = providerMessagesForTest(phrase, [], spokenReply: false);
    final call = providerMessagesForTest(phrase, [], spokenReply: true);
    expect(chat.first['content'], contains('Сейчас письменный чат'));
    expect(call.first['content'], contains('Сейчас идёт голосовой звонок'));
    expect(call.first['content'], contains('ты получаешь расшифровку'));
    expect(call.first['content'], contains('ответ озвучивается'));
    expect(
      call.first['content'],
      contains('не утверждай, что получаешь звук напрямую'),
    );
    expect(call.first['content'], isNot(contains('1–3 уместных эмодзи')));
    expect(call.last, {'role': 'user', 'content': phrase});
    expect(chat.last, call.last);
    for (final prompt in [
      freePromptForTest(phrase, 'ru', spokenReply: true),
      flatPollinationsPromptForTest(
        '${List.filled(260, 'выдержка').join(' ')} $phrase',
        List.generate(
          15,
          (i) => AiMessage(
            isUser: i.isEven,
            text: List.filled(20, 'прошлая реплика').join(' '),
            ts: i,
          ),
        ),
        spokenReply: true,
      ),
    ]) {
      expect(prompt, contains('Сейчас идёт голосовой звонок'));
      expect(prompt, contains('ты получаешь расшифровку'));
      expect(prompt, endsWith(phrase));
      expect(prompt.length, lessThan(2000));
    }
  });

  test(
    'явный род обращения из звонка сохраняется, меняется и сбрасывается',
    () async {
      Future<String> sendAddress(String userText, {bool call = false}) =>
          AiGuideService.send(
            userText: userText,
            history: [],
            languageCode: 'ru',
            spokenReply: call,
          );
      expect(
        (await sendAddress('Ада, НАЗЫВАЙ МЕНЯ В ЖЕНСКОМ РОДЕ!', call: true)),
        'Поняла. Буду обращаться к тебе в женском роде.',
      );
      for (final call in [true, false]) {
        final prompt =
            providerMessagesForTest('Я справилась?', [
                  AiMessage(
                    isUser: false,
                    text: 'Ты молодец, ты готов!',
                    ts: 1,
                  ),
                ], spokenReply: call).first['content']
                as String;
        expect(prompt, contains('К собеседнице обращайся'));
        expect(prompt, contains('ты сказала'));
        expect(prompt, contains('О себе Ада всегда говорит в женском роде'));
        expect(
          freePromptForTest('Я справилась?', 'ru', spokenReply: call),
          contains('ты готова'),
        );
      }
      expect(
        await sendAddress('Обращайся ко мне в мужском роде.'),
        'Поняла. Буду обращаться к тебе в мужском роде.',
      );
      expect(AiGuideService.systemPrompt('ru'), contains('ты сказал'));
      expect(
        await sendAddress('Ада, сбрось род обращения', call: true),
        'Поняла, сбросила прежнее обращение.',
      );
      expect(AiGuideService.systemPrompt('ru'), contains('Не угадывай род'));
      expect(globalPrefs.getString('ada_address_grammar'), 'neutral');
    },
  );

  test('самоописание сохраняется без сети и не отменяет явный выбор', () async {
    Future<String> sendAddress(String text, {bool call = false}) =>
        AiGuideService.send(
          userText: text,
          history: [],
          languageCode: 'ru',
          shareConversation: true,
          spokenReply: call,
        );
    expect(
      await sendAddress('Ада, я девушка.', call: true),
      'Поняла. Буду обращаться к тебе в женском роде.',
    );
    expect(AiGuideService.systemPrompt('ru'), contains('ты готова'));
    expect(
      await sendAddress('Можешь называть меня в мужском роде?'),
      'Поняла. Буду обращаться к тебе в мужском роде.',
    );
    expect(globalPrefs.getString('ada_address_grammar'), 'masculine');
  });

  test('восстанавливает из истории только обращение самого пользователя', () {
    final history = [
      AiMessage(isUser: true, text: 'Ада, я девушка.', ts: 5),
      AiMessage(isUser: false, text: 'Называй меня в мужском роде.', ts: 11),
      AiMessage(isUser: true, text: '«Я парень», сказал герой.', ts: 17),
    ];
    expect(AiGuideService.addressFromHistory(history), 'feminine');
    expect(
      AiGuideService.addressFromHistory([
        AiMessage(isUser: true, text: 'Сбрось род обращения!', ts: 22),
        ...history,
      ]),
      'neutral',
    );
  });

  test(
    'обычная проверка связи подтверждает голос без сети и без сырых аудио',
    () async {
      expect(
        await AiGuideService.send(
          userText: 'Привет, Ада, я говорю с тобой голосом. Ты меня слышишь?',
          history: [],
          languageCode: 'ru',
          spokenReply: true,
        ),
        'Привет! Да, мы в звонке. Последняя фраза распозналась, '
        'а качество звука и стабильность связи я не измеряю.',
      );
    },
  );

  test('звонок сохраняет характер и только свежие реплики при длинном GET', () {
    final previous = [
      for (var i = 0; i < 20; i++)
        AiMessage(
          isUser: i.isEven,
          text: 'старая реплика $i ${List.filled(90, 'слово').join(' ')}',
        ),
      AiMessage(isUser: true, text: 'Я выбрала маршрут к озеру.'),
      AiMessage(isUser: false, text: 'Помню: к озеру.'),
    ];
    const current = 'А сколько идти по этому маршруту?';
    final rich = providerMessagesForTest(current, previous, spokenReply: true);
    final text = providerMessagesForTest(current, previous, spokenReply: false);
    final limited = flatPollinationsPromptForTest(
      current,
      previous,
      spokenReply: true,
    );
    for (final prompt in [rich.first['content'] as String, limited]) {
      expect(prompt, contains('тёплая, внимательная, с живой реакцией'));
      expect(prompt, contains('обрадуйся конкретной детали'));
      expect(prompt, contains('один конкретный следующий шаг'));
      expect(prompt, contains('не выдавай себя за человека'));
      expect(prompt, contains('не переспрашивай то, что уже известно'));
      expect(prompt, isNot(contains('Жирный, курсив и код допустимы')));
    }
    expect(text.first['content'], isNot(contains('ГОЛОС АДЫ:')));
    expect(limited, contains('Я выбрала маршрут к озеру.'));
    expect(limited, contains('Ада: Помню: к озеру.'));
    expect(limited, isNot(contains('старая реплика 0 ')));
    expect(limited, endsWith(current));
    expect(limited.length, lessThan(2000));
    expect(rich[rich.length - 2]['content'], 'Помню: к озеру.');
    for (final (locale, wording) in [
      ('ru', 'Отвечай на русском'),
      ('fr', 'Réponds en russe'),
      ('en', 'Answer in Russian'),
    ]) {
      expect(
        freePromptForTest(current, locale, spokenReply: true),
        contains(wording),
      );
    }
  });

  test('сокращение промпта звонка не режет символ пополам', () {
    final text =
        '${List.filled(179, 'я').join()}'
        '🎧${List.filled(250, 'а').join()}'
        '🌙${List.filled(349, 'ю').join()}';
    final prompt = flatPollinationsPromptForTest(text, [
      AiMessage(isUser: false, text: '${List.filled(148, 'а').join()}🎧 Мир.'),
    ], spokenReply: true);
    expect(() => Uri.encodeComponent(prompt), returnsNormally);
    expect(prompt, endsWith(List.filled(349, 'ю').join()));
    expect(prompt.length, lessThan(2000));
  });

  test('промпт Ады учит поддержке и аккуратным спискам', () {
    final p = AiGuideService.systemPrompt('ru');
    expect(p, contains('ПОДДЕРЖКА В ТРУДНЫЙ МОМЕНТ'));
    expect(p, contains('не выдавай план'));
    expect(p, contains('СПИСКИ:'));
    expect(p, contains('не начинай каждый пункт с эмодзи'));
    final free = freePromptForTest('мне плохо', 'ru');
    expect(free, contains('назови его чувство'));
    expect(free, contains('2-4 пункта'));
  });
}
