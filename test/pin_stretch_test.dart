import 'dart:io';

import 'package:agysha/widgets/press_scale.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Клавиши ПИН должны «мыльно» тянуться за пальцем, как на Realme.
/// Раньше растяжение умножалось на медленный наклон (tilt): за время тапа
/// он доходил до ~10 %, и клавиша только уменьшалась. Тест держит
/// растяжение на быстрой рампе нажатия и с полом амплитуды в центре.
void main() {
  final src = File('lib/screens/lock_screen_widgets.dart').readAsStringSync();

  int stretchStart() => src.indexOf('final stretchT =');

  test('растяжение не зависит от наклона', () {
    final start = stretchStart();
    expect(start, greaterThan(-1), reason: 'не нашёл расчёт растяжения');
    final end = src.indexOf('final stretchK =', start);
    expect(end, greaterThan(start));
    final block = src.substring(start, end);
    expect(
      block,
      isNot(contains('tilt')),
      reason: 'tilt ползёт 380 мс — за тап он гасил растяжение почти в ноль',
    );
    expect(
      block,
      contains('_in.value / 0.55'),
      reason: 'желе идёт почти половину хода нажатия, а не первые 140 мс',
    );
    expect(
      block,
      isNot(contains('Curves.easeOutBack')),
      reason: 'перелёт с возвратом читался как дёрганье, а не желе',
    );
    expect(
      block,
      contains('Curves.easeOutCubic'),
      reason: 'протяжка должна доезжать до края мягко и без отката',
    );
  });

  test('наклон клавиши читается и не растягивает цифру по краям', () {
    final matrix = Matrix4.identity();
    applyLabelSafeTilt(matrix, -0.24, 0.50);
    // The depth row measures pitch and yaw independently of the visible roll.
    expect(matrix.entry(2, 1).abs(), greaterThan(0.20));
    expect(matrix.entry(2, 0).abs(), greaterThan(0.40));
    // Roll remains visible on a purely horizontal drag.
    final horizontal = Matrix4.identity();
    applyLabelSafeTilt(horizontal, 0, .50);
    expect(horizontal.entry(1, 0).abs(), inExclusiveRange(.10, .16));
    expect(matrix.entry(1, 0).abs(), inExclusiveRange(0.04, 0.2));
    expect(
      [matrix.entry(3, 0), matrix.entry(3, 1), matrix.entry(3, 2)],
      [0, 0, 0],
    );
  });

  test('в центре клавиши остаётся лёгкая отдача', () {
    expect(
      src.contains('final aimLen = math.max(aim.distance, 0.30);'),
      isTrue,
      reason: 'без пола амплитуды палец в центре давал нулевое растяжение',
    );
    expect(
      src.contains('aim.distance < 0.04'),
      isTrue,
      reason: 'при почти нулевом смещении угол считается нестабильно',
    );
    expect(
      src.contains('1 + 0.275 * stretchK'),
      isTrue,
      reason: 'амплитуда «мыльного» растяжения',
    );
    expect(
      src.contains('1 - 0.105 * stretchK'),
      isTrue,
      reason: 'поперечное сжатие — чтобы клавиша «текла», а не сплющивалась',
    );
  });

  test('клавиша ПИН щёлкает тем же звуком, что клавиатура Ады', () {
    final down = src.indexOf('void _down(PointerDownEvent e) {');
    expect(down, greaterThan(-1), reason: 'не нашёл обработчик касания');
    final body = src.substring(down, src.indexOf('void _up(', down));
    expect(
      body,
      contains('unawaited(KeySound.tap())'),
      reason:
          'пин-экран звучал иначе (или молчал), а владелец просил тот же клик',
    );
    expect(
      body.indexOf('KeySound.tap()'),
      lessThan(body.indexOf('_repeatGuard')),
      reason:
          'звук должен стоять до «стража повтора»: иначе быстрый набор '
          'на пине глотает щелчки',
    );
    final lock = File('lib/screens/lock_screen.dart').readAsStringSync();
    expect(
      lock,
      contains("import '../services/key_sound.dart';"),
      reason: 'без импорта KeySound пин-клавиша не соберётся',
    );
  });
}
