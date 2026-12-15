import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/services/ada_text.dart';
import 'package:agysha/services/ai_guide_service.dart';

/// Утренний отчёт: названия задач и привычек — дословно и в кавычках.
///
/// Регресс из чата: Ада писала «Сегодня в твоем графике Уборка И Стрижка, а
/// также 30 объектов Для Тестов» — без кавычек, с заглавной у союзов и с
/// переписанными названиями. Человек читал искажённые названия своих же дел.
void main() {
  const tasks = ['Уборка', 'Стрижка', '30 объектов для тестов'];
  const habits = ['Гуляй с BIBINT', 'К стене', 'LarafCOSPeditVN'];
  const alarms = ['07:15', '05:25', '22:40', '08:29', '22:39', '10:31'];

  group('План на день', () {
    test('названия в кавычках, по три и с остатком', () {
      final plan = adaMorningPlan(
        ru: true,
        tasks: tasks,
        habits: habits,
        alarmTimes: alarms,
      );
      expect(
        plan,
        'Из открытых задач: «Уборка», «Стрижка» и «30 объектов для тестов».\n'
        'Из привычек на сегодня: «Гуляй с BIBINT», «К стене» и «LarafCOSPeditVN».\n'
        'Будильники заведены на 07:15, 05:25, 22:40 и ещё 3.',
      );
    });

    test('один будильник — «на 07:15», без списка', () {
      final plan = adaMorningPlan(
        ru: true,
        tasks: const [],
        habits: const [],
        alarmTimes: const ['07:15'],
      );
      expect(plan, 'Будильник на 07:15.');
    });

    test('выключенные будильники называются выключенными', () {
      const allOff = [
        '07:15',
        '05:25',
        '22:40',
        '08:29',
        '22:39',
        '10:31',
        '03:49',
        '00:46',
        '14:21',
        '20:56',
      ];
      final plan = adaMorningPlan(
        ru: true,
        tasks: tasks,
        habits: habits,
        alarmTimes: const [],
        disabledAlarmTimes: allOff,
      );
      expect(
        plan,
        'Из открытых задач: «Уборка», «Стрижка» и «30 объектов для тестов».\n'
        'Из привычек на сегодня: «Гуляй с BIBINT», «К стене» и «LarafCOSPeditVN».\n'
        'Будильники выключены: 07:15, 05:25, 22:40 и ещё 7.',
      );
    });

    test('пустые и непустые планы и итоги не выдумывают дела', () {
      expect(
        adaMorningPlan(
          ru: true,
          tasks: const [],
          habits: const [],
          alarmTimes: const [],
        ),
        '',
      );
      for (final (count, expected) in const [
        (1, 'Осталась одна задача.'),
        (2, 'В списке ещё 2 задачи.'),
        (5, 'В списке ещё 5 задач.'),
        (11, 'В списке ещё 11 задач.'),
        (21, 'В списке ещё 21 задача.'),
      ]) {
        expect(
          adaRussianEveningReview(
            done: 1,
            total: 3,
            left: count,
            hasTasks: true,
          ),
          contains('Сегодня по привычкам: 1 из 3. $expected'),
        );
      }
      expect(
        adaRussianEveningReview(done: 0, total: 0, left: 0, hasTasks: false),
        '🌙 Вечерний разбор\n\nКак прошёл твой день?',
      );
    });

    test('длинный список задач сворачивается в «и ещё N»', () {
      final many = List.generate(30, (i) => 'Задача ${i + 1}');
      final plan = adaMorningPlan(
        ru: true,
        tasks: many,
        habits: const [],
        alarmTimes: const [],
      );
      expect(
        plan,
        'Из открытых задач: «Задача 1», «Задача 2», «Задача 3» и ещё 27.',
      );
    });
  });

  group('Кавычки и регистр в тексте модели', () {
    test('имена оборачиваются в кавычки дословно', () {
      final out = quoteKnownNames(
        'Сегодня в твоем графике Уборка И Стрижка, а также 30 объектов Для Тестов.',
        tasks,
      );
      expect(
        out,
        'Сегодня в твоем графике «Уборка» И «Стрижка», а также '
        '«30 объектов для тестов».',
      );
    });

    test('служебные слова внутри фразы — со строчной', () {
      expect(lowerStrayCapitals('Уборка И Стрижка'), 'Уборка и Стрижка');
      expect(lowerStrayCapitals('Гуляй С BIBINT'), 'Гуляй с BIBINT');
      expect(
        lowerStrayCapitals('К стене И LarafCOSPeditVN'),
        'К стене и LarafCOSPeditVN',
      );
    });

    test('начало предложения заглавную сохраняет', () {
      expect(lowerStrayCapitals('И вот так.'), 'И вот так.');
      expect(lowerStrayCapitals('Готово. И ещё шаг.'), 'Готово. И ещё шаг.');
    });

    test('уже взятое в кавычки не оборачивается второй раз', () {
      expect(
        quoteKnownNames('Сделай «Уборку» и «Стрижку».', const [
          'Уборка',
          'Стрижка',
        ]),
        'Сделай «Уборку» и «Стрижку».',
      );
    });

    test('обычный текст без имён не меняется', () {
      const clean = 'Доброе утро! Сегодня отличный день для маленького шага.';
      expect(quoteKnownNames(clean, const <String>[]), clean);
      expect(lowerStrayCapitals(clean), clean);
    });
  });

  group('Склеенные слова', () {
    test('разделяются, когда обе половины — известные слова', () {
      expect(splitGluedWords('сегодняснова'), 'сегодня снова');
      expect(splitGluedWords('всёравно'), 'всё равно');
      expect(splitGluedWords('потомучто'), 'потому что');
      expect(splitGluedWords('простотак'), 'просто так');
    });

    test('обычные слова не рвутся', () {
      for (final word in ['колибри', 'сегодняшний', 'простоять', 'надоем']) {
        expect(splitGluedWords(word), word);
      }
    });

    test('причёсывание отчёта разделяет склейку', () {
      expect(polishAdaText('сегодняснова за дело'), 'Сегодня снова за дело.');
    });
  });

  test('системный промпт требует живой язык и запрещает заглавные в слове', () {
    final prompt = AiGuideService.systemPrompt('ru');
    expect(prompt, contains('ЖИВОЙ СОВРЕМЕННЫЙ РУССКИЙ'));
    expect(prompt, contains('РЕГИСТР'));
  });
}
