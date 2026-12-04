import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/prefs.dart';

/// Саморазвитие Ады на лайках: каждый новый лайкнутый ответ — урок, из
/// которого Ада обобщает свой голос. Уроки переживают снятие лайка, а
/// обобщение попадает в системный промпт.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
  });

  test('без лайков саморазвития нет: пустая вставка и нулевой уровень', () {
    expect(AiGuideService.growthSectionForTesting(), isEmpty);
    expect(AiGuideService.growthLessonsForTesting(), 0);
    expect(AiGuideService.growthLevel(), 0);
  });

  test('первый лайк — первый урок: короткий тёплый голос без эмодзи', () {
    AiGuideService.rememberLikedPattern('Солнышко, ты справишься. Я рядом.');

    expect(AiGuideService.growthLessonsForTesting(), 1);
    expect(AiGuideService.growthLevel(), 1);

    final section = AiGuideService.growthSectionForTesting();
    expect(section, contains('САМОРАЗВИТИЕ'));
    expect(section, contains('уровень 1/5'));
    expect(section, contains('выучено 1'));
    expect(section, contains('коротко'));
    expect(section, contains('Без эмодзи'));
    expect(section, contains('Тепло'));
    // Один образец — ещё не правило.
    expect(section, contains('Образцов пока мало'));
    // Сырые ответы в обобщение не переписываются дословно.
    expect(section, isNot(contains('Солнышко, ты справишься')));
  });

  test('три разных лайка поднимают уровень, повторный — нет', () {
    const answers = [
      'Держись 🙂',
      'Ты уже сделал больше, чем думаешь 🙂',
      'Я горжусь тобой, милый 🙂',
    ];
    for (final a in answers) {
      AiGuideService.rememberLikedPattern(a);
    }
    expect(AiGuideService.growthLessonsForTesting(), 3);
    expect(AiGuideService.growthLevel(), 2);

    // Тот же ответ повторно (лайк уже стоял) опыт не накручивает.
    AiGuideService.rememberLikedPattern(answers.first);
    expect(AiGuideService.growthLessonsForTesting(), 3);

    final section = AiGuideService.growthSectionForTesting();
    expect(section, contains('уровень 2/5'));
    expect(section, contains('эмодзи'));
    // Три образца — уже можно говорить о манере, без оговорки «пока мало».
    expect(section, isNot(contains('Образцов пока мало')));
  });

  test('снятый лайк убирает образец, но выученный опыт остаётся', () {
    const a = 'Первый тёплый ответ, милый';
    const b = 'Второй тёплый ответ, солнышко';
    AiGuideService.rememberLikedPattern(a);
    AiGuideService.rememberLikedPattern(b);
    expect(AiGuideService.growthLessonsForTesting(), 2);

    AiGuideService.forgetLikedPattern(a);
    expect(AiGuideService.likedPatternsForTesting(), [b]);
    expect(AiGuideService.growthLessonsForTesting(), 2);
    expect(AiGuideService.growthSectionForTesting(), contains('Тепло'));

    AiGuideService.forgetLikedPattern(b);
    // Голос обобщать больше не из чего, но опыт не отматывается.
    expect(AiGuideService.growthSectionForTesting(), isEmpty);
    expect(AiGuideService.growthLessonsForTesting(), 2);
    expect(AiGuideService.growthLevel(), 1);
  });

  test('промпт Ады содержит саморазвитие вместе с любимыми образцами', () {
    AiGuideService.rememberLikedPattern('Коротко и тепло, солнышко.');
    final prompt = AiGuideService.systemPrompt('ru');
    expect(prompt, contains('САМОРАЗВИТИЕ'));
    expect(prompt, contains('ТВОЙ ТОН'));
    expect(prompt, contains('Коротко и тепло, солнышко.'));
  });

  test('старые лайки без счётчика уроков не сбрасывают опыт до 1/5', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ai_liked_patterns': <String>[
        'Раз. 🙂',
        'Два. 🙂',
        'Три. 🙂',
        'Четыре. 🙂',
        'Пять. 🙂',
        'Шесть. 🙂',
      ],
    });
    await initPrefs();

    final section = AiGuideService.growthSectionForTesting();
    expect(section, contains('уровень 3/5'));
    expect(section, contains('выучено 6'));

    // Первый лайк после обновления продолжает опыт, а не начинает с нуля.
    AiGuideService.rememberLikedPattern('Седьмой. 🙂');
    expect(AiGuideService.growthLessonsForTesting(), 7);
    expect(AiGuideService.growthLevel(), 3);
  });
}
