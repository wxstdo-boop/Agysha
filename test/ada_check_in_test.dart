import 'package:agysha/services/ada_check_in.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Ада меняет заезженный ответ, сохраняя новые реплики', () {
    final history = <String>[];
    for (var n = 0; n < 12; n++) {
      final reply = AdaCheckIn(
        history.reversed,
      ).finish('Сижу тут и жду тебя ❤️');
      expect(reply, isNot(contains('жду тебя')));
      expect(history, isNot(contains(reply)));
      history.add(reply);
    }
    final turn = AdaCheckIn(['Грустно немного…']);
    expect(
      turn.finish('Грустно немного! 😢'),
      isNot(contains('Грустно немного')),
    );
    expect(turn.finish('Удивительно бодро!'), 'Удивительно бодро!');
  });
  test('только самостоятельные вопросы о настроении', () {
    for (final text in [
      'Ада, как дела?',
      'Привет! Как ты?',
      'как у тебя дела 😊',
      'Ты как?',
    ]) {
      expect(AdaCheckIn.matches(text), isTrue);
    }
    for (final text in [
      'как дела у мамы?',
      'как ты работаешь?',
      'Как дела? Поставь будильник',
      'Как дела с задачами?',
    ]) {
      expect(AdaCheckIn.matches(text), isFalse);
    }
  });
}
