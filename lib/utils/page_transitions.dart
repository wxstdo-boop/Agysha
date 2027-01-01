import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'design_tokens.dart';
import 'motion_prefs.dart';

/// Длительность перехода с учётом «убрать анимации».
///
/// Когда движение выключено (системный запрос или тумблер в настройках),
/// переход схлопывается в ноль: смена экрана происходит мгновенно, без
/// пролёта и масштаба. Раньше переходы шли всегда, даже когда человек прямо
/// просил систему их убрать.
Duration _routeDuration(Duration d) =>
    MotionPrefs.shouldReduceMotion ? Duration.zero : d;

/// Сколько длится закрытие [slideUpRoute] (обратная анимация).
///
/// Нужен вызывающей стороне: `await Navigator.push(...)` возвращается в
/// НАЧАЛЕ этого отрезка, а не в конце. Кто после закрытия окна меняет
/// порядок списка (переезд карточки), обязан дождаться конца, иначе
/// анимация перестановки накладывается на выезд страницы.
const Duration slideUpReverseDuration = Duration(milliseconds: 300);

/// Плавный переход снизу вверх (для горизонтальных списков).
///
/// Заметный, но лёгкий: страница поднимается снизу с лёгким «подскоком»
/// масштаба и fade — окно (будильник/задача) открывается ощутимо, но без
/// тяжёлых эффектов (blur/saveLayer) — кадры на Redmi Note 12 не роняются.
Route<T> slideUpRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    // Имя роута = тип страницы: по нему jank-проба подписывает кадры
    // (см. lib/utils/jank_probe.dart).
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(const Duration(milliseconds: 380)),
    reverseTransitionDuration: _routeDuration(slideUpReverseDuration),
    pageBuilder: (context, animation, secondaryAnimation) =>
        BackPreview(child: page),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        // Закрытие — своя кривая. С easeOutCubic на реверсе страница в
        // первый кадр почти не двигалась, а в конце «падала» рывком: у
        // easeOutCubic производная в t=1 равна нулю. easeInCubic даёт
        // обратное — быстрый отъезд и мягкое торможение внизу.
        reverseCurve: Curves.easeInCubic,
      );
      // Только слайд и проявка. Масштаб 0.97 на ВЕСЬ экран заставлял GPU
      // каждый кадр перефильтровывать большой слой: на длинных формах
      // задачи/будильника это читалось «подтормаживанием», а текст в
      // середине перехода мылился. Та же причина, по которой масштаб убран
      // из [homeEntryRoute].
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.12),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(
          opacity: animation.drive(CurveTween(curve: Curves.easeInOutSine)),
          child: RepaintBoundary(child: child),
        ),
      );
    },
  );
}

/// Сколько длится закрытие [lockRoute] (обратная анимация).
const Duration lockRouteReverseDuration = Duration(milliseconds: 340);

/// При автоматической блокировке данные скрыты с первого кадра.
Route<T> lockRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(lockRouteReverseDuration),
    reverseTransitionDuration: _routeDuration(lockRouteReverseDuration),
    pageBuilder: (context, animation, secondaryAnimation) =>
        PopScope(canPop: false, child: page),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        ColoredBox(
          key: const ValueKey('lock_cover'),
          color: Theme.of(context).colorScheme.surface,
          child: _profileFade(context, animation, secondaryAnimation, child),
        ),
  );
}

/// Keep the outgoing PIN visible under the new splash until it fades in.
Route<T> unlockSplashRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(const Duration(milliseconds: 520)),
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, animation, secondaryAnimation) =>
        PopScope(canPop: false, child: page),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(
          opacity: animation.drive(CurveTween(curve: Curves.easeInOutSine)),
          child: child,
        ),
  );
}

/// Select bar styling from the layer actually painted behind the bars.
/// Android 15+ reserves the status bar's color for the content under it;
/// older phones can use the provided opaque color as a matching fallback.
SystemUiOverlayStyle surfaceSystemBars(Brightness brightness, Color surface) {
  final icons = brightness == Brightness.dark
      ? Brightness.light
      : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: surface,
    statusBarBrightness: brightness,
    statusBarIconBrightness: icons,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
    systemNavigationBarIconBrightness: icons,
  );
}

class BootScreenSystemBars extends StatelessWidget {
  final Widget child;

  const BootScreenSystemBars({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: surfaceSystemBars(
        theme.brightness,
        dark
            ? theme.colorScheme.surface
            : theme.colorScheme.surfaceContainerLowest,
      ),
      child: child,
    );
  }
}

/// Общий фон заставки и PIN: при проявке цвет не меняется.
BoxDecoration bootScreenDecoration(BuildContext context) {
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: theme.brightness == Brightness.dark
          ? [
              cs.surface,
              cs.surfaceContainerLow,
              Color.lerp(cs.surface, cs.primaryContainer, 0.28)!,
            ]
          : [
              cs.surfaceContainerLowest,
              cs.surface,
              Color.lerp(cs.surface, cs.primaryContainer, 0.35)!,
            ],
    ),
  );
}

/// Обновление без PIN проходит через фон заставки.
Route<T> refreshSplashRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(const Duration(milliseconds: 420)),
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, animation, secondaryAnimation) =>
        PopScope(canPop: false, child: page),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final cover = animation.drive(
        CurveTween(
          curve: const Interval(0, 0.48, curve: Curves.easeInOutCubic),
        ),
      );
      final reveal = animation.drive(
        CurveTween(
          curve: const Interval(0.48, 1, curve: Curves.easeInOutCubic),
        ),
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          FadeTransition(
            key: const ValueKey('refresh_cover'),
            opacity: cover,
            child: DecoratedBox(decoration: bootScreenDecoration(context)),
          ),
          FadeTransition(
            key: const ValueKey('refresh_reveal'),
            opacity: reveal,
            child: child,
          ),
        ],
      );
    },
  );
}

/// Лёгкий вход на ДОМАШНИЙ экран после сплэша/PIN.
///
/// В отличие от [slideUpRoute] — НИКАКОГО движения: только мягкий
/// crossfade с едва заметным масштабом. Дом содержит сразу 4 экрана
/// (PageView + keepAlive), поэтому тяжёлый slide+scale на весь контент на
/// первом кадре после сплэша выглядел как «подтормоз»: GPU
/// перефильтровывал большой слой по кадру перехода.
///
/// Сделано ещё мягче: 320 мс и симметричная кривая [Curves.easeInOutCubic]
/// (вход и выход с нулевой скоростью). Масштаб убран совсем — на слабом GPU
/// он давал едва заметный «толчок» в первом кадре, а чистый кросс-фейд
/// читается как одно плавное проявление.
///
/// Без blur/saveLayer (дорого на слабом GPU), без SlideTransition
/// (полупрозрачный слайд «размазывал» текст).
Route<T> homeEntryRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(const Duration(milliseconds: 560)),
    reverseTransitionDuration: _routeDuration(
      const Duration(milliseconds: 220),
    ),
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      // Same gradient as the outgoing splash: no intermediate solid-color
      // flash, and no movement or resampling of the Home content.
      return DecoratedBox(
        key: const ValueKey('home_cover'),
        decoration: bootScreenDecoration(context),
        child: FadeTransition(
          opacity: animation.drive(CurveTween(
            curve: const Interval(.035, 1, curve: Curves.easeInOutSine),
          )),
          child: RepaintBoundary(child: child),
        ),
      );
    },
  );
}

/// Плавный переход снизу вверх для диалогов.
Route<T> fadeRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(const Duration(milliseconds: 300)),
    reverseTransitionDuration: _routeDuration(
      const Duration(milliseconds: 200),
    ),
    pageBuilder: (context, animation, secondaryAnimation) =>
        BackPreview(child: page),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.05),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

const _profileDuration = Duration(milliseconds: 300);

Widget _profileFade(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) => FadeTransition(
  opacity: animation.drive(CurveTween(curve: Curves.easeInOutCubic)),
  child: RepaintBoundary(child: child),
);

Route<T> profileRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(_profileDuration),
    reverseTransitionDuration: _routeDuration(
      const Duration(milliseconds: 240),
    ),
    pageBuilder: (context, animation, secondaryAnimation) =>
        BackPreview(child: page),
    // BackPreview already isolates the page. Reuse that layer on entry
    // and keep the fade independent of interactive back progress.
    transitionsBuilder: (_, animation, secondaryAnimation, child) =>
        FadeTransition(
          opacity: animation.drive(CurveTween(curve: Curves.easeInOutSine)),
          child: child,
        ),
  );
}

/// Только для кнопки на разблокированном главном экране. Если приложение
/// свернули во время перехода, при возврате PIN уже полностью непрозрачен.
class HomePinRoute extends PageRouteBuilder<void> {
  HomePinRoute(Widget page, {required this.onEntered})
    : super(
        settings: RouteSettings(name: page.runtimeType.toString()),
        transitionDuration: _routeDuration(_profileDuration),
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, animation, secondaryAnimation) =>
            PopScope(canPop: false, child: page),
        transitionsBuilder: _profileFade,
      );

  @override
  TickerFuture didPush() {
    final listener = AppLifecycleListener(onStateChange: _onLifecycleChange);
    final transition = super.didPush();
    transition.whenCompleteOrCancel(() {
      listener.dispose();
      onEntered();
    });
    return transition;
  }

  final VoidCallback onEntered;

  void _onLifecycleChange(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        controller?.isAnimating == true &&
        animation?.status == AnimationStatus.forward) {
      controller!.value = 1;
    }
  }
}

/// Плавный боковой переход (справа налево для входа, слева направо для выхода)
/// с лёгким затемнением фонового экрана.
///
/// Без BackdropFilter (blur) — он ронял кадры на Redmi Note 12. И без
/// FadeTransition: полупрозрачная страница поверх старого экрана выглядела
/// как «смазанный текст». Новая страница всегда НЕПРОЗРАЧНАЯ — текст
/// остаётся чётким, позади только лёгкое затемнение.
Route<T> slideSideRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    // Вход и выход мягче и чуть длиннее: с прежними 300/220 мс профиль
    // «влетал» и «выскакивал» — смена экрана читалась рывком. Кривая
    // [Motion.emphasized] (нулевая скорость на обоих концах) убирает
    // жёсткий старт и резкую остановку.
    transitionDuration: _routeDuration(const Duration(milliseconds: 380)),
    reverseTransitionDuration: _routeDuration(
      const Duration(milliseconds: 300),
    ),
    pageBuilder: (context, animation, secondaryAnimation) =>
        BackPreview(child: page),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Motion.emphasized,
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          // Лёгкое затемнение старого экрана — дёшево, без saveLayer/blur.
          FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeIn),
            child: const ColoredBox(color: Colors.black12),
          ),
          SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1, 0),
              end: Offset.zero,
            ).animate(curved),
            child: RepaintBoundary(child: child),
          ),
        ],
      );
    },
  );
}

// Keep route movement independent of the finger. Android delivers these
// events only for a predictive back gesture, not a regular back button.
class BackPreview extends StatefulWidget {
  const BackPreview({super.key, required this.child});
  final Widget child;
  @override
  State<BackPreview> createState() => _BackPreviewState();
}

class _BackPreviewState extends State<BackPreview>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final _amount = AnimationController(vsync: this);
  ModalRoute<dynamic>? _tracking;
  double _direction = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    final route = ModalRoute.of(context);
    if (route == null ||
        !route.isCurrent ||
        route.isFirst ||
        !route.isActive ||
        !route.animation!.isCompleted ||
        route.popGestureInProgress ||
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return false;
    }
    _tracking = route;
    _direction = event.swipeEdge == SwipeEdge.left ? 1 : -1;
    // Uncover the previous route while keeping the normal transition at rest.
    route.handleStartBackGesture(progress: .999999);
    _amount.value = event.progress;
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (_tracking != null) _amount.value = event.progress;
  }

  @override
  void handleCancelBackGesture() {
    final route = _tracking;
    _tracking = null;
    if (route == null) return;
    _amount
        .animateBack(
          0,
          duration: const Duration(milliseconds: 310),
          curve: Curves.easeOutCubic,
        )
        .whenCompleteOrCancel(route.handleCancelBackGesture);
  }

  @override
  void handleCommitBackGesture() {
    final route = _tracking;
    _tracking = null;
    if (route == null) return;
    if (route.popDisposition == RoutePopDisposition.doNotPop) {
      // Let PopScope save a draft or close search, exactly like the back key.
      _amount.animateBack(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
      route.handleCancelBackGesture();
      if (route.isCurrent) route.navigator?.maybePop();
    } else {
      route.handleCommitBackGesture();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _amount,
    child: RepaintBoundary(child: widget.child),
    builder: (_, child) {
      final t = Curves.easeOutSine.transform(_amount.value);
      return FractionalTranslation(
        translation: Offset(_direction * .026 * t, 0),
        child: Transform.scale(
          scale: 1 - .088 * t,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(34 * t),
            clipBehavior: t == 0 ? Clip.none : Clip.antiAlias,
            child: TickerMode(enabled: t == 0, child: child!),
          ),
        ),
      );
    },
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amount.dispose();
    super.dispose();
  }
}

// The Android window behind Flutter must match the visible custom scaffold.
/// Publish after layout to avoid rebuilding an ancestor during route build.
final routeSurface = ValueNotifier<Color?>(null);

class RouteSurface extends StatefulWidget {
  const RouteSurface({super.key, required this.color, required this.child});
  final Color color;
  final Widget child;

  @override
  State<RouteSurface> createState() => _RouteSurfaceState();
}

class _RouteSurfaceState extends State<RouteSurface> {
  static final _layers = <_RouteSurfaceState>[];

  static void _sync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      routeSurface.value = _layers.lastOrNull?.widget.color;
    });
  }

  @override
  void initState() {
    super.initState();
    _layers.add(this);
    _sync();
  }

  @override
  void didUpdateWidget(RouteSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.color != oldWidget.color) _sync();
  }

  @override
  void dispose() {
    _layers.remove(this);
    _sync();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
