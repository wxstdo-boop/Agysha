import 'package:material_ui/material_ui.dart';

import '../utils/design_tokens.dart' show GlassTextColors;

/// Consistent completion styling for habits, tasks, and reality checks.
class StrikeStyle {
  const StrikeStyle._();

  // With the full strike removed, dim the text without making it illegible.
  static const double textAlpha = 0.46;
  static const Color _line = Color(0xFF6D28D9);
  static const double lineAlpha = 0.82;

  /// Цвет текста отмеченной записи.
  static Color textColor(ThemeData theme) =>
      theme.colorScheme.glassCardTitle.withValues(alpha: textAlpha);

  /// Цвет чернильной черты на выполненной записи.
  static Color lineColor(ThemeData theme) => _line.withValues(alpha: lineAlpha);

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
