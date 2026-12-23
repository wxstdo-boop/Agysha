import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'source_scope.dart';

void main() {
  String read(String path) {
    final f = File(path);
    expect(
      f.existsSync(),
      isTrue,
      reason: '$path не найден — тест не из корня',
    );
    return readLibrary(path);
  }

  test('кант карточек статистики — ровная линия, а не градиент', () {
    final src = read('lib/screens/stats_screen.dart');
    final start = src.indexOf('Widget _ringedCard(');
    final end = src.indexOf('/// Число статистики.');
    expect(start, greaterThan(0));
    expect(end, greaterThan(start));
    final body = src.substring(start, end);
    expect(
      body.contains('LinearGradient'),
      isFalse,
      reason:
          'диагональный градиент по периметру читается пёстрым «иероглифом»',
    );
    expect(body.contains('Border.all('), isTrue, reason: 'кант — одна линия');
  });

  test('окно обновления затемняет барьер, а не второй слой', () {
    final src = read('lib/widgets/update_pill.dart');
    expect(src.contains('showGeneralDialog'), isFalse);
    expect(src.contains('UpdateNotice.instance.showOffer'), isTrue);
  });

  test('значок обновления появляется разово, а не «дышит» вечно', () {
    final src = read('lib/widgets/update_pill.dart');
    // Вечный цикл «дыхания» убран: он читался дрожью, а глиф в нём
    // растеризовался каждый кадр. Вход — ОДИН раз, плавно и с мягкой
    // остановкой; на «убрать анимации» он не запускается вовсе.
    expect(
      src.contains('_spin.repeat()'),
      isFalse,
      reason: 'вечного «дыхания» значка больше нет',
    );
    expect(
      RegExp(
        r'if \(!MotionPrefs\.shouldReduceMotion\) _enter\.forward\(\)',
      ).hasMatch(src),
      isTrue,
      reason: 'вход идёт один раз и уважает «убрать анимации»',
    );
    expect(
      src.contains('.roundToDouble()'),
      isFalse,
      reason: 'округление до целых пикселей давало ступени — «дёрганье»',
    );
  });

  test('строка листа действий лежит на своём Material', () {
    final src = read('lib/screens/profile_screen.dart');
    final start = src.indexOf('Widget _actionTile(');
    final body = src.substring(start, start + 1200);
    expect(
      body.contains('Material('),
      isTrue,
      reason: 'без своего Material ink-волна уходит под фон листа',
    );
  });

  test('схлопывание и растворение строки питания идут одной кривой', () {
    final src = read('lib/screens/nutrition_screen.dart');
    expect(src.contains('static const Curve _mealCollapseCurve'), isTrue);
    // Растворение содержимого карточки приёма пищи — та же кривая, что у
    // схлопывания: ищем окно вокруг [AnimatedSwitcher] удаления строки.
    final card = src.indexOf('Widget _mealCard(');
    expect(card, greaterThan(0));
    final cardSrc = src.substring(card, (card + 16000).clamp(0, src.length));
    expect(
      cardSrc.contains('curve: _mealCollapseCurve'),
      isTrue,
      reason: 'растворение и схлопывание идут одной кривой',
    );
    // Переезд закреплённого блюда — отдельная анимация со своими
    // измеренными сдвигами ([_MealGlide]); она не подменяет кривую удаления.
    expect(
      cardSrc.contains('_MealGlide('),
      isTrue,
      reason: 'переезд при закреплении идёт своим сдвигом, а не схлопыванием',
    );
  });
}
