import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/ada_avatars.dart';
import 'package:agysha/widgets/ai_guide.dart';

/// Раньше следующая аватарка выбиралась «самой далёкой по оттенку», и
/// из-за шага 47° она прыгала между одной и той же парой: «через раз
/// повторяется». Теперь это колода — каждый вариант выпадает один раз за
/// круг, а соседние не повторяют даже значок (он важен в монохроме).
void main() {
  test('аватарки Ады не повторяются целый круг', () {
    final cycler = AdaAvatarCycler(Random(7));
    var current = 0;
    final seen = <int>{current};

    for (var step = 0; step < 30; step++) {
      final next = cycler.next(current);
      expect(next, isNot(current), reason: 'шаг $step: та же аватарка');
      expect(
        adaVariants[next].icon,
        isNot(adaVariants[current].icon),
        reason: 'шаг $step: тот же значок в монохроме',
      );
      expect(seen.add(next), isTrue, reason: 'шаг $step: повтор $next');
      current = next;
    }
  });
}
