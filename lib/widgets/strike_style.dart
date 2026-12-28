import 'package:material_ui/material_ui.dart';

import '../utils/design_tokens.dart' show GlassTextColors;

/// Consistent completion styling for habits, tasks, and reality checks.
class StrikeStyle {
  const StrikeStyle._();

  // Чернила должны отступать, а не спорить с карточкой. Черта остаётся
  // чуть плотнее текста, чтобы отметка читалась, но не выбивалась.
  static const double textAlpha = 0.28;
  static const double lineAlpha = 0.34;

  /// Чернила, не акцент. Фиолетовая черта красилась в цвет темы и читалась
  /// как чужая подсветка. На тёмной карточке чистый чёрный пропадает, поэтому
  /// там те же чернила, только светлые.
  static Color _ink(ThemeData theme) => theme.brightness == Brightness.dark
      ? const Color(0xFFE6E6E6)
      : const Color(0xFF141414);

  /// Цвет текста отмеченной записи.
  static Color textColor(ThemeData theme) =>
      _ink(theme).withValues(alpha: textAlpha);

  /// Цвет чернильной черты на выполненной записи.
  static Color lineColor(ThemeData theme) =>
      _ink(theme).withValues(alpha: lineAlpha);

  /// Готовый стиль строки. Экран передаёт кегль и, при желании, высоту
  /// строки — всё остальное (цвет, насыщенность) общее.
  ///
  /// ВАЖНО: `fontWeight` здесь НЕ задаётся. `titleMedium` в теме
  /// (`app_theme.dart`) полужирный — именно он и делает названия привычек
  /// и задач такими, какими их видит владелец. Однажды здесь стоял
  /// `fontWeight: Weights.regular`, и все три экрана разом стали тонкими:
  /// глаз читает это как «поменяли шрифт», хотя менялся только вес.
  /// Начертание берём из темы, кегль — от экрана.
  static TextStyle textStyle(
    ThemeData theme, {
    required double fontSize,
    double? height,
    FontWeight? fontWeight,
  }) => (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
    fontSize: fontSize,
    height: height,
    color: theme.colorScheme.glassCardTitle,
    fontWeight: fontWeight,
  );
}
