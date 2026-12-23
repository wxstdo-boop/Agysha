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
    pageBuilder: (context, animation, secondaryAnimation) => page,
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
        child: FadeTransition(opacity: curved, child: child),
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
          opacity: animation.drive(CurveTween(curve: Curves.easeInOutSine)),
          child: child,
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
    pageBuilder: (context, animation, secondaryAnimation) => page,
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
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionsBuilder: _profileFade,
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
    pageBuilder: (context, animation, secondaryAnimation) => page,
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
