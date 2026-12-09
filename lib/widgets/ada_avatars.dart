import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/json_file.dart';
import '../services/prefs.dart';

/// Вариант аватарки Ады: градиент + значок. Общий для основного чата и
/// мини-окошка — оба движка генерируют ОДИНАКОВЫЙ список, поэтому индекс
/// варианта (индекс в [adaVariants]) означает одну и ту же аватарку везде.
class AdaVariant {
  final List<Color> colors;
  final IconData icon;

  /// «Горячий» эмодзи-глиф вместо материальной иконки: персики, огонь, вишня,
  /// поцелуй. Эмодзи цветные сами по себе и читаются «живее» плоского значка,
  /// поэтому в медальоне Ады он рисуется как есть, с мягкой тенью.
  final String? emoji;

  /// Приблизительный оттенок (0-360): при смене аватарки избегаем вариантов
  /// с близким оттенком, чтобы аватарка не «дублировалась» похожими
  /// градиентами подряд.
  final double hue;

  /// Направление градиента в радианах (куда смотрит светлый край). Разные
  /// варианты с похожим набором цветов различаются ещё и направлением —
  /// аватарки не читаются «одной и той же заливкой».
  final double angle;

  const AdaVariant(
    this.colors,
    this.icon, {
    this.emoji,
    this.hue = 0,
    this.angle = 3.927,
  });
}

/// Все варианты Ады: 6 авторских + 114 сгенерированных = 120 уникальных
/// градиентов. Индекс выбранного сохраняется в prefs ('ada_avatar_variant')
/// и переживает перезапуск; тап по аватарке/имени меняет его. Генерация
/// детерминированная — порядок стабилен между запусками и движками.
final List<AdaVariant> adaVariants = _buildAdaVariants();

List<AdaVariant> _buildAdaVariants() {
  const specials = <AdaVariant>[
    AdaVariant(
      [Color(0xFFFF9EC6), Color(0xFFB06AB3), Color(0xFF7C4DFF)],
      Icons.favorite,
      emoji: '🍑',
      hue: 335,
    ),
    AdaVariant(
      [Color(0xFFFFB199), Color(0xFFFF6B9D), Color(0xFFE63946)],
      Icons.local_florist,
      emoji: '💋',
      hue: 350,
    ),
    AdaVariant(
      [Color(0xFF9BE8FF), Color(0xFF7C4DFF), Color(0xFF2E3192)],
      Icons.auto_awesome,
      emoji: '🔥',
      hue: 268,
    ),
    AdaVariant(
      [Color(0xFF8BF0C8), Color(0xFF2BB3A0), Color(0xFF0F6E6E)],
      Icons.wb_sunny,
      emoji: '🍒',
      hue: 168,
    ),
    AdaVariant(
      [Color(0xFFFFD166), Color(0xFFFF8C42), Color(0xFFD62828)],
      Icons.star,
      emoji: '✨',
      hue: 36,
    ),
    AdaVariant(
      [Color(0xFFC9B8FF), Color(0xFF8E7CFF), Color(0xFF4A3F9E)],
      Icons.psychology,
      emoji: '💜',
      hue: 255,
    ),
  ];
  // Набор значков: повторяется через каждые 24 варианта, но hue каждый раз
  // другой (шаг 47° по цветовому кругу) — комбинации не повторяются.
  const icons = <IconData>[
    Icons.favorite,
    Icons.local_florist,
    Icons.auto_awesome,
    Icons.wb_sunny,
    Icons.star,
    Icons.psychology,
    Icons.bolt,
    Icons.flare,
    Icons.water_drop,
    Icons.eco,
    Icons.rocket_launch,
    Icons.diamond,
    Icons.energy_savings_leaf,
    Icons.nights_stay,
    Icons.face_retouching_natural,
    Icons.celebration,
    Icons.shield_moon,
    Icons.spa,
    Icons.forest,
    Icons.emoji_emotions,
    Icons.light_mode,
    Icons.wb_twilight,
    Icons.air,
    Icons.blur_on,
    Icons.whatshot,
    Icons.mood,
    Icons.emoji_nature,
    Icons.self_improvement,
    Icons.waving_hand,
    Icons.sentiment_very_satisfied,
    Icons.volcano,
    Icons.flutter_dash,
    Icons.nightlight,
    Icons.brightness_5,
    Icons.waves,
    Icons.local_fire_department,
    Icons.eco,
    Icons.psychology_alt,
    Icons.heart_broken,
    Icons.emoji_objects,
    // Второй эшелон: пул разросся с 40 до 74, поэтому подряд идущие
    // варианты больше не повторяют глиф через каждые 40 значков.
    Icons.local_drink,
    Icons.wine_bar,
    Icons.cake,
    Icons.icecream,
    Icons.ramen_dining,
    Icons.restaurant,
    Icons.coffee,
    Icons.cruelty_free,
    Icons.pets,
    Icons.catching_pokemon,
    Icons.sports_martial_arts,
    Icons.sunny,
    Icons.wb_twilight,
    Icons.thermostat,
    Icons.ac_unit,
    Icons.tornado,
    Icons.cyclone,
    Icons.water_drop,
    Icons.cloud,
    Icons.thunderstorm,
    Icons.foggy,
    Icons.nights_stay,
    Icons.brightness_2,
    Icons.brightness_7,
    Icons.flare,
    Icons.auto_awesome,
    Icons.stars,
    Icons.favorite_border,
    Icons.volunteer_activism,
    Icons.back_hand,
    Icons.front_hand,
    Icons.bolt,
    Icons.flash_on,
    Icons.tips_and_updates,
    Icons.lightbulb,
  ];
  // Пул эмодзи ровно по числу сгенерированных вариантов (114): каждый
  // значок встречается РОВНО один раз, поэтому при смене аватарки глиф
  // никогда не повторяется. Шесть авторских эмодзи выше в пул не входят.
  const emojis = <String>[
    '🌶️',
    '🍓',
    '🥵',
    '💫',
    '🫦',
    '🌹',
    '🍯',
    '⚡',
    '💅',
    '🧿',
    '🪩',
    '🍷',
    '🦋',
    '🖤',
    '🩷',
    '🩵',
    '🧡',
    '💛',
    '💚',
    '🤍',
    '🤎',
    '💖',
    '💗',
    '💓',
    '💞',
    '💘',
    '💝',
    '🎀',
    '🌸',
    '🌺',
    '🌻',
    '🌼',
    '🌷',
    '🥀',
    '🍄',
    '🌵',
    '🌴',
    '🌲',
    '🌳',
    '🍀',
    '🪴',
    '🍁',
    '🍂',
    '🌊',
    '🌀',
    '🌈',
    '☀️',
    '🌙',
    '⭐',
    '🌟',
    '💥',
    '❄️',
    '☄️',
    '🌪️',
    '🫧',
    '🪐',
    '🛸',
    '🚀',
    '⚓',
    '🎈',
    '🎁',
    '🎊',
    '🎉',
    '🎭',
    '🎨',
    '🎧',
    '🎵',
    '🎶',
    '🥁',
    '🎸',
    '🎤',
    '🕹️',
    '🎲',
    '🃏',
    '🔮',
    '🧸',
    '🪄',
    '👑',
    '💎',
    '🗝️',
    '🔑',
    '🕯️',
    '🪞',
    '🧊',
    '🫐',
    '🍇',
    '🍉',
    '🍊',
    '🍋',
    '🍌',
    '🥭',
    '🍍',
    '🥝',
    '🍅',
    '🫒',
    '🥑',
    '🥦',
    '🥕',
    '🌽',
    '🫑',
    '🍆',
    '🥔',
    '🧄',
    '🧅',
    '🍞',
    '🧁',
    '🍰',
    '🍫',
    '🍬',
    '🍭',
    '🍩',
    '🍪',
    '🥐',
    '🥨',
  ];
  assert(emojis.length >= 114);
  final generated = <AdaVariant>[];
  for (var i = 0; i < 114; i++) {
    final hue = (i * 47) % 360;
    final band = i ~/ 24;
    final sat = (0.52 + 0.30 * (band % 3)).clamp(0.0, 1.0);
    final light = (0.46 + 0.16 * ((band ~/ 3) % 3)).clamp(0.0, 1.0);
    final c1 = HSLColor.fromAHSL(1, hue.toDouble(), sat, light).toColor();
    final c2 = HSLColor.fromAHSL(
      1,
      ((hue + 36) % 360).toDouble(),
      sat,
      (light - 0.10).clamp(0.0, 1.0),
    ).toColor();
    final c3 = HSLColor.fromAHSL(
      1,
      ((hue + 72) % 360).toDouble(),
      sat,
      (light - 0.20).clamp(0.0, 1.0),
    ).toColor();
    generated.add(
      AdaVariant(
        [c1, c2, c3],
        icons[i % icons.length],
        emoji: emojis[i],
        hue: hue.toDouble(),
        angle: (3.927 + i * 0.57) % (math.pi * 2),
      ),
    );
  }
  return [...specials, ...generated];
}

/// Тональная «монохромная» гамма аватарки Ады из текущей темы. Общая для
/// основного чата и мини-окошка, чтобы они выглядели одинаково и менялись
/// вместе с темой.
List<Color> themeAdaColors(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return <Color>[
    cs.primary,
    Color.lerp(cs.primary, cs.tertiary, 0.55)!,
    cs.tertiary,
  ];
}

/// Сохранённый индекс варианта (переживает перезапуск; общий для движков).
int savedAdaAvatarIndex() => (globalPrefs.getInt('ada_avatar_variant') ?? 0)
    .clamp(0, adaVariants.length - 1);

/// Живой индекс значка Ады: ВСЕ аватарки (шапка, пузыри сообщений,
/// плавающее мини-окошко) следят за ним и меняются мгновенно и плавно,
/// где бы их ни нажали. Общий для обоих движков.
final ValueNotifier<int> adaAvatarVariant = ValueNotifier<int>(
  savedAdaAvatarIndex(),
);

/// Перечитывает сохранённый вариант после инициализации prefs.
///
/// Notifier создаётся при первом обращении, а оно может случиться раньше,
/// чем `initPrefs()`: тогда индекс читается как 0 и все аватарки Ады
/// «меняются» на первый вариант. Вызывается из старта, когда prefs уже готов.
void reloadAdaAvatarVariant() {
  try {
    adaAvatarVariant.value = savedAdaAvatarIndex();
  } catch (_) {}
}

/// Сохраняет выбранный индекс (общий для движков) и уведомляет аватарки.
void setAdaAvatarVariant(int index) {
  final v = index.clamp(0, adaVariants.length - 1);
  adaAvatarVariant.value = v;
  try {
    globalPrefs.setInt('ada_avatar_variant', v);
  } catch (_) {}
}

/// Синхронизация между ДВУМЯ движками (главный чат ↔ мини-окошко):
/// shared_preferences кэширует значение в памяти каждого движка, поэтому
/// пишем состояние в ФАЙЛ (JsonFile читает с диска) — другой движок увидит
/// изменение опросом, без хрупкого канала сообщений.
Future<void> writeAdaSyncState({
  int? avatar,
  String? model,
  int? historyRev,
}) async {
  try {
    final raw = await JsonFile.read('ada_sync_state');
    final map = (raw != null && raw.isNotEmpty)
        ? (jsonDecode(raw) as Map<String, dynamic>)
        : <String, dynamic>{};
    if (avatar != null) map['avatar'] = avatar;
    if (model != null && model.isNotEmpty) map['model'] = model;
    if (historyRev != null) map['historyRev'] = historyRev;
    map['ts'] = DateTime.now().millisecondsSinceEpoch;
    await JsonFile.writeWithSnapshot('ada_sync_state', jsonEncode(map), raw);
  } catch (_) {}
}

/// Читает синхронизированное состояние ({'avatar': int?, 'model': String?}).
Future<Map<String, dynamic>> readAdaSyncState() async {
  try {
    final raw = await JsonFile.read('ada_sync_state');
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    return jsonDecode(raw) as Map<String, dynamic>;
  } catch (_) {
    return <String, dynamic>{};
  }
}

/// Аватарка Ады — градиентный кружок с бликом.
/// [variantIndex] — индекс в [adaVariants]; -1 — следит за живым
/// [adaAvatarVariant] и меняется плавно сам.
class AdaAvatar extends StatelessWidget {
  final double size;
  final int variantIndex;

  /// Монхромный медальон для кнопки-Ады: значок рисуется векторно и
  /// окрашивается ролями темы, эмодзи не используется.
  ///
  /// Обычные аватарки в чате НЕ монохромны: у них [themedBackground] —
  /// фон под тему, а глиф остаётся горячим эмодзи.
  final bool monochrome;

  /// Фон медальона в нейтральных ролях ТЕКУЩЕЙ темы, а не в цветах
  /// варианта. Глиф при этом остаётся эмодзи варианта: владелец просил
  /// «фоны монотонные под тему, а значки оставить».
  ///
  /// Объём сохраняется: светлый купол сверху, мягкая тень снизу, внутреннее
  /// кольцо и свечение под глифом — как у прежнего цветного медальона, но
  /// без пёстрых градиентов, спорящих с интерфейсом.
  final bool themedBackground;

  /// Тонкое кольцо по краю медальона.
  ///
  /// Нужно почти везде: без него светлая аватарка на светлой подложке
  /// расплывается. Выключается только там, где круг лежит прямо на чужих
  /// обоях (пузырь поверх других приложений): тёмное кольцо на тёплых
  /// обоях читалось как жёлтые подчёркивания по краю аватарки.
  final bool showRing;

  /// Мягкое свечение под глифом — цветная тень значка (и радиальный ореол
  /// в монохроме).
  ///
  /// Выключается только у пузыря поверх других приложений: тень красится в
  /// `primary`, и на маленьком круге её размытый край читался жёлтой
  /// полосой вокруг эмодзи — «подчёркивания» у аватарки.
  final bool showGlow;

  const AdaAvatar({
    super.key,
    this.size = 34,
    this.variantIndex = -1,
    // Внутри Ады аватарки — эмодзи. Монохром включается точечно: кнопка-Ада
    // на плите и пузырь мини-окна (monochrome: true).
    this.monochrome = false,
    // Фон обычных аватарок — нейтральные роли темы; глиф остаётся эмодзи.
    this.themedBackground = true,
    this.showRing = true,
    this.showGlow = true,
  });

  @override
  Widget build(BuildContext context) {
    if (variantIndex >= 0 && variantIndex < adaVariants.length) {
      // Статичный индекс: родитель сам анимирует смену (AnimatedSwitcher
      // в мини-окошке).
      return _core(context, adaVariants[variantIndex]);
    }
    // Живой режим: следит за [adaAvatarVariant] и плавно меняется сам —
    // везде, где аватарка может смениться (шапка, пузыри сообщений,
    // подсказки), без дополнительных обёрток.
    return ValueListenableBuilder<int>(
      valueListenable: adaAvatarVariant,
      // Растровая граница вокруг всей аватарки: смена варианта
      // перерисовывает только этот кружок, а не строку/пузырь вокруг.
      builder: (context, idx, _) => RepaintBoundary(
        child: AnimatedSwitcher(
          // Смена аватарки — ровный МЕДЛЕННЫЙ кросс-фейд (900 мс) без
          // масштаба: «дыхание» 0.98→1 на мелком кружке читалось как
          // перерисовка, а не как смена. Только растворение одного
          // медальона в другом, как было раньше, но спокойнее.
          // Как в «Сообществе»: 340 мс ровного кросс-фейда без масштаба.
          duration: const Duration(milliseconds: 340),
          switchInCurve: Curves.easeInOut,
          switchOutCurve: Curves.easeInOut,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.center,
            children: [...previous, ?current],
          ),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: CurvedAnimation(parent: anim, curve: Curves.easeInOut),
            child: child,
          ),
          child: KeyedSubtree(
            key: ValueKey('ada_av_$idx'),
            child: _core(context, adaVariants[idx]),
          ),
        ),
      ),
    );
  }

  Widget _core(BuildContext context, AdaVariant v) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    // Обычный медальон Ады: фон — нейтральные роли ТЕКУЩЕЙ темы, глиф —
    // эмодзи варианта. Цветные градиенты v.colors больше не заливают фон:
    // в ИИ-разделе они спорили с текстом и темой, а смена аватарки читалась
    // как «перерисовка». Объём остался: растяжка из трёх ступеней
    // поверхности плюс светлый купол и тень ниже.
    final themed = monochrome || themedBackground;
    final ramp = monochrome
        // Явный монохром для кнопки-Ады: ровно две соседние ступени
        // поверхности, как у невыбранного значка главной таблетки.
        ? <Color>[
            dark ? cs.surfaceContainerHigh : cs.surfaceContainerLow,
            dark ? cs.surfaceContainerHighest : cs.surfaceContainerLowest,
          ]
        : themedBackground
        ? <Color>[
            // Едва заметная примесь primary: фон «под тему», но не
            // серый кирпич. На тёмной теме примесь чуть сильнее, иначе
            // медальон сливается с поверхностью.
            Color.lerp(
              dark ? cs.surfaceContainerHigh : cs.surfaceContainerLow,
              cs.primary,
              dark ? 0.14 : 0.09,
            )!,
            dark ? cs.surfaceContainerHighest : cs.surfaceContainerLow,
            dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
          ]
        : v.colors
              .map(
                // 0.10 вместо 0.18: на тёмной теме заливка «садилась» так
                // плотно, что белый глиф терялся на ней.
                (c) => dark ? Color.lerp(c, const Color(0xFF1A1114), 0.10)! : c,
              )
              .toList();
    // Направление градиента у каждого варианта своё (v.angle) — варианты с
    // близкими цветами всё равно читаются разными аватарками.
    final gx = math.cos(v.angle);
    final gy = math.sin(v.angle);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment(gx, gy),
          end: Alignment(-gx, -gy),
          colors: ramp,
        ),
        // Тонкое адаптивное кольцо: полупрозрачная, почти чёрная обводка
        // как у снекбаров — только тоньше и чище. Аватарка аккуратно «садится»
        // в любую тему, не торча цветным кружком.
        // На тёмной теме почти чёрное кольцо сливалось с фоном: аватарка
        // «расплывалась». Там кольцо светлое, поэтому круг читается чётко.
        border: showRing
            ? Border.all(
                color: themed
                    ? cs.outlineVariant.withValues(alpha: dark ? 0.55 : 0.70)
                    : (dark
                          ? Colors.white.withValues(alpha: 0.52)
                          : Colors.black.withValues(alpha: 0.32)),
                width: dark ? 1.3 : 1.1,
              )
            : null,
        // Без тени: в мини-окошке blur-тень обрезается прямоугольной
        // границей окна и выглядит как «квадрат» за круглой аватаркой.
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Тематический медальон — не плоская наклейка: сверху мягкий
          // светлый «купол», снизу едва заметная тень. Два радиальных
          // градиента дают объём без blur-фильтров.
          if (themed)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-0.35, -0.55),
                    radius: 1.05,
                    colors: [
                      Colors.white.withValues(alpha: dark ? 0.10 : 0.55),
                      Colors.white.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.72],
                  ),
                ),
              ),
            ),
          if (themed)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(0.25, 1.05),
                    radius: 0.9,
                    colors: [
                      Colors.black.withValues(alpha: dark ? 0.26 : 0.10),
                      Colors.black.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.70],
                  ),
                ),
              ),
            ),
          // Блик — маленькое чёткое пятно света сверху-слева с мягким
          // растеканием: читается как стекло, но не «лак». У тематического
          // медальона он погашен: на нейтральной плите спорил с матовой
          // капсулой разделов.
          if (!themed)
            Positioned(
              top: size * 0.05,
              left: size * 0.14,
              child: Container(
                width: size * 0.46,
                height: size * 0.26,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(size),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: dark ? 0.34 : 0.60),
                      Colors.white.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 1.0],
                  ),
                ),
              ),
            ),
          // Внутреннее тонкое кольцо: медальон читается чеканной печатью,
          // а не плоской заливкой. Даёт «дорогой» край без цвета и без blur.
          if (themed)
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.all(size * 0.07),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: cs.primary.withValues(alpha: dark ? 0.26 : 0.16),
                      width: 1,
                    ),
                  ),
                ),
              ),
            ),
          // Мягкое свечение под глифом: объём без blur-фильтра.
          if (themed && showGlow)
            Container(
              width: size * 0.72,
              height: size * 0.72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    cs.primary.withValues(alpha: dark ? 0.26 : 0.16),
                    cs.primary.withValues(alpha: 0),
                  ],
                  stops: const [0.0, 1.0],
                ),
              ),
            ),
          // Значок Ады: чуть крупнее и с мягкой тенью — на маленьких
          // размерах (18 px в пузырях) контур не «растворяется» в градиенте.
          _iconGlyph(
            v,
            cs,
            monochrome: monochrome,
            dark: dark,
            withGlow: showGlow,
          ),
        ],
      ),
    );
  }

  /// Глиф медальона. В монохроме — с мягким двухцветным градиентом
  /// (primary → primary/tertiary), за счёт ShaderMask: свечение то же, но
  /// значок выглядит «литым», а не однотонной заливкой. Тень под глифом
  /// остаётся отдельным слоем, чтобы не перекрашивалась маской.
  Widget _iconGlyph(
    AdaVariant v,
    ColorScheme cs, {
    required bool monochrome,
    required bool dark,
    required bool withGlow,
  }) {
    final glow = Shadow(
      color: cs.primary.withValues(alpha: dark ? 0.34 : 0.20),
      blurRadius: size * 0.18,
    );
    // В цветном режиме значок — эмодзи своего варианта: пул уникален,
    // поэтому тап по аве всегда показывает НОВЫЙ глиф.
    // В явном монохроме остаётся материал-значок, покрашенный градиентом:
    // эмодзи через ShaderMask на тёмных темах выглядел «наклейкой».
    final emoji = v.emoji;
    if (emoji != null && !monochrome) {
      return Text(
        emoji,
        style: TextStyle(
          fontSize: size * 0.58,
          height: 1.0,
          shadows: withGlow ? <Shadow>[glow] : const <Shadow>[],
        ),
      );
    }
    final icon = ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: monochrome
            ? [
                Color.lerp(cs.primary, Colors.white, dark ? 0.55 : 0.35)!,
                cs.primary,
                Color.lerp(cs.primary, cs.tertiary, 0.55)!,
              ]
            : [Colors.white, Colors.white.withValues(alpha: 0.92)],
      ).createShader(rect),
      child: Icon(
        v.icon,
        size: size * (monochrome ? 0.52 : 0.46),
        color: Colors.white,
      ),
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        // Тень — под маской, поэтому не перекрашивается и держит контур.
        if (monochrome && withGlow)
          Icon(
            v.icon,
            size: size * 0.52,
            color: cs.primary.withValues(alpha: dark ? 0.30 : 0.16),
            shadows: [glow],
          ),
        icon,
      ],
    );
  }
}
