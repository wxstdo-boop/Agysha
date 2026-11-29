import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/prefs.dart';

/// Лайк ответа Ады — это «говори со мной в этом тоне». Снятый лайк обязан
/// убрать образец из промпта, иначе Ада продолжает подражать ответу, который
/// пользователь уже разлюбил.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
  });

  test('лайк кладёт образец тона в промпт, снятие — убирает', () {
    expect(AiGuideService.likedPatternsForTesting(), isEmpty);
    expect(AiGuideService.likedSectionForTesting(), isEmpty);

    const line = 'Держись 💪 Ты уже прошёл больше, чем кажется.';
    AiGuideService.rememberLikedPattern(line);

    expect(AiGuideService.likedPatternsForTesting(), contains(line));
    final section = AiGuideService.likedSectionForTesting();
    expect(section, contains(line));
    expect(section, contains('ТВОЙ ТОН'));
    expect(section, contains('манере'));

    AiGuideService.forgetLikedPattern(line);

    expect(AiGuideService.likedPatternsForTesting(), isEmpty);
    expect(AiGuideService.likedSectionForTesting(), isEmpty);
  });

  test('снятие не задевает другие образцы и терпит чужой текст', () {
    const a = 'Первый любимый ответ 🙂';
    const b = 'Второй любимый ответ 🌙';
    AiGuideService.rememberLikedPattern(a);
    AiGuideService.rememberLikedPattern(b);

    AiGuideService.forgetLikedPattern(a);
    expect(AiGuideService.likedPatternsForTesting(), [b]);

    AiGuideService.forgetLikedPattern('такого лайка не было');
    AiGuideService.forgetLikedPattern('   ');
    expect(AiGuideService.likedPatternsForTesting(), [b]);
  });

  test('образец хранится обрезанным до 500 символов и снимается так же', () {
    final long = 'я' * 700;
    AiGuideService.rememberLikedPattern(long);
    final stored = AiGuideService.likedPatternsForTesting().single;
    expect(stored.length, 500);

    AiGuideService.forgetLikedPattern(long);
    expect(AiGuideService.likedPatternsForTesting(), isEmpty);
  });
}
