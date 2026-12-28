import 'dart:convert';

import 'package:agysha/services/ada_address.dart';
import 'package:agysha/services/ada_call_channel.dart';
import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/prefs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Ада пропускает пустое подтверждение и оставляет сам ответ', () {
    final clean = AdaCallChannel.withoutStatusFiller;
    expect(clean('Слышу, слышу!'), isEmpty);
    expect(clean('Слышу слышу. Как прошёл экзамен?'), 'Как прошёл экзамен?');
    expect(clean('Я слышу тебя. Завтра в семь.'), 'Завтра в семь.');
    expect(clean('Слышу шум в записи.'), 'Слышу шум в записи.');
    expect(clean('«Слышу», — повторила она.'), '«Слышу», — повторила она.');
  });

  test('call greetings rotate in each supported language', () {
    for (final (language, count) in [('ru', 1), ('en', 3), ('fr', 3)]) {
      final phrases = List.generate(
        count + 1,
        (index) => AdaCallChannel.opening(language, index),
      );
      expect(phrases.take(count).toSet(), hasLength(count));
      expect(phrases.last, phrases.first);
    }
    expect(AdaCallChannel.opening('ru', 0), AdaCallChannel.gloss);
    expect(AdaCallChannel.opening('other', 0), AdaCallChannel.gloss);
    expect(
      AdaCallChannel.isGloss(
        'привет, это я, глосс для нашей родненькой агуши! '
        'и расставила ударения правильно, я постаралась',
      ),
      isTrue,
    );
    expect(AdaCallChannel.isGloss('Привет! Как твой день?'), isFalse);
  });

  test('локально меняет только обращение к собеседнице', () {
    const raw =
        'Милый, ты был прав. Ты справился! '
        'Привет, **дорогой**! Папа был прав. '
        'Он сказал: «Милый, ты готов?»; код: `ты готов`.';
    expect(
      AdaAddress.repairReply(raw, 'feminine'),
      'Милая, ты была права. Ты справилась! '
      'Привет, **дорогая**! Папа был прав. '
      'Он сказал: «Милый, ты готов?»; код: `ты готов`.',
    );
    expect(AdaAddress.repairReply(raw, 'neutral'), raw);
    expect(AdaAddress.repairReply(raw, null), raw);
    expect(
      AdaAddress.repairReply('Милая, ты готова?', 'masculine'),
      'Милый, ты готов?',
    );
    expect(
      AdaAddress.repairReply('Это дорогой подарок.', 'feminine'),
      'Это дорогой подарок.',
    );
    expect(AdaAddress.statedPreference('Я девушка?'), isNull);
    expect(AdaAddress.statedPreference('Я не девушка.'), isNull);
    expect(
      AdaAddress.statedPreference('Подруга говорит: «Я девушка».'),
      isNull,
    );
  });

  test('неверное обращение исправляется до синтеза первой фразы', () async {
    final played = <String>[];
    final frame = {
      'choices': [
        {
          'delta': {'content': 'Милый, ты был прав. Очень вовремя ты написал.'},
          'finish_reason': 'stop',
        },
      ],
    };
    await readAdaSpeechStreamForTest(
      Stream.value(utf8.encode('data: ${jsonEncode(frame)}\n\n')),
      played.add,
      address: 'feminine',
    );
    expect(played, ['Милая, ты была права.', 'Очень вовремя ты написала.']);
  });

  test('does not present a voice call as typing or text chat', () {
    expect(
      AdaCallChannel.ground(
        'Мы сейчас общаемся только текстом. '
        'Ты здесь пишешь мне в текстовом чате. '
        'Я вижу только текст твоих сообщений, а не голос. '
        'Я могу отвечать здесь только текстом. '
        'Я не слышу твой голос в этом чате. Чем помочь?',
      ),
      'Мы сейчас в голосовом звонке. Ты говоришь со мной голосом. '
      'Я получила расшифровку твоей речи. Я отвечаю голосом в нашем звонке. '
      'Мы в голосовом звонке, твоя фраза дошла. Чем помочь?',
    );
  });

  test('preserves quotes, hypothetical instructions and screen text', () {
    const original =
        '«Ты пишешь мне в чате». '
        'Если ты пишешь в чате, укажи имя получателя. '
        'Я вижу только текст на экране. '
        'Команда: `Я отвечаю только текстом`.';
    expect(AdaCallChannel.ground(original), original);
    const unfinished = 'Пользователь сказал: «Мы сейчас общаемся текстом.';
    expect(AdaCallChannel.ground(unfinished), unfinished);
  });

  test('discards canned reception and connection claims but keeps content', () {
    for (final (raw, expected) in [
      (
        'Да, слышу тебя чисто связь стабильная. Проверь кабель.',
        'Проверь кабель.',
      ),
      ('Слышу тебя чётко, связь стабильна!', ''),
      ('Я на связи. Связь нормальная! Давай начнём.', 'Давай начнём.'),
      ('Со связью всё в порядке. Ответ — пять.', 'Ответ — пять.'),
      (
        'Я слышу тебя хорошо. Связь у нас стабильная. Проверь кабель.',
        'Проверь кабель.',
      ),
      (
        'Проверь кабель. Слышу тебя чисто. Потом перезапусти.',
        'Проверь кабель. Потом перезапусти.',
      ),
      (
        'Если связь стабильная, проблема не в сети.',
        'Если связь стабильная, проблема не в сети.',
      ),
      (
        'Он сказал: «Слышу тебя чисто, связь стабильная».',
        'Он сказал: «Слышу тебя чисто, связь стабильная».',
      ),
      (
        'Проверь, стабильно ли соединение.',
        'Проверь, стабильно ли соединение.',
      ),
    ]) {
      expect(AdaCallChannel.withoutStatusFiller(raw), expected, reason: raw);
    }
  });

  test(
    'spoken first person stays feminine without rewriting the caller or quotes',
    () {
      expect(
        AdaCallChannel.ground(
          'Понял. Я уже проверил. Ты был прав. «Я не смог».',
        ),
        'Поняла. Я уже проверила. Ты был прав. «Я не смог».',
      );
      expect(
        AdaCallChannel.ground('Я не уверен, что ты готов. Я ошибся.'),
        'Я не уверена, что ты готов. Я ошиблась.',
      );
      expect(
        AdaCallChannel.ground('Готов? Ты понял? Он нашёл ключ.'),
        'Готов? Ты понял? Он нашёл ключ.',
      );
    },
  );

  test('plain call-mode questions answer locally without a provider', () async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    for (final question in [
      'Это чат или звонок?',
      'Ты слышишь мой голос?',
      'Как меня слышно?',
      'Связь стабильна?',
      'Почему ты думаешь, что я печатаю в чате?',
      'Я сейчас говорю с тобой голосом.',
    ]) {
      final reply = await AiGuideService.send(
        userText: question,
        history: [],
        languageCode: 'ru',
        spokenReply: true,
      );
      expect(reply, switch (question) {
        'Как меня слышно?' || 'Связь стабильна?' =>
          'Твои слова я разобрала. Качество звука оценить не могу.',
        'Ты слышишь мой голос?' => 'Да, я тебя услышала.',
        _ => 'Да, мы в звонке.',
      }, reason: question);
    }
  });

  test(
    'audio check in written chat does not claim microphone access',
    () async {
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
      final reply = await AiGuideService.send(
        userText: 'Ада, как меня слышно?',
        history: [],
        languageCode: 'ru',
        shareConversation: true,
      );
      expect(reply, startsWith('Текст дошёл.'));
      expect(reply, contains('не получаю звук с микрофона'));
    },
  );

  test('grounding also runs before the first streamed audio chunk', () async {
    final played = <String>[];
    final frame = {
      'choices': [
        {
          'delta': {
            'content':
                'Мы сейчас общаемся только текстом. '
                'На Realme проверь громкость.',
          },
          'finish_reason': 'stop',
        },
      ],
    };
    await readAdaSpeechStreamForTest(
      Stream.value(utf8.encode('data: ${jsonEncode(frame)}\n\n')),
      played.add,
    );
    expect(played, [
      'Мы сейчас в голосовом звонке.',
      'На Realme проверь громкость.',
    ]);
  });
}
