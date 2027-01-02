import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../main.dart' show preDecodedLogo;
import '../utils/design_tokens.dart';
import '../utils/page_transitions.dart';
import '../widgets/press_scale.dart';

class SplashScreen extends StatefulWidget {
  final VoidCallback? onDone;

  /// Данные для первого Home-кадра. Пока этот Future не завершён, сплэш
  /// держит логотип на экране и не запускает финальное растворение: иначе
  /// картинка успевала погаснуть, а Home ещё ждал загрузку — человек видел
  /// пустой фон (особенно после ввода PIN на слабом железе).
  final Future<void>? ready;

  const SplashScreen({super.key, this.onDone, this.ready});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _controller;

  /// Финальное растворение логотипа. Отдельный контроллер, а не окно
  /// мастер-контроллера: пока данные не готовы, логотип остаётся видимым.
  /// Раньше растворение входило в общий ход и успевало погасить экран до
  /// того, как Home получал данные.
  late AnimationController _exitCtrl;

  late Animation<double> _fadeAnimation;

  /// Ход блика по стеклу. ВЕДЁТСЯ ОТ ТОГО ЖЕ мастер-контроллера, что и
  /// появление логотипа, а не из отдельного таймера: собственный контроллер
  /// со стартом на 1100 мс и периодом 1900 мс физически не успевал пройти
  /// цикл до закрытия сплэша на 2200 мс — пользователь видел только то, как
  /// полоса входит с левого края (ход обрывался на t≈0.58), а пик яркости
  /// приходился ровно на смену экрана.
  late final CurvedAnimation _shine;

  /// Левитация человечка — окно 340→1950 мс того же мастер-контроллера:
  /// один плавный подъём-спуск без отдельного тикера и без repeat().
  late final Animation<double> _float;

  /// Финальное растворение человечка: альфа идёт 1→0, когда вступление
  /// доиграно И данные готовы. Держится на отдельном [_exitCtrl], поэтому
  /// пауза на ожидании данных не гасит логотип.
  late final CurvedAnimation _badgeExit;

  /// Страховочный таймер: срабатывает, только если кадры так и не пошли
  /// (обычный уход ведёт статус самой анимации, см. [_leave]).
  Timer? _splashTimer;

  /// Второй берег запуска вступления: если post-frame колбэк потерян
  /// (кадры ещё не пошли), через короткую паузу стартуем контроллер сами.
  Timer? _startTimer;

  /// Уже ушли со сплэша: статус и страховка могут сработать в одном кадре.
  bool _left = false;
  bool _paused = false;
  bool _sawIntro = false;

  // Stick to one image source throughout this route, even if a late
  // startup decode completes while the splash is already on screen.
  final _logo = preDecodedLogo;

  /// Вступление доиграно, но растворение ждёт [SplashScreen.ready].
  bool _holdingForReady = false;

  /// [SplashScreen.ready] уже завершился (или его не было).
  bool _readyDone = false;

  /// Растворение уже запущено.
  bool _exitStarted = false;

  /// Доля хода, на которой должно начаться растворение. Раньше это окно
  /// (0.80→1.0) жило внутри мастер-контроллера; теперь растворение ведёт
  /// [_exitCtrl], а [_kExitAt] задаёт момент его запуска.
  static const double _kExitAt = 0.80;

  /// Длительность растворения — те же последние 20 % от [_kVisibleMs].
  static const int _kExitMs = 390;

  /// Потолок ожидания данных: дольше держать сплэш нельзя, лучше показать
  /// Home с тем, что успело загрузиться (сервисы догрузятся и уведомят).
  static const Duration _kReadyBudget = Duration(milliseconds: 2500);

  /// Сколько сплэш виден до ухода на главную. Единый источник правды:
  /// от него считаются все окна анимаций, поэтому ни одна фаза не
  /// «обрезается» на выходе.
  static const int _kVisibleMs = 1950;

  /// Пауза перед стартом левитации: сплэш въезжает (340 мс, scale+fade всей
  /// страницы), и только потом включается бесконечный пейнтер человечка.
  static const int _kFloatStartMs = 340;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _paused =
        state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    _controller = AnimationController(
      duration: const Duration(milliseconds: _kVisibleMs),
      animationBehavior: AnimationBehavior.preserve,
      vsync: this,
    );
    _exitCtrl = AnimationController(
      duration: const Duration(milliseconds: _kExitMs),
      animationBehavior: AnimationBehavior.preserve,
      vsync: this,
    );
    // Width-proportional passes give both lines the same apparent speed.
    _shine = CurvedAnimation(parent: _controller, curve: const Interval(.20,.92));
    // A soft ramp (not an ease-out jump): at the start it is nearly
    // invisible, and then it fades in without scaling the logo texture.
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.06, 0.74, curve: Curves.easeInOutSine),
    );
    // Запускаем ход ТОЛЬКО после первого реально нарисованного кадра.
    // На первом запуске первый кадр приходит с задержкой (диск, Keystore,
    // плагины), а `AnimationController.forward()` стартует сразу в
    // initState: к моменту, когда сплэш впервые виден, анимация уже
    // пролетела половину — «сплэш глотается». Теперь тикер стартует с
    // первого видимого кадра и всегда проходит все 1950 мс.
    // Левитация — бесконечный цикл (repeat()): пейнтер рисует
    // sin(2π·p), поэтому на стыке p=1→0 значение И скорость совпадают —
    // ни замирания в конце, ни рывка при развороте нет.
    // Один «вздох» левитации за ВИДИМОЕ время сплеша: старт на 340 мс
    // (когда страница встала после въезда) и уход на 1950 мс. Длительность
    // цикла равна этому окну, поэтому человечек доигрывает фазу ИМЕННО к
    // моменту ухода: фаза на выходе ровно 1.0 (== 0), без рывка.
    // Левитация ведётся ТЕМ ЖЕ ходом, что и весь сплэш: один плавный цикл
    // «вверх-вниз» на окно 340→1950 мс. Раньше это был отдельный
    // AnimationController с repeat(), который поднимался таймером посреди
    // кадра и останавливался на выходе: старт/стоп читались как рывок, а
    // отдельный тикер спорил с въездом страницы за кадр.
    // Кривая — ЛИНЕЙНАЯ: форму движения задаёт сам синус в пейнтере.
    // easeInOutSine поверх синуса складывался с ним в двойное ускорение:
    // скорость на четверти цикла проваливалась, а в середине подскакивала —
    // глаз читал это как «двойное дёрганье». Линейная фаза + синус дают
    // ровное «дыхание» с нулевой скоростью только на крайних точках.
    _float = CurvedAnimation(
      parent: _controller,
      curve: Interval(_kFloatStartMs / _kVisibleMs, 1.0, curve: Curves.linear),
    );
    // ЛЕВИТАЦИЯ НЕ ПУСКАЕТСЯ СРАЗУ: сплеш въезжает через lockRoute
    // (340 мс, scale + fade всей страницы), и в это же время крутился бы
    // бесконечный CustomPaint-пейнтер — GPU одновременно перефильтровал бы
    // масштабируемую страницу И перечитывал пейнтер каждый кадр: отсюда
    // «подлагивание на входе». В первые 340 мс человечек всё равно невидим
    // (alpha = _fade * (1 - _badgeExit) ≈ 0), поэтому старт левитации на
    // 340-м мс не виден глазом, а тяжёлый loop крутится уже когда
    // страница встала на место.
    // Человечек доигрывает левитацию и затем мягко растворяется. Раньше
    // растворение было окном 0.80→1.0 мастер-контроллера; теперь его ведёт
    // отдельный [_exitCtrl], который стартует только когда данные готовы.
    // Так пауза на загрузке не оставляет человека перед пустым фоном.
    _badgeExit = CurvedAnimation(
      parent: _exitCtrl,
      curve: Curves.easeInOutSine,
    );
    // Переходим на главную сразу после окончания анимации: 1950 мс, когда
    // кросс-фейд стартует, пока человечек ещё догасает — переход читается
    // одним движением, а не «пауза → смена кадра».
    // УХОД СО СПЛЭША ВЕДЁТ САМА АНИМАЦИЯ, а не настенные 1950 мс.
    // Раньше здесь стоял Timer на _kVisibleMs, а _controller шёл своим
    // ходом: на холодном старте первые кадры приходят с задержкой (главный
    // изолят ещё разбирает хранилище), контроллер отстаёт от настенного
    // времени, и таймер уводил экран, когда анимация прошла только часть
    // пути — «сплеш заканчивается раньше времени». Теперь сигнал даёт
    // AnimationStatus.completed, то есть проигран ВЕСЬ ход, сколько бы
    // кадров ни потерялось.
    // Растворение ведёт отдельный ход. Мастер-контроллер лишь сообщает, что
    // вступление доиграно; если данные ещё не готовы, растворение ждёт,
    // а логотип остаётся на экране.
    _controller.addListener(_onIntroProgress);
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _startExit();
    });
    _exitCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) _leave();
    });
    final ready = widget.ready;
    if (ready == null) {
      _readyDone = true;
    } else {
      // Ждём данные не дольше [_kReadyBudget]: лучше показать Home с тем,
      // что успело загрузиться, чем держать сплэш вечно.
      ready
          .timeout(_kReadyBudget, onTimeout: () {})
          .then(
            (_) {
              _readyDone = true;
              if (_holdingForReady) _resumeAfterReady();
            },
            onError: (Object _, StackTrace _) {
              _readyDone = true;
              if (_holdingForReady) _resumeAfterReady();
            },
          );
    }
    if (!_paused) _armTimeout();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startTicker());
    // Второй берег: post-frame мог не выполниться (кадры ещё не пошли).
    // Через короткую паузу запускаем ход сами — `forward()` запросит кадр,
    // и сплэш оживёт, как только движок снова начнёт рисовать.
    _startTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _startTicker();
    });
    // Разрешения больше не запрашиваем автоматически.
    // Пользователь сам включает их в настройках приложения.
    // Это предотвращает:
    //  — вылет в системные настройки точных будильников при первом запуске
    //  — "двойной запуск" при возврате из системных настроек
    //  — включённые уведомления без ведома пользователя
  }

  void _armTimeout() {
    _splashTimer?.cancel();
    _splashTimer = Timer(
      const Duration(milliseconds: _kVisibleMs + 3000),
      _leave,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_left || !mounted) return;
    if (state != AppLifecycleState.resumed) {
      _paused = true;
      _splashTimer?.cancel();
      _controller.stop();
      _exitCtrl.stop();
    } else if (_paused) {
      _paused = false;
      _armTimeout();
      _startTicker();
    }
  }

  void _startTicker() {
    if (!mounted || _left || _paused) return;
    if (_exitStarted) {
      if (!_exitCtrl.isAnimating) _exitCtrl.forward();
    } else if (!_controller.isAnimating && !_controller.isCompleted) {
      _controller.forward();
    }
  }

  /// Вступление дошло до порога растворения.
  ///
  /// Данные готовы — сразу запускаем растворение. Не готовы — вступление
  /// доигрывает до конца, но логотип остаётся видимым: экран не превращается
  /// в пустой фон на время ожидания.
  void _onIntroProgress() {
    if (_left || _exitStarted || _holdingForReady) return;
    if (_controller.value < _kExitAt) {
      if (_fadeAnimation.value >= .05) _sawIntro = true;
      return;
    }
    // A cold-start stall can consume the whole animation between frames.
    // Resume at the visible part once instead of fading an unseen logo.
    if (!_sawIntro && _readyDone) {
      _sawIntro = true;
      _armTimeout();
      // Keep the first visible frame on the same ramp after a stall.
      _controller.forward(from: .42);
      return;
    }
    if (!_readyDone) {
      // Вступление доигрывает до конца (блик и левитация не замирают
      // посреди хода), но растворение не начинается: логотип остаётся.
      _holdingForReady = true;
      return;
    }
    _startExit(from: _exitProgress);
  }

  /// Насколько растворение уже «должно было» пройти к текущему кадру.
  ///
  /// Кадры могут прийти редко (холодный старт, тяжёлый кадр): мастер-
  /// контроллер прыгает сразу к 0.97, и отдельный ход обязан догнать его,
  /// а не начинать растворение с нуля — иначе экран меняется позже, чем
  /// задумано, и тест на длительность сплэша краснеет.
  double get _exitProgress =>
      ((_controller.value - _kExitAt) / (1 - _kExitAt)).clamp(0.0, 1.0);

  /// Данные дошли (или бюджет ожидания истёк): растворяем логотип и уходим.
  ///
  /// Растворение начинается с нуля: логотип всё это время был полностью
  /// видим, и человек заслуживает увидеть штатное затухание, а не скачок.
  void _resumeAfterReady() {
    if (!mounted || _left) return;
    _holdingForReady = false;
    _startExit(from: 0);
  }

  /// Запускает финальное растворение ровно один раз.
  ///
  /// [from] — доля растворения, уже набежавшая по времени вступления:
  /// редкие кадры не должны «откатывать» уход назад.
  void _startExit({double from = 0}) {
    if (_exitStarted || _left || _holdingForReady) return;
    _exitStarted = true;
    if (from >= 1.0) {
      _exitCtrl.value = 1.0;
      _leave();
      return;
    }
    _exitCtrl.value = from;
    if (!_paused) _exitCtrl.forward();
  }

  /// Уход на главную. Ровно один раз, чем бы он ни был вызван: концом
  /// анимации или страховочным таймером.
  void _leave() {
    if (_left || !mounted || _paused) return;
    _left = true;
    widget.onDone?.call();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _splashTimer?.cancel();
    _startTimer?.cancel();
    // CurvedAnimation снимает свой слушатель с мастер-контроллера, поэтому
    // его dispose() идёт ДО dispose родителя.
    _shine.dispose();
    (_float as CurvedAnimation).dispose();
    _badgeExit.dispose();
    _exitCtrl.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      BootScreenSystemBars(child: _buildScreen(context));

  Widget _buildScreen(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    final creditStyle = TextStyle(
      fontFamily: 'RobotoDash',
      fontSize: 9,
      fontWeight: FontWeight.w700,
      color: (isDark ? Colors.grey[300]! : Colors.grey[500]!)
          .withValues(alpha: .74),
      letterSpacing: 3.2,
    );

    return Scaffold(
      body: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 480),
        curve: Curves.easeInOutSine,
        builder: (context, t, child) {
          final native =
              MediaQuery.platformBrightnessOf(context) == Brightness.dark
              ? const Color(0xff17181c)
              : const Color(0xfffff8f6);
          return SizedBox.expand(
            child: DecoratedBox(
              decoration: BoxDecoration.lerp(
                BoxDecoration(gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [native, native, native],
                )),
                bootScreenDecoration(context),
                t,
              )!,
              child: child,
            ),
          );
        },
        child: SafeArea(
          child: Column(
            children: [
              const Spacer(),
              AnimatedBuilder(
                key: const ValueKey('splash_logo_blend'),
                animation: Listenable.merge([_fadeAnimation, _badgeExit]),
                builder: (context, child) => Opacity(
                  opacity: _fadeAnimation.value * (1 - _badgeExit.value),
                  child: child,
                ),
                child: PressScale(
                  pressedScale: 0.90,
                  enableTilt: true,
                  softTilt: true,
                  maxTiltAngle: 0.22,
                  curve: Curves.easeInOutCubic,
                  duration: const Duration(milliseconds: 120),
                  releaseDuration: const Duration(milliseconds: 300),
                  child: SizedBox.square(
                    key: const ValueKey('splash_glass_rim'),
                    dimension: 90,
                    child: _logo != null
                        ? RawImage(
                            image: _logo,
                            filterQuality: FilterQuality.low,
                          )
                        : Image.asset(
                            'assets/splash_velvet.webp',
                            gaplessPlayback: true,
                            frameBuilder: (_, child, frame, sync) =>
                                AnimatedOpacity(
                                  opacity: frame == null ? 0 : 1,
                                  duration: const Duration(milliseconds: 420),
                                  curve: Curves.easeInOutSine,
                                  child: child,
                                ),
                            filterQuality: FilterQuality.low,
                          ),
                  ),
                ),
              ),
              const Spacer(),
              Padding(
                // Reserve the badge's overhang on both sides. Scale the line
                // only when the user's text size exceeds the available width.
                padding: const EdgeInsets.fromLTRB(34, 0, 34, 48),
                child: Center(
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: FadeTransition(
                          opacity: ReverseAnimation(_badgeExit),
                          child: FadeTransition(
                            opacity: _fadeAnimation,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _ShineText(
                                  'POWERED BY LARAPOND',
                                  style: creditStyle,
                                  shine: _shine.drive(CurveTween(curve: const Interval(0,.655))),
                                ),
                                const SizedBox(height: 2),
                                _ShineText(
                                  '& CHLOE SHAT🏍️',
                                  style: creditStyle,
                                  shine:_shine.drive(CurveTween(curve:const Interval(.575,1))),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: -34,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: FadeTransition(
                            opacity: ReverseAnimation(_badgeExit),
                            child: FadeTransition(
                              opacity: _fadeAnimation,
                              child: PressScale(
                                pressedScale: 0.90,
                                enableTilt: true,
                                softTilt: true,
                                maxTiltAngle: 0.24,
                                curve: Curves.easeInOutCubic,
                                duration: const Duration(milliseconds: 120),
                                releaseDuration: const Duration(
                                  milliseconds: 300,
                                ),
                                child: _LevitationBadge(
                                  t: _float,
                                  color: accent,
                                  isDark: isDark,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keep the caption laid out once. Only the small highlight mask moves.
class _ShineText extends StatelessWidget {
  final String text;
  final TextStyle style;

  /// Ход полосы, тот же `CurvedAnimation`, что у авы (окно 680→1760 мс).
  final Animation<double> shine;

  const _ShineText(this.text, {required this.style, required this.shine});

  /// Цвет блеска — фиксированная «кровь», не primary: фирменная подпись
  /// должна одинаково читаться во всех темах, включая grok и rose.

  /// Половина ширины полосы в координатах Alignment (по горизонтали).
  static const double _half = 0.55;

  /// Сердцевина полосы — чуть высветлённая «кровь». Не белый: белое ядро
  /// вместе и так невысокой альфой делало полосу почти невидимой на светлом
  /// фоне, а полосы пользователь не видел вовсе.
  static Color _hot(double a) =>
      Color.lerp(BrandColors.blood, Colors.white, 0.30)!.withValues(alpha: a);

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: shine,
        child: Text(text, style: style.copyWith(inherit: false), maxLines: 1),
        builder: (_, child) => ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => _band(bounds, shine.value),
          child: child,
        ),
      ),
    );
  }

  /// Полоса: кровавые кромки → светлое ядро → кровавые кромки. Оба конца
  /// обязаны быть нулевой яркости и нулевой скорости, иначе блик «включается»
  /// и «выключается» кадром: яркость — огибающая sin(π·t), положение —
  /// easeInOutSine (там же скорость 0). Потолок альфы держит подпись
  /// полупрозрачной.
  Shader _band(Rect rect, double t) {
    // Огибающая без степени: sin(π·t) в середине хода даёт ровно 1, то есть
    // в центре полосы глифы залиты цветом ПОЛНОСТЬЮ. Прежнее sin^1.35 с
    // альфой 0.62–0.95 оставляло базовый цвет проступать на треть — на
    // светлом фоне это выглядело как «ничего не блеснуло».
    final a = math.sin(math.pi * t).clamp(0.0, 1.0);
    final cx =
        -1.0 - _half + (2.0 + 2.0 * _half) * Curves.easeInOutSine.transform(t);
    return LinearGradient(
      begin: Alignment(cx - _half, 0),
      end: Alignment(cx + _half, 0),
      colors: [
        BrandColors.blood.withValues(alpha: 0),
        BrandColors.blood.withValues(alpha: 0.92 * a),
        _hot(0.98 * a),
        BrandColors.blood.withValues(alpha: 0.92 * a),
        BrandColors.blood.withValues(alpha: 0),
      ],
      stops: const [0.0, 0.26, 0.5, 0.74, 1.0],
    ).createShader(rect);
  }
}

/// Левитирующий стикман рядом с подписью «Wetcorp.»
///
/// Всё движение считается из одного хода 0→1 по синусоиде, поэтому цикл
/// бесшовный: человек плавно взлетает и опускается, слегка заваливаясь на
/// боку, кольцо под ногами сжимается и бледнеет ровно тогда, когда он
/// поднимается выше, а искры идут по пологой орбите.
class _LevitationBadge extends StatelessWidget {
  final Animation<double> t;
  final Color color;
  final bool isDark;

  const _LevitationBadge({
    required this.t,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Transform.scale(
        scale: .68,
        child: CustomPaint(
          size: const Size(30, 36),
          painter: _LevitationPainter(
            phase: t,
            color: color,
            glow: isDark ? .30 : .20,
          ),
        ),
      ),
    );
  }
}

class _LevitationPainter extends CustomPainter {
  final Animation<double> phase;
  final Color color;

  /// Насколько ярким рисовать ореол — на тёмном фоне свечение читается
  /// сильнее, поэтому там оно тише.
  final double glow;

  _LevitationPainter({
    required this.phase,
    required this.color,
    required this.glow,
  }) : super(repaint: phase);

  static const double _tau = math.pi * 2;

  /// Силуэт человечка (голова + плащ) и «рукава» — неизменны, поэтому
  /// считаются один раз, а не на каждом кадре.
  static final Path _figure = Path.combine(
    PathOperation.union,
    Path()
      ..addOval(Rect.fromCircle(center: const Offset(0, -9.4), radius: 3.3)),
    Path()
      ..moveTo(-3.6, -6.4)
      ..quadraticBezierTo(-3.1, 1.6, -1.9, 5.0)
      ..quadraticBezierTo(0, 6.4, 1.9, 5.0)
      ..quadraticBezierTo(3.1, 1.6, 3.6, -6.4)
      ..quadraticBezierTo(0, -8.0, -3.6, -6.4)
      ..close(),
  );

  static final RRect _wing = RRect.fromRectAndRadius(
    Rect.fromCenter(center: Offset.zero, width: 2.9, height: 7.6),
    const Radius.circular(1.45),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final p = phase.value % 1.0;
    // Сглаженный ход: sin в кубе даёт ноль скорости на крайних точках —
    // человечек мягко «зависает» сверху и снизу вместо равномерного
    // маятника, который читался как механическое дёрганье.
    // Ровная синусоида, а не sin³: куб «залипал» у крайних точек, и
    // движение читалось как два рывка с паузами. Синус идёт с постоянной
    // скоростью по всему циклу — человечек дышит, а не дёргается.
    final bob = math.sin(_tau * p);
    final rise = (bob + 1) / 2; // 0 .. 1
    final cx = size.width / 2;
    // Амплитуда и наклон мягче: сильнее 2.4 px человечек «дёргался»
    // на коротком сплэше, читаясь как рывок, а не как дыхание.
    final cy = size.height * 0.52 - bob * 1.8;
    // Наклон — ТОТ ЖЕ ход, что и подъём (в фазе), а не со сдвигом на 90°:
    // раньше вертикаль и покачивание шли двумя независимыми волнами, и
    // глаз читал это как двойное дёрганье. Теперь тело живёт одним
    // движением — поднимается и чуть наклоняется вместе.
    final tilt = 0.012 * bob;

    // ── Ореол за спиной ─────────────────────────────────
    canvas.drawCircle(
      Offset(cx, cy - 2),
      13.0,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: glow * (0.30 + 0.40 * rise)),
            color.withValues(alpha: 0),
          ],
          stops: const [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: Offset(cx, cy - 2), radius: 13)),
    );

    // ── Мягкая тень под ногами ─────────────────────────
    // Размытое пятно вместо тонкого кольца: одиночная обводка в 1.4 px на
    // 30-пиксельном бейдже читалась как лишняя чёрточка-артефакт, а не как
    // тень. Пятно гаснет и сжимается, когда человечек выше.
    // Тень — радиальный ГРАДИЕНТ, а не Paint с MaskFilter.blur: размытие
    // масочным фильтром пересчитывалось на каждом кадре левитации и было
    // главной причиной «дёрганья» человечка на слабых GPU. Градиент
    // рисуется тем же овалом, но без попиксельного размытия.
    final shadowRx = 8.4 - 3.2 * rise;
    final shadowRect = Rect.fromCenter(
      center: Offset(cx, size.height * 0.88),
      width: shadowRx * 2.4,
      height: shadowRx * 1.5,
    );
    canvas.drawOval(
      shadowRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.20 - 0.13 * rise),
            color.withValues(alpha: 0),
          ],
          stops: const [0.0, 1.0],
        ).createShader(shadowRect),
    );

    // ── Фигура ──────────────────────────────────────────
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(tilt);

    // Силуэт целиком заливкой, без «палочек»: раньше тело, руки и ноги
    // были тонкими штрихами и на маленьком размере рассыпались в набор
    // чёрточек. Залитый силуэт (голова + плащ + рукава) читается одной
    // чистой формой даже на бюджетнике.
    //
    // Path и Path.combine считаются ОДИН раз на процесс: раньше union
    // пересобирался на каждом кадре левитации, и на слабом GPU кадр
    // сплэша не успевал — человечек «дёргался».
    final silhouette = _figure;

    final glowPaint = Paint()..color = color.withValues(alpha: glow * 0.22);
    final solidPaint = Paint()..color = color;

    // Рукава — два скруглённых «крыла» вверх-в стороны.
    void paintWings(Paint paint) {
      for (final dir in const [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(dir * 4.9, -8.0);
        canvas.rotate(dir * 0.62);
        canvas.drawRRect(_wing, paint);
        canvas.restore();
      }
    }

    // Свечение вокруг силуэта — мягкая подложка, чтобы фигура не «резала»
    // фон острым краем.
    // Ореол — та же фигура чуть крупнее и прозрачнее (без blur-фильтра):
    // читается как свечение, но не размывает кадр попиксельно.
    canvas.save();
    canvas.scale(1.30);
    canvas.drawPath(silhouette, glowPaint);
    paintWings(glowPaint);
    canvas.restore();
    canvas.drawPath(silhouette, solidPaint);
    paintWings(solidPaint);
    // Лёгкий блик сверху головы: фигура читается объёмной, а не плоским
    // пятном.
    canvas.drawCircle(
      const Offset(-1.0, -10.4),
      1.15,
      Paint()..color = Colors.white.withValues(alpha: 0.34),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LevitationPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.color != color ||
      oldDelegate.glow != glow;
}
