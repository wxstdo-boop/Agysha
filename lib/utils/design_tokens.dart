import 'package:material_ui/material_ui.dart';

/// Единый источник правды для геометрии, движения и типографики.
///
/// Зачем: до появления этого файла по `lib/` было разбросано 26 разных
/// радиусов, 64 длительности и десяток кривых — «на глаз» это читается как
/// собранное из кусков. Здесь сведены к коротким шкалам, от которых
/// считается весь интерфейс.
///
/// Правило: новое значение берём из шкалы. Если нужного шага нет — сначала
/// спрашиваем, не подходит ли соседний, и только потом добавляем новый
/// токен осознанно, а не «ещё один магический радиус».
abstract final class Radii {
  Radii._();

  /// Мелкие элементы: чипы, значки, вложенные плашки.
  static const double xs = 8;

  /// Строки списков, небольшие карточки-строки.
  static const double sm = 12;

  /// Поля ввода, кнопки, компактные карточки.
  static const double md = 16;

  /// Обычные карточки настроек и разделов.
  static const double lg = 20;

  /// Крупные карточки, диалоги.
  static const double xl = 28;

  /// Капсула: полностью скруглённая кромка.
  static const double pill = 999;

  /// Внутренний радиус кольца-канта: [lg] минус толщина канта 1.3.
  /// Один рецепт для статистики, снэкбара и карточек с обводкой.
  static const double ringInner = lg - 1.3;

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlAll = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));

  /// Верхнее скругление листов (bottom sheet).
  static const BorderRadius sheetTop = BorderRadius.vertical(
    top: Radius.circular(xl),
  );
}

/// Брендовые цвета Agysha. Один источник правды: раньше алый был скопирован
/// в трёх файлах (клавиатура, пятна FAB, кольцо музыки) и мог разъехаться.
abstract final class BrandColors {
  BrandColors._();

  /// Фирменный алый: отлив клавиатуры, кровавые пятна, кант окна обновления.
  static const Color red = Color(0xFFE0192F);

  /// «Свежий» кровавый: активная кнопка «Что нового», кружок онлайна.
  static const Color freshRed = Color(0xFFE53935);

  /// Тёмный кровавый: пятна сплэша, акцент окна ивента, пикер иконок.
  static const Color blood = Color(0xFFB3121F);

  /// Северное сияние подарка «Метель» и одноимённого оверлея: мята, лазурь,
  /// лаванда. Оба места раньше держали копии с комментариями «те же цвета».
  static const List<Color> aurora = <Color>[
    Color(0xFF5FD6A8),
    Color(0xFF6FB8E8),
    Color(0xFF9C86E8),
  ];
}

/// Шкала отступов, шаг 4. Держит ритм интерфейса.
abstract final class Spacing {
  Spacing._();

  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;

  static const EdgeInsets pageH = EdgeInsets.symmetric(horizontal: md);
  static const EdgeInsets cardPadding = EdgeInsets.symmetric(
    horizontal: md,
    vertical: lg,
  );
  static const EdgeInsets tileAll = EdgeInsets.all(md);
}

/// Длительности анимаций, шаг задан смыслом, а не линейкой.
abstract final class Motion {
  Motion._();

  /// Мгновенная реакция: нажатие, подсветка.
  static const Duration fast = Duration(milliseconds: 150);

  /// Обычный переход: появление, fade, смена состояния.
  static const Duration normal = Duration(milliseconds: 240);

  /// Заметный переход: страницы, листы, крупные блоки.
  static const Duration slow = Duration(milliseconds: 320);

  /// Медленный декоративный цикл (дыхание свечения).
  static const Duration ambient = Duration(milliseconds: 2600);

  /// Плавное «докатывание»: шайба переключателя, перелёт таблетки.
  static const Duration glide = Duration(milliseconds: 500);

  /// Кривая входа/выхода элементов: разгон в начале, мягкая остановка.
  static const Curve standard = Curves.easeOutCubic;

  /// Кривая двусторонних переходов: нулевая скорость на обоих концах.
  static const Curve emphasized = Curves.easeInOutCubic;

  /// Кривая «с отскоком» для появления карточек и наград.
  static const Curve overshoot = Curves.easeOutBack;
}

/// Шкала начертаний текста. Держит иерархию: чем важнее — тем жирнее.
///
/// До введения токена по проекту гуляли w300…w900 без системы: соседние по
/// смыслу заголовки набирались то w600, то w800, и экран выглядел «неровным».
abstract final class Weights {
  Weights._();

  /// Подписи, вспомогательный текст.
  static const FontWeight regular = FontWeight.w500;

  /// Мелкие подписи, где нужен минимальный акцент.
  static const FontWeight medium = FontWeight.w600;

  /// Полужирный: заголовки строк, кнопки.
  static const FontWeight semibold = FontWeight.w600;

  /// Жирный: заголовки разделов.
  static const FontWeight bold = FontWeight.w700;

  /// Самый сильный акцент: крупные числа, экранные заголовки.
  static const FontWeight heavy = FontWeight.w800;
}

/// Apply translucency to text alone. Icons, borders and backgrounds still
/// use the original scheme, including any user-selected accent.
extension GlassTextColors on ColorScheme {
  TextStyle get sectionHeading => TextStyle(
    fontWeight: FontWeight.w700,
    color: readableInk(onSurface.withValues(alpha: .80), surface),
  );

  // Check the composited ink, including translucency from custom palettes.
  // Keep the intended hue wherever possible, adjusting only lightness.
  // Cards tend to reuse the same foreground and surface across the list.
  // Cache the composited contrast calculation, including custom palettes.
  static final _inks = <(Color, Color, Color), Color>{};
  Color readableInk(Color ink, Color background) {
    final key = (ink, background, surface);
    final hit = _inks[key];
    if (hit != null) return hit;
    if (_inks.length >= 128) _inks.clear();
    return _inks[key] = _resolveInk(ink, background);
  }

  Color _resolveInk(Color ink, Color background) {
    final bg = Color.alphaBlend(background, surface);
    final luminance = bg.computeLuminance();
    bool readable(Color color) {
      final value = Color.alphaBlend(color, bg).computeLuminance();
      return value > luminance
          ? (value + .05) >= 4.5 * (luminance + .05)
          : (luminance + .05) >= 4.5 * (value + .05);
    }

    if (readable(ink)) return ink;
    final target = luminance > .179 ? Colors.black : Colors.white;
    for (final amount in const [.25, .5, .75]) {
      final candidate = Color.lerp(ink, target, amount)!;
      if (readable(candidate)) return candidate;
    }
    return target;
  }

  /// Use the actual fill for text on tinted cards. This keeps 4.5:1 after
  /// blending without dimming the entire widget or its icons.
  Color get summaryInk => readableInk(
    onPrimaryContainer.withValues(alpha: .76), primaryContainer,
  );

  Color get cardAccentInk => readableInk(
    primary.withValues(alpha: primary.a * .82),
    surfaceContainerLow,
  );
  Color get cardDetailInk => readableInk(
    onSurfaceVariant.withValues(alpha: onSurfaceVariant.a * .76),
    surfaceContainerLow,
  );

  Color get glassText => readableInk(
    onSurface.withValues(
      alpha: onSurface.a * (brightness == Brightness.dark ? .79 : .84),
    ),
    surface,
  );

  Color get glassCardTitle => readableInk(
    onSurface.withValues(
      alpha: onSurface.a * (brightness == Brightness.dark ? .78 : .82),
    ),
    surfaceContainerLow,
  );
}


/// Compute contrast once in each real palette. During a theme change the
/// background and its ink then share the same interpolation clock.
@immutable
class LabelInk extends ThemeExtension<LabelInk> {
  const LabelInk(this.detail, this.accent, this.alarm, this.quiet);
  final Color detail, accent, alarm, quiet;

  factory LabelInk.from(ColorScheme c) => LabelInk(
    c.cardDetailInk,
    c.cardAccentInk,
    c.readableInk(c.onSurface, Color.alphaBlend(
      c.primaryContainer.withValues(alpha: .22), c.surface)),
    c.readableInk(c.onSurfaceVariant, c.surfaceContainerLow),
  );

  @override
  LabelInk copyWith({Color? detail, Color? accent, Color? alarm, Color? quiet}) =>
      LabelInk(detail ?? this.detail, accent ?? this.accent,
          alarm ?? this.alarm, quiet ?? this.quiet);

  @override
  LabelInk lerp(covariant LabelInk? other, double t) {
    if (other == null) return this;
    return LabelInk(Color.lerp(detail, other.detail, t)!,
      Color.lerp(accent, other.accent, t)!,
      Color.lerp(alarm, other.alarm, t)!,
      Color.lerp(quiet, other.quiet, t)!);
  }
}
