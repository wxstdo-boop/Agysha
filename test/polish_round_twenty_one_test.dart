import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'source_scope.dart';

/// Регресс-тест круга 21: профиль, окно события, «Метель», статистика
/// и питание.
///
/// Каждая проверка закрывает конкретную жалобу владельца:
///  * кнопка «Добавить друга» — отдельная кнопка под полями;
///  * окно события входит дольше, содержимое догоняет плавно, каскад шапок
///    не стартует поверх входа;
///  * «Метель»: снежинки — полупрозрачные кругляши, сияние тише;
///  * статистика: нет наложенных чисел-«иероглифов», нет точки «сегодня»
///    поверх подписи даты, нет тридцати клип-слоёв на кадр;
///  * питание: свайп-удаление совпадает с карточкой по скруглению, знак
///    закрепа появляется без отскока, заголовок дня гаснет плавно.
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

  /// Код без строк-комментариев: проверки на подстроки не должны ловить сами
  /// пояснения, в которых эти подстроки упомянуты.
  String code(String path) => read(
    path,
  ).split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');

  test('подборка треков: порядок меняется с анимацией', () {
    final src = code('lib/screens/profile_tracks.dart');
    expect(
      src.contains('Icons.repeat_one_rounded') &&
          src.contains('Icons.repeat_rounded') &&
          src.contains('Icons.shuffle_rounded'),
      isTrue,
      reason: 'три значка порядка: повтор, очередь, вперемешку',
    );
    expect(
      src.contains('onCycleMode'),
      isTrue,
      reason: 'значок обязан переключать режим, а не просто светиться',
    );
    expect(
      src.contains('AnimatedSwitcher'),
      isTrue,
      reason: 'значки сменяются плавно, а не подменой кадра',
    );
  });

  test('окно события: длинный вход и отложенный каскад шапок', () {
    final src = code('lib/widgets/new_year_event_banner.dart');
    expect(
      int.parse(RegExp(r'_kIn = Duration\(milliseconds: (\d+)\)')
          .firstMatch(src)!.group(1)!),
      inInclusiveRange(700, 1000),
      reason: 'вход окна удлинён — иначе содержимое читается дёрганым',
    );
    expect(
      src.contains('_seedHatsAfterEntrance'),
      isTrue,
      reason: 'каскад шапок не должен стартовать поверх входа',
    );
    expect(
      double.parse(RegExp(r'_popIn = Tween<double>\(begin: ([\d.]+)')
          .firstMatch(src)!.group(1)!),
      inInclusiveRange(.975, 1.0),
      reason: 'старт масштаба 0.94 давал резкий «наезд» карточки',
    );
  });

  test('«Метель»: снег-кругляши и тихое сияние', () {
    final src = code('lib/widgets/metel_overlay.dart');
    expect(
      src.contains('drawLine'),
      isFalse,
      reason: 'снежинки-штрихи читались грязными царапинами',
    );
    expect(
      src.contains('0xFFF4FBFF'),
      isTrue,
      reason: 'снежинка должна быть светлым кругляшом',
    );
    expect(
      src.contains('0xFF5C7C8C'),
      isFalse,
      reason: 'тёмный сине-серый тон делал снег похожим на мусор',
    );
    expect(
      src.contains('alpha: 0.11'),
      isTrue,
      reason: 'сияние приглушено до «идеала»',
    );
  });

  test('статистика: нет наложенных чисел, точки поверх даты и клип-слоёв', () {
    final src = code('lib/screens/stats_screen.dart');
    expect(
      src.contains('AnimatedSwitcher'),
      isFalse,
      reason: 'кроссфейд накладывал две цифры — это и был «иероглиф»',
    );
    expect(
      src.contains('chartBottom + 6'),
      isFalse,
      reason: 'точка «сегодня» лезла под подпись последнего дня',
    );
    expect(
      src.contains('clipRRect'),
      isFalse,
      reason: 'тридцать клип-слоёв на кадр роста — источник лага',
    );
  });

  test('питание: свайп под карточку, плавный закреп и заголовок дня', () {
    final src = code('lib/screens/nutrition_screen.dart');
    expect(
      src.contains('borderRadius: 20'),
      isTrue,
      reason: 'плашка удаления должна совпадать с карточкой по скруглению',
    );
    expect(
      src.contains('class _DayHeader'),
      isTrue,
      reason: 'заголовок дня обязан появляться и исчезать плавно',
    );
    expect(
      src.contains('switchInCurve: Curves.easeOutCubic'),
      isTrue,
      reason: 'значок закрепа без отскока — мягкий разгон',
    );
  });
}
