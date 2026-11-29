import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/services/ai_guide_service.dart';

AiMessage _user(String text) => AiMessage(isUser: true, text: text);
AiMessage _ada(String text) => AiMessage(isUser: false, text: text);

void main() {
  group('память Ады', () {
    test('окно не трогается, пока история короткая', () {
      final history = List<AiMessage>.generate(
        40,
        (i) => i.isEven ? _user('вопрос $i') : _ada('ответ $i'),
      );
      expect(AiGuideService.trimContextForTesting(history), history);
    });

    test('старое прошлое сжимается, а не пропадает', () {
      final history = List<AiMessage>.generate(
        400,
        (i) => i.isEven ? _user('вопрос $i') : _ada('ответ $i'),
      );
      final trimmed = AiGuideService.trimContextForTesting(history);
      // 1 сжатая память + окно.
      expect(trimmed.length, AiGuideService.contextWindow + 1);
      final digest = trimmed.first.text;
      expect(digest, contains('Память о начале разговора'));
      // Реплика за 30 сообщений ДО окна раньше терялась полностью (старый
      // код оставлял только 16 сообщений перед окном).
      expect(digest, contains('вопрос 268'));
      // Самое свежее прошлое тоже в памяти, и оно ближе к окну.
      expect(digest, contains('вопрос 298'));
    });

    test('сжатая память не раздувается на тысяче сообщений', () {
      final history = List<AiMessage>.generate(
        1000,
        (i) => _user('сообщение $i ${'длинно ' * 40}'),
      );
      final digest = AiGuideService.trimContextForTesting(history).first.text;
      expect(digest.length, lessThan(3000));
      // Самое свежее из «старого» (cut = 1000 − 100 = 900).
      expect(digest, contains('сообщение 899'));
    });
  });

  group('«Ада видит экран»', () {
    test('вопрос про экран распознаётся так, как его задаёт владелец', () {
      for (final q in [
        'Ты видишь мой экран?',
        'видишь экран?',
        'а что на экране видишь?',
        'do you see my screen?',
      ]) {
        expect(AiGuideService.asksAboutScreenForTesting(q), isTrue, reason: q);
      }
    });

    test('обычные вопросы не считаются вопросом про экран', () {
      for (final q in [
        'как дела?',
        'создай привычку читать',
        'напомни позвонить маме',
      ]) {
        expect(AiGuideService.asksAboutScreenForTesting(q), isFalse, reason: q);
      }
    });

    test('ответ честный для каждого состояния зрения', () {
      final off = AiGuideService.screenAnswerForTesting(
        'ru',
        aware: false,
        readable: false,
      );
      expect(off, contains('выключено'));

      final noAccess = AiGuideService.screenAnswerForTesting(
        'ru',
        aware: true,
        readable: false,
      );
      expect(noAccess, contains('не читается'));
      expect(noAccess, contains('Специальные возможности'));

      final sees = AiGuideService.screenAnswerForTesting(
        'ru',
        aware: true,
        readable: true,
      );
      expect(sees.toLowerCase(), startsWith('да'));
    });

    test('на английском отвечает по-английски', () {
      final answer = AiGuideService.screenAnswerForTesting(
        'en',
        aware: true,
        readable: true,
      );
      expect(answer.toLowerCase(), startsWith('yes'));
    });
  });
}
