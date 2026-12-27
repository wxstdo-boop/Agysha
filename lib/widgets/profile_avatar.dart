import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';
import '../utils/avatar_image.dart';

/// Вариант аватарки «Agysha-юзера»: красный тон со «стеклянным» блеском.
///
/// Индекс варианта — то, что хранит профиль ([ProfileService.avatarIndex]) и
/// что видит друг в рейтинге. Список детерминированный: один и тот же индекс
/// всегда даёт одну и ту же аватарку, поэтому друзья не «перекрашиваются»
/// между запусками.
class ProfileAvatarVariant {
  final List<Color> colors;
  final IconData icon;

  const ProfileAvatarVariant(this.colors, this.icon);
}

/// Варианты аватарки: спокойная гамма красных — от светлого к глубокому.
/// Порядок стабилен, индекс переживает перезапуск.
final List<ProfileAvatarVariant> profileAvatarVariants = _build();

/// Значки вариантов: у каждого индекса свой — аватарка узнаваема без цвета.
/// Набор «человечный» и небанальный (природа, еда, спорт, музыка, космос) —
/// 48 разных глифов на 48 вариантов, повторов нет.
const List<IconData> _avatarIcons = [
  Icons.local_fire_department,
  Icons.water_drop,
  Icons.auto_awesome,
  Icons.eco,
  Icons.wb_sunny,
  Icons.favorite,
  Icons.nightlight,
  Icons.cruelty_free,
  Icons.star,
  Icons.bolt,
  Icons.diamond,
  Icons.spa,
  Icons.pets,
  Icons.cake,
  Icons.icecream,
  Icons.coffee,
  Icons.local_florist,
  Icons.emoji_nature,
  Icons.park,
  Icons.forest,
  Icons.waves,
  Icons.cloud,
  Icons.umbrella,
  Icons.beach_access,
  Icons.terrain,
  Icons.volcano,
  Icons.ac_unit,
  Icons.grain,
  Icons.thunderstorm,
  Icons.air,
  Icons.bubble_chart,
  Icons.palette,
  Icons.brush,
  Icons.colorize,
  Icons.music_note,
  Icons.headphones,
  Icons.videogame_asset,
  Icons.sports_esports,
  Icons.sports_basketball,
  Icons.sports_soccer,
  Icons.rocket_launch,
  Icons.sailing,
  Icons.hiking,
  Icons.snowboarding,
  Icons.downhill_skiing,
  Icons.kayaking,
  Icons.nights_stay,
  Icons.egg_alt,
];

List<ProfileAvatarVariant> _build() {
  final out = <ProfileAvatarVariant>[];
  for (var i = 0; i < 48; i++) {
    // Красный с лёгким сдвигом оттенка и светлоты: варианты различаются, но
    // остаются ОДНИМ тоном — «монотонные красные», без пестроты.
    final hue = (352.0 + (i % 5) * 4.0) % 360.0;
    final light = 0.46 + 0.05 * ((i ~/ 5) % 3);
    final sat = 0.58 + 0.06 * (i % 2);
    final color = HSLColor.fromAHSL(1, hue, sat, light).toColor();
    out.add(
      ProfileAvatarVariant([color], _avatarIcons[i % _avatarIcons.length]),
    );
  }
  return out;
}

/// Цвета аватарки по индексу (с защитой от выхода за границы списка).
List<Color> profileAvatarColors(int index) {
  final i = index % profileAvatarVariants.length;
  return profileAvatarVariants[i].colors;
}

IconData profileAvatarIcon(int index) {
  final i = index % profileAvatarVariants.length;
  return profileAvatarVariants[i].icon;
}

/// Круглая аватарка: либо своя картинка из галереи ([imagePath]), либо
/// сгенерированный «стеклянный» шар — красный градиент с блестящими пятнами и
/// чистой обводкой, как у кружков привычек.
///
/// Смена варианта — мягкий кросс-фейд с лёгким «проявлением» (без разрывов и
/// разрезов): картинка меняется плавно и цельно.
///
/// [parallax] сдвигает содержимое внутри круга: при прокрутке экрана аватарка
/// «плывёт» — своя фотография панорамируется в круглом окне, а у
/// сгенерированного шара мягко уезжают значок и блики. Обводка при этом
/// стоит на месте, поэтому круг не «дышит» размером.
///
/// [blur] — мягкое расфокусирование СОДЕРЖИМОГО внутри круга (не всей
/// аватарки): при уходе под верхнюю полку своя фотография расплывается
/// плавно, оставаясь ровным кругом — без «разрезов» по краю.
class ProfileAvatar extends StatelessWidget {
  /// Максимальная сигма расфокуса (полный уход авы под полку). Кросс-фейд
  /// считает долю именно от неё, поэтому значение одно на всех.
  static const double _maxBlurSigma = 12;

  final int index;
  final double size;
  final bool showIcon;

  /// Своя аватарка из галереи. Пока путь задан — показывается она, а не
  /// сгенерированный вариант.
  final String? imagePath;

  /// Вертикальный сдвиг содержимого внутри круга, px (для параллакса).
  final double parallax;

  /// Радиус расфокуса содержимого, px. 0 — чётко.
  final double blur;

  /// Мягкое элегантное полуразмытие (аура/ореол) позади аватарки.
  final bool glow;

  /// Живой источник прокрутки: если задан, аватарка сама слушает его и
  /// перестраивает ТОЛЬКО свой слой (сдвиг + расфокус), а не пересобирается
  /// родителем на каждом кадре прокрутки. Раньше `AnimatedBuilder` стоял ВНЕ
  /// виджета, и каждый кадр пересобирал всю аватарку целиком — на слабом
  /// телефоне прокрутка профиля «лагала».
  final Listenable? motion;

  /// Прогресс 0…1 для [motion] (например, `offset / 140`). Вызывается на
  /// каждом кадре только внутри слоя аватарки.
  final double Function()? motionOf;

  const ProfileAvatar({
    super.key,
    required this.index,
    this.size = 44,
    this.showIcon = true,
    this.imagePath,
    this.parallax = 0,
    this.blur = 0,
    this.glow = false,
    this.motion,
    this.motionOf,
  });

  /// Итоговый радиус расфокуса. Источник — [motionOf] (сглаженная кривая
  /// прокрутки) либо статический [blur].
  double get _sigma {
    if (motion != null && motionOf != null) {
      // Пентак: нулевая скорость и УСКОРЕНИЕ на обоих концах хода.
      // `easeInOut` (квадратичная) всё равно «выстреливала» в первый кадр
      // прокрутки — расфокус появлялся скачком и читался «неплавно». Пятая
      // степень сглаживает старт и финиш вдвое лучше: размытие «наползает»
      // и так же мягко уходит, без видимых стыков.
      final t0 = motionOf!().clamp(0.0, 1.0);
      final t = t0 * t0 * t0 * (t0 * (t0 * 6 - 15) + 10);
      return t * _maxBlurSigma;
    }
    return blur;
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MotionPrefs.shouldReduceMotion;
    final hasImage = imagePath != null && imagePath!.isNotEmpty;
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 340),
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [...previous, ?current],
      ),
      // Смена авы — мягкая проявка с лёгким «дыханием» масштаба: круг
      // появляется плавно, а не щёлкает. Кольцо своей аватарки едет ВНУТРИ
      // этого перехода — появляется и убирается вместе с картинкой.
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: ScaleTransition(
          scale: Tween<double>(
            begin: 0.92,
            end: 1,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
      child: _inner(context, hasImage),
    );
  }

  /// Содержимое круга. В режиме [motion] обёрнуто в [AnimatedBuilder], который
  /// перестраивает только слой аватарки: остальное дерево (карточка, имя)
  /// прокруткой не трогается.
  Widget _inner(BuildContext context, bool hasImage) {
    final key = ValueKey(hasImage ? 'img:$imagePath' : 'v:$index');
    if (motion == null) {
      return KeyedSubtree(
        key: key,
        child: SizedBox(
          width: size,
          height: size,
          child: hasImage ? _imageAvatar(context) : _generatedAvatar(context),
        ),
      );
    }
    // Ключ — на ПРЯМОМ ребёнке `AnimatedSwitcher`: раньше он лежал на
    // `SizedBox` ВНУТРИ `AnimatedBuilder`, а сам `AnimatedBuilder` ключа не
    // имел. Переключатель видел «тот же виджет» и просто обновлял его —
    // смена аватарки происходила МГНОВЕННО, без анимации. Содержимое при
    // этом строится ВНУТРИ билдера: иначе `sigma` (растущий от прокрутки)
    // замерзал на значении последней пересборки родителя и расфокуса при
    // прокрутке не было вовсе.
    return AnimatedBuilder(
      key: key,
      animation: motion!,
      builder: (context, _) => SizedBox(
        width: size,
        height: size,
        child: hasImage ? _imageAvatar(context) : _generatedAvatar(context),
      ),
    );
  }

  /// Своя картинка из галереи: круглый кроп с тонкой полупрозрачной
  /// обводкой — она появляется вместе с картинкой (кросс-фейд) и мягко
  /// уходит, когда возвращаешься на стандартную аватарку.
  ///
  /// Размытие — ВНУТРИ клипа, вокруг самой картинки: расфокус не выходит за
  /// круг, поэтому его край остаётся ровным по всему периметру (раньше фильтр
  /// стоял СНАРУЖИ клипа и размывал сам овал — сверху, где клип совпадал с
  /// тенью карточки, кант «плыл» и читался неровным). Слои упорядочены от
  /// дешёвого к дорогому: слой размытия кэшируется, а параллакс — только
  /// сдвиг готового слоя.
  ///
  /// Сигма размытия КВАНТУЕТСЯ: непрерывное значение пересобирало фильтр
  /// каждый кадр прокрутки, и размытие «лагало». На ступенях пересборки нет.
  /// Слой картинки с расфокусом.
  ///
  /// Анимированное размытие — КРОСС-ФЕЙД двух готовых слоёв: резкого и
  /// заранее размытого на постоянную сигму. `ImageFiltered` пересобирает
  /// фильтр при каждом новом значении сигмы, а прокрутка меняет её каждый
  /// кадр — именно это и «тормозило». Теперь сигма у слоя НЕ меняется (фильтр
  /// кэширован), а каждый кадр меняется только `Opacity` — дешёвая операция
  /// поверх готового растра. Статический [blur] (без прокрутки) рисуется
  /// напрямую: там сигма постоянна и пересборки нет.
  Widget _blurLayer(Widget content, double sigma, {required bool animated}) {
    // Animated opacity is continuous down to zero. A 0.2 cutoff would
    // abruptly replace both layers while the finger is still moving.
    if (MotionPrefs.shouldReduceMotion || sigma <= (animated ? 0 : 0.2)) {
      return content;
    }
    if (!animated) {
      return ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: content,
      );
    }
    // НАСТОЯЩИЙ кросс-фейд: резкий слой ГАСНЕТ, размытый ПРОЯВЛЯЕТСЯ. Раньше
    // размытая копия просто ложилась ПОВЕРХ резкой — резкая картинка никуда
    // не девалась и «съедала» расфокус, поэтому размытие читалось слабым,
    // будто его почти нет.
    // Оба слоя — под `RepaintBoundary`: сигма размытия ПОСТОЯННА, поэтому
    // при прокрутке перерисовывается только прозрачность, а растры слоёв
    // берутся из кэша. Без этого размытый слой растеризовался каждый кадр,
    // и профиль «подлагивал».
    final amount = (sigma / _maxBlurSigma).clamp(0.0, 1.0);
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        Opacity(
          opacity: 1 - amount,
          child: RepaintBoundary(child: content),
        ),
        Opacity(
          key: const ValueKey('profile_avatar_blur_opacity'),
          opacity: amount,
          child: RepaintBoundary(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: _maxBlurSigma,
                sigmaY: _maxBlurSigma,
              ),
              child: content,
            ),
          ),
        ),
      ],
    );
  }

  Widget _imageAvatar(BuildContext context) {
    final file = File(imagePath!);
    final sigma = _sigma;
    // Декодируем НЕ в родном разрешении снимка: фото из галереи на 12 Мп это
    // ~48 МБ растра ради кружка в 64–120 lp. Такой декод занимал главный
    // isolate на кадры и давал «подтормаживание» при каждом открытии экрана,
    // где видна своя аватарка (память под растр ещё и вытесняла кэш
    // остальных картинок). 2× от логического размера — с запасом на блюр.
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // Тот же провайдер, что у предзагрузки при старте: если файл уже
    // декодирован, первый кадр берёт готовый растр и не показывает
    // сгенерированную заглушку.
    final image = Image(
      image: avatarImageProvider(file, side: avatarDecodeSide(size, dpr)),
      width: size,
      height: size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => _generatedAvatar(null),
      // Файл декодируется асинхронно: пока кадр не готов, показываем
      // сгенерированную аватарку — иначе на входе в профиль на месте
      // своей авы был «пустой» круг и картинка «появлялась не сразу».
      frameBuilder: (context, child, frame, wasSyncLoaded) {
        if (wasSyncLoaded || frame != null) return child;
        return _generatedAvatar(null);
      },
    );
    // Раньше содержимое круга ещё и СДВИГАЛОСЬ по вертикали при прокрутке
    // (параллакс). Сдвиг уводил картинку за край окна и сверху открывалась
    // пустая полоса — «залысина». Параллакс убран: при прокрутке аватарка
    // стоит на месте и только плавно расплывается.
    final clipped = ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: _blurLayer(image, sigma, animated: motion != null),
      ),
    );
    // Кольцо рисуется ПОВЕРХ картинки ВСЕГДА. Раньше оно было фоном
    // `DecoratedBox` и оказывалось ЗА клипом — то есть появлялось только
    // вместе с размытием, когда рисовалось отдельным верхним слоем.
    //
    // На тёмной теме белое кольцо 0.82 бьёт по глазам: приглушаем до 0.38 и
    // уводим к тону поверхности — край остаётся виден, но больше не слепит.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ring = SizedBox(
      key: const ValueKey('avatar_ring'),
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.38 : 0.82),
            width: (size * 0.031).clamp(1.6, 3.0),
          ),
        ),
      ),
    );
    // Мягкое элегантное гало позади аватарки — придаёт глубину без резких
    // теней. ВАЖНО: НЕ `ImageFiltered`: фильтр обязан жить ровно в одном
    // месте (в [_blurLayer] при реальном размытии), иначе нарушается
    // инвариант «без размытия фильтра нет, при размытии — ровно один»
    // (полка-тесты кругов 5 и 7). Глубину даёт тень по кругу — она
    // читается «объёмом», а стоит в разы дешевле растра-блюра.
    final glow = Positioned.fill(
      child: Transform.scale(
        scale: 1.10,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.36 : 0.14),
                blurRadius: size * 0.16,
                spreadRadius: size * 0.02,
              ),
            ],
          ),
        ),
      ),
    );
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [glow, clipped, ring],
    );
  }

  /// Кэш «шара» по (индекс, размер, тема). Основа шара — `RadialGradient`,
  /// а `createShader` для него пересобирается на КАЖДОЙ сборке `BoxDecoration`.
  /// При прокрутке `_inner` перестраивает слой каждый кадр, то есть без кэша
  /// шейдер собирался бы 60 раз в секунду — это и «тормозило» экран профиля.
  /// Геометрия и цвета от кадра не зависят, поэтому держим готовую декорацию.
  static final Map<String, BoxDecoration> _ballCache =
      <String, BoxDecoration>{};

  static BoxDecoration _ballDecoration(int index, double size, bool dark) {
    final key = '$index|$size|${dark ? 1 : 0}';
    final cached = _ballCache[key];
    if (cached != null) return cached;
    final color = profileAvatarColors(index).first;
    final deco = BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        center: const Alignment(-0.4, -0.5),
        radius: 1.1,
        colors: [
          Color.lerp(color, Colors.white, 0.55)!.withValues(alpha: 0.72),
          color.withValues(alpha: 0.34),
          color.withValues(alpha: 0.20),
        ],
        stops: const [0.0, 0.5, 1.0],
      ),
      border: Border.all(
        // На тёмной теме обводка шара тоже мягче — плотный кант светился
        // вокруг круга.
        color: color.withValues(alpha: dark ? 0.58 : 0.70),
        width: 2,
      ),
    );
    if (_ballCache.length > 240) _ballCache.clear();
    _ballCache[key] = deco;
    return deco;
  }

  Widget _generatedAvatar(BuildContext? context) {
    final dark = context == null
        ? false
        : Theme.of(context).brightness == Brightness.dark;
    final color = profileAvatarColors(index).first;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Мягкое элегантное полуразмытие (аура/ореол) позади шарика
        Positioned.fill(
          child: Transform.scale(
            scale: 1.10,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: dark ? 0.38 : 0.22),
                    blurRadius: size * 0.22,
                    spreadRadius: size * 0.03,
                  ),
                ],
              ),
            ),
          ),
        ),
        // Основа: мягкий градиент — светлое «стеклянное» пятно сверху-слева,
        // к плотному красному внизу. Ровная обводка как у кружков привычек.
        Positioned.fill(
          child: DecoratedBox(decoration: _ballDecoration(index, size, dark)),
        ),
        Positioned.fill(
          // Расфокус содержимого шара — ТЕМ ЖЕ конвейером, что у своей
          // фотографии. Раньше у сгенерированной авы (а это у большинства
          // пользователей) размытие не применялось вовсе: `blur`/`motion`
          // учитывались только в ветке с картинкой, поэтому при прокрутке
          // шар лишь чуть сдвигался, а расфокуса не было — «размытие
          // незаметное».
          child: RepaintBoundary(
            child: _blurLayer(
              Stack(
                clipBehavior: Clip.none,
                children: [
                  if (showIcon)
                    Center(
                      child: SizedBox(
                        width: size * 0.50,
                        height: size * 0.50,
                        child: CustomPaint(
                          painter: _AvatarMarkPainter(index: index),
                        ),
                      ),
                    ),
                  // Блестящие пятна: яркий «зайчик» и вторичный, слабее —
                  // аватарка читается как объёмный стеклянный шарик.
                  Positioned(
                    left: size * 0.22,
                    top: size * 0.18,
                    child: _gloss(size * 0.20, 0.60),
                  ),
                  Positioned(
                    left: size * 0.42,
                    top: size * 0.33,
                    child: _gloss(size * 0.09, 0.40),
                  ),
                ],
              ),
              // Размываем шар ТОЛЬКО когда он и есть аватарка. Внутри
              // ветки своей картинки `_generatedAvatar` играет роль
              // заглушки на время декода кадра — там расфокус не нужен
              // (и добавил бы второй `ImageFiltered` поверх настоящего).
              // Квантование до целых — только для СТАТИЧного [blur]: там
              // `ImageFiltered` пересобирает фильтр при каждом новом значении
              // сигмы. В режиме [motion] кросс-фейд идёт по ПОСТОЯННОЙ
              // сигме (фильтр кэширован, меняется только прозрачность
              // слоёв), поэтому передаём полную дробную сигму — иначе
              // расфокус шёл ступенями и читался «неплавно».
              imagePath == null
                  ? (motion != null ? _sigma : _sigma.roundToDouble())
                  : 0.0,
              animated: motion != null,
            ),
          ),
        ),
      ],
    );
  }

  Widget _gloss(double diameter, double alpha) => Container(
    width: diameter,
    height: diameter,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white.withValues(alpha: alpha),
    ),
  );
}

/// Силуэт на стеклянном шаре: человек, зверь или птица.
/// Белая заливка с тёмной тенью читается на красном блике.
class _AvatarMarkPainter extends CustomPainter {
  final int index;

  const _AvatarMarkPainter({required this.index});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = Offset(s / 2, s / 2);
    canvas.save();
    canvas.translate(0, s * 0.04);
    _draw(canvas, c, s, Colors.black.withValues(alpha: 0.38), false);
    canvas.restore();
    _draw(canvas, c, s, Colors.white.withValues(alpha: 0.96), true);
  }

  void _draw(Canvas canvas, Offset c, double s, Color color, bool eyes) {
    final kind = index % 12;
    final band = index ~/ 12;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    if (band == 1) canvas.scale(0.88, 0.88);
    if (band == 2) canvas.rotate(-0.22);
    if (band == 3) canvas.scale(-1, 1);
    canvas.translate(-c.dx, -c.dy);
    final fill = Paint()..color = color;
    final a = s * 0.46;
    Offset p(double x, double y) => Offset(c.dx + x * a, c.dy + y * a);

    void head(double y, double r) => canvas.drawCircle(p(0, y), a * r, fill);

    void ears(double spread, double top, double base, {bool round = false}) {
      if (round) {
        canvas.drawCircle(p(-spread, top), a * 0.22, fill);
        canvas.drawCircle(p(spread, top), a * 0.22, fill);
        return;
      }
      final left = Path()
        ..moveTo(p(-spread * 0.45, base).dx, p(-spread * 0.45, base).dy)
        ..lineTo(p(-spread, top).dx, p(-spread, top).dy)
        ..lineTo(p(-spread * 0.05, base).dx, p(-spread * 0.05, base).dy)
        ..close();
      final right = Path()
        ..moveTo(p(spread * 0.45, base).dx, p(spread * 0.45, base).dy)
        ..lineTo(p(spread, top).dx, p(spread, top).dy)
        ..lineTo(p(spread * 0.05, base).dx, p(spread * 0.05, base).dy)
        ..close();
      canvas.drawPath(left, fill);
      canvas.drawPath(right, fill);
    }

    void look(double y, double spread) {
      if (!eyes) return;
      final eye = Paint()..color = const Color(0xFF3A1014);
      canvas.drawCircle(p(-spread, y), a * 0.07, eye);
      canvas.drawCircle(p(spread, y), a * 0.07, eye);
    }

    switch (kind) {
      case 0: // человек
        head(-0.38, 0.30);
        canvas.drawPath(
          Path()
            ..moveTo(p(-0.62, 0.95).dx, p(-0.62, 0.95).dy)
            ..quadraticBezierTo(p(-0.7, 0.15).dx, p(-0.7, 0.15).dy, p(0, 0.02).dx, p(0, 0.02).dy)
            ..quadraticBezierTo(p(0.7, 0.15).dx, p(0.7, 0.15).dy, p(0.62, 0.95).dx, p(0.62, 0.95).dy)
            ..close(),
          fill,
        );
        look(-0.4, 0.12);
      case 1: // лиса
        ears(0.62, -0.95, -0.2);
        head(0.05, 0.48);
        canvas.drawOval(
          Rect.fromCenter(center: p(0, 0.42), width: a * 0.42, height: a * 0.28),
          fill,
        );
        look(-0.02, 0.16);
      case 2: // кот
        ears(0.55, -0.72, -0.28, round: true);
        head(0.08, 0.52);
        look(0.02, 0.18);
      case 3: // кролик
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: p(-0.22, -0.42), width: a * 0.22, height: a * 0.72),
            Radius.circular(a * 0.12),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: p(0.22, -0.42), width: a * 0.22, height: a * 0.72),
            Radius.circular(a * 0.12),
          ),
          fill,
        );
        head(0.28, 0.42);
        look(0.22, 0.14);
      case 4: // птица
        canvas.drawOval(
          Rect.fromCenter(center: p(-0.05, 0.05), width: a * 0.85, height: a * 0.62),
          fill,
        );
        canvas.drawPath(
          Path()
            ..moveTo(p(0.35, -0.02).dx, p(0.35, -0.02).dy)
            ..lineTo(p(0.95, 0.08).dx, p(0.95, 0.08).dy)
            ..lineTo(p(0.35, 0.2).dx, p(0.35, 0.2).dy)
            ..close(),
          fill,
        );
        canvas.drawOval(
          Rect.fromCenter(center: p(-0.15, 0.22), width: a * 0.55, height: a * 0.28),
          fill,
        );
        look(-0.05, 0.12);
      case 5: // рыба
        canvas.drawOval(
          Rect.fromCenter(center: p(0.05, 0), width: a * 1.05, height: a * 0.62),
          fill,
        );
        canvas.drawPath(
          Path()
            ..moveTo(p(-0.35, 0).dx, p(-0.35, 0).dy)
            ..lineTo(p(-0.95, -0.42).dx, p(-0.95, -0.42).dy)
            ..lineTo(p(-0.95, 0.42).dx, p(-0.95, 0.42).dy)
            ..close(),
          fill,
        );
        look( -0.02, 0.28);
      case 6: // медведь
        ears(0.48, -0.55, -0.22, round: true);
        head(0.1, 0.58);
        canvas.drawOval(
          Rect.fromCenter(center: p(0, 0.28), width: a * 0.38, height: a * 0.26),
          fill,
        );
        look(0.02, 0.18);
      case 7: // сова
        ears(0.42, -0.85, -0.25);
        canvas.drawOval(
          Rect.fromCenter(center: p(0, 0.12), width: a * 0.95, height: a * 1.15),
          fill,
        );
        look(-0.05, 0.22);
      case 8: // волк
        ears(0.5, -0.98, -0.28);
        head(0.02, 0.42);
        canvas.drawPath(
          Path()
            ..moveTo(p(-0.16, 0.15).dx, p(-0.16, 0.15).dy)
            ..lineTo(p(0.16, 0.15).dx, p(0.16, 0.15).dy)
            ..lineTo(p(0, 0.72).dx, p(0, 0.72).dy)
            ..close(),
          fill,
        );
        look(-0.05, 0.14);
      case 9: // бабочка
        canvas.drawOval(
          Rect.fromCenter(center: p(-0.38, -0.12), width: a * 0.62, height: a * 0.78),
          fill,
        );
        canvas.drawOval(
          Rect.fromCenter(center: p(0.38, -0.12), width: a * 0.62, height: a * 0.78),
          fill,
        );
        canvas.drawOval(
          Rect.fromCenter(center: p(-0.32, 0.42), width: a * 0.42, height: a * 0.48),
          fill,
        );
        canvas.drawOval(
          Rect.fromCenter(center: p(0.32, 0.42), width: a * 0.42, height: a * 0.48),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: a * 0.14, height: a * 1.15),
            Radius.circular(a * 0.08),
          ),
          fill,
        );
      case 10: // призрак
        canvas.drawPath(
          Path()
            ..moveTo(p(-0.55, 0.85).dx, p(-0.55, 0.85).dy)
            ..lineTo(p(-0.55, -0.05).dx, p(-0.55, -0.05).dy)
            ..arcToPoint(p(0.55, -0.05), radius: Radius.circular(a * 0.55), clockwise: true)
            ..lineTo(p(0.55, 0.85).dx, p(0.55, 0.85).dy)
            ..quadraticBezierTo(p(0.28, 0.45).dx, p(0.28, 0.45).dy, p(0, 0.85).dx, p(0, 0.85).dy)
            ..quadraticBezierTo(p(-0.28, 0.45).dx, p(-0.28, 0.45).dy, p(-0.55, 0.85).dx, p(-0.55, 0.85).dy)
            ..close(),
          fill,
        );
        look(-0.08, 0.18);
      case 11: // луна
        final moon = Path()
          ..addOval(Rect.fromCircle(center: p(-0.05, 0), radius: a * 0.62));
        final bite = Path()
          ..addOval(Rect.fromCircle(center: p(0.28, -0.08), radius: a * 0.48));
        canvas.drawPath(
          Path.combine(ui.PathOperation.difference, moon, bite),
          fill,
        );
      default:
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AvatarMarkPainter old) => old.index != index;
}
