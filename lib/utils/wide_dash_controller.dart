import 'package:material_ui/material_ui.dart';

import 'italic_controller.dart';
import 'wide_dash_formatter.dart';

/// Контроллер текстового поля, который:
///
///  1. **нормализует тире**. Раньше это делал только
///     [WideDashFormatter], а он стоит в цепочке `inputFormatters` и
///     применяется лишь к вводу с клавиатуры. Вставка из контекстного меню
///     (`controller.value = ...`) и любой программный `text =` шли мимо
///     него — узкий дефис оставался в поле. Теперь нормализация живёт в
///     самом контроллере, поэтому обойти её нельзя;
///  2. **рисует тире широким** шрифтом (см. [ItalicController]).
///
/// Про второй пункт. В рукописном шрифте Caveat символа «широкое тире»
/// просто нет: его em dash — 566/1000 кегля, то есть чуть шире дефиса (326)
/// и УЖЕ буквы «m» (560). Поэтому подмена «-» на «—» формально работала
/// (в тексте лежал U+2014), а выглядела как дефис — «тире по-прежнему
/// узкое». Шире в Caveat нет ничего: проверены horizontal bar, two/three-em
/// dash, box drawing, fullwidth hyphen — этих символов в шрифте нет вовсе.
/// Остаётся нарисовать тире шрифтом, где оно действительно широкое.
class WideDashController extends ItalicController {
  WideDashController({String? text})
    : super(text: text == null ? null : WideDashFormatter.normalize(text));

  /// Шрифт, которым рисуется тире. Это бандленный Roboto (family
  /// `RobotoDash`, см. pubspec) — в нём em dash 780/1000, то есть действительно
  /// длинная черта. НЕ 'Roboto': небандленный family на устройстве не
  /// резолвится, глиф падал обратно в Caveat и оставался узким.
  static const String dashFontFamily = 'RobotoDash';

  /// Символы, которые считаются тире и рисуются широким шрифтом.
  static bool isDash(String glyph) => WideDashFormatter.isDash(glyph);

  @override
  set value(TextEditingValue newValue) {
    super.value = WideDashFormatter.normalizeValue(newValue);
  }

  @override
  TextStyle styleForGlyph(TextStyle base, String glyph) {
    if (!isDash(glyph)) return base;
    // `fontFamilyFallback` очищаем: иначе система снова возьмёт Caveat,
    // потому что он указан запасным и содержит этот символ.
    return base.copyWith(
      fontFamily: dashFontFamily,
      fontFamilyFallback: const <String>[],
    );
  }
}
