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

/// Переход к PIN-экрану и обратно — СИММЕТРИЧНЫЙ кросс-фейд.
///
/// Раньше блокировка «въезжала» снизу ([slideUpRoute]): домашний экран
/// уезжал вверх, а на разблокировке (в сплэш) шёл уже другой переход —
/// вход и выход выглядели как два разных жеста, и «замок» читался рывком.
/// Здесь одна и та же мягкая проявка в обе стороны (время вперёд = время
/// назад) плюс едва заметный масштаб: экран будто наплывает на место, без
/// движения вверх-вниз. Без blur/saveLayer — дёшево для слабого GPU.
///
/// [coverContent] — непрозрачная подложка под проявкой. Нужна в ОБЕ
/// стороны: при блокировке поверх открытого приложения (иначе приватный
/// контент просвечивает все 340 мс), а при разблокировке — потому что
/// `pushAndRemoveUntil` уже снёс PIN-маршрут, и чистая проявка нового
/// экрана показывает пустой навигатор, пока прозрачность не дойдёт до 1.
/// Подложка стоит НЕ под `FadeTransition`, а вокруг него: фон непрозрачен
/// с первого кадра, а проявляется только содержимое.
Route<T> lockRoute<T>(Widget page, {bool coverContent = false}) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(lockRouteReverseDuration),
    reverseTransitionDuration: _routeDuration(lockRouteReverseDuration),
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeInOutCubic,
      );
      // Только fade — БЕЗ масштаба. Масштаб на весь экран ПИН-экрана
      // (медальон с бесконечным циклом + стеклянный витраж) заставлял GPU
      // каждый кадр перефильтровывать большой слой, и разблокировка
      // («после ввода пинкода») читалась лагом. Чистая проявка дешёвая.
      final fade = FadeTransition(opacity: curved, child: child);
      if (!coverContent) return fade;
      return ColoredBox(
        key: const ValueKey('lock_cover'),
        color: Theme.of(context).colorScheme.surface,
        child: fade,
      );
    },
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

/// Обновление через один переход с непрозрачной подложкой между экранами.
/// С PIN подложка закрывает прежний экран сразу, до появления цифр.
Route<T> refreshEntryRoute<T>(Widget page, {required bool protected}) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(const Duration(milliseconds: 420)),
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, animation, secondaryAnimation) =>
        PopScope(canPop: false, child: page),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final cover = protected
          ? const AlwaysStoppedAnimation<double>(1)
          : animation.drive(
              CurveTween(
                curve: const Interval(0, 0.48, curve: Curves.easeInOutCubic),
              ),
            );
      final reveal = animation.drive(
        CurveTween(
          curve: Interval(
            protected ? 0 : 0.48,
            1,
            curve: Curves.easeInOutCubic,
          ),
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

/// Вход и выход профиля — симметричная мягкая проявка, без движения слоя.
///
/// Профиль тяжёлый (аватарка, талисманы, музыка, рейтинг), и любой
/// полноэкранный слайд — даже на 3.5 % — на слабом GPU читался рывком на
/// выходе. Здесь не двигается ничего: только прозрачность, одна и та же
/// кривая в обе стороны. Выход не «выскакивает» и не догоняется отдельной
/// анимацией.
Route<T> profileRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: page.runtimeType.toString()),
    transitionDuration: _routeDuration(const Duration(milliseconds: 300)),
    reverseTransitionDuration: _routeDuration(
      const Duration(milliseconds: 240),
    ),
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Curves.easeInOutCubic,
        ),
        child: RepaintBoundary(child: child),
      );
    },
  );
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
