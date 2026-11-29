import 'package:material_ui/material_ui.dart';

import 'ambient_loop.dart';
import 'perf_prefs.dart';

/// Уважение к СИСТЕМНОЙ настройке «убрать анимации» (Android: «Удалить
/// анимации» в специальных возможностях).
///
/// Зачем: в приложении есть постоянные декоративные циклы (дыхание свечения,
/// блики стекла, стая птиц, «глитч» чисел статистики). Человеку, который
/// попросил систему упростить анимации, они мешают, а на слабом GPU ещё и
/// жгут бюджет кадра. Здесь одна точка правды: декоративные петли и переходы
/// спрашивают [shouldReduceMotion] и выключаются, если движение не нужно.
///
/// Тумблер в настройках приложения — это НЕ про анимации, а про нагрузку:
/// см. [PerfPrefs] («Оптимизация»). Он анимации не трогает.
abstract final class MotionPrefs {
  MotionPrefs._();

  /// Живой флаг системного «убрать анимации»: виджеты с вечными циклами
  /// слушают его и останавливают контроллеры сразу при смене (см.
  /// [MotionAwareRepeat]).
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  /// Системный запрос «убрать анимации» без BuildContext.
  static bool get systemReduceMotion {
    try {
      return WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .disableAnimations;
    } catch (_) {
      return false;
    }
  }

  /// Итог для мест без контекста.
  static bool get shouldReduceMotion => systemReduceMotion || enabled.value;

  /// Vsync для вечного декоративного цикла: ровный шаг ~30 fps, общий на все
  /// такие циклы.
  ///
  /// Было 60: на 60-герцовой панели это значило, что фон темы (ленты, снег,
  /// дождь, гексагоны) перерисовывается КАЖДЫЙ кадр — 11.5 мс растровки на
  /// экран настроек, 80 % кадров мимо бюджета, хотя содержимое менялось на
  /// 1–2 мс. Для медленного декора 30 fps глазом не отличается, а стоит
  /// вдвое дешевле: кадры декора идут через один, и на «свободных» кадрах
  /// приложение рисует только контент.
  ///
  /// Прежний довод против 30 fps («темп ниже 50 откатывал бюджет к 8.3 мс»)
  /// больше не действует: бюджет кадра теперь берётся из режима окна
  /// (см. `DisplayMode.readState`), а не из фактического темпа кадров.
  static TickerProvider ambient(TickerProvider inner) =>
      FpsCapVsync(inner, fps: 30);

  /// Vsync для декоративной петли, которой нужна плавность, но не полная
  /// частота экрана: не чаще 60 тиков в секунду. На 60 Гц экране это ровно
  /// полная частота, на 120 Гц — каждый второй кадр.
  static TickerProvider capped(TickerProvider inner, {int fps = 60}) =>
      FpsCapVsync(inner, fps: fps);

  static bool _installed = false;

  /// Подписывается на системный флаг. Вызывается один раз из `main` до
  /// `runApp`.
  static void install() {
    if (_installed) return;
    _installed = true;
    try {
      WidgetsBinding.instance.addObserver(_MotionObserver());
    } catch (_) {}
    sync();
  }

  /// Приводит живой флаг к текущему системному значению.
  static void sync() {
    enabled.value = systemReduceMotion;
  }
}

/// Системный «убрать анимации» может включиться и выключиться на ходу —
/// тогда ускорение нужно пересчитать без перезапуска приложения.
class _MotionObserver extends WidgetsBindingObserver {
  @override
  void didChangeAccessibilityFeatures() => MotionPrefs.sync();
}

/// Миксин для виджетов с бесконечными декоративными циклами: следит за
/// тумблером «убрать анимации» и останавливает/запускает контроллеры.
///
/// Использование:
/// ```dart
/// class _FooState extends State<Foo> with SingleTickerProviderStateMixin,
///     MotionAwareRepeat {
///   late final AnimationController _ctrl = ambientRepeat(
///     AnimationController(vsync: this, duration: const Duration(seconds: 2)),
///   );
/// }
/// ```
mixin MotionAwareRepeat<T extends StatefulWidget> on State<T> {
  final List<AnimationController> _motionCtrls = [];
  final List<bool> _motionReverse = [];
  bool _motionListenerAttached = false;

  /// Приложение на переднем плане. В фоне вечные циклы не должны крутиться:
  /// система всё равно не рисует кадры, а при возврате старый `Ticker`
  /// догонял бы пропущенное время и фаза прыгала бы вперёд. Останавливаем
  /// контроллеры на паузе и запускаем их с текущего значения при возврате —
  /// это и есть плавный stop/play без скачка.
  bool _appActive = true;
  final _MotionLifecycleObserver _lifeObserver = _MotionLifecycleObserver();

  /// Что крутилось ДО ухода в фон. На возврате запускаем только эти
  /// контроллеры: `_applyMotion` без фильтра поднимал и те, что были
  /// остановлены намеренно (пауза музыки, погашенный оверлей), и после
  /// каждого возврата оживало больше декора, чем нужно.
  final Set<AnimationController> _pausedByLifecycle = <AnimationController>{};

  /// Виден ли виджет по [TickerMode].
  ///
  /// Вечные циклы идут через [AmbientVsync]/[FpsCapVsync], а те создают СВОЙ
  /// `Ticker` (нужен `dispose`, чтобы снимать его с общих часов декора).
  /// Собственный тикер не подписан на `TickerMode`, поэтому скрытая вкладка
  /// PageView или экран под другим маршрутом продолжали бы просить кадры.
  /// Здесь читаем `TickerMode` сами и гасим контроллеры, пока нас не видно.
  bool _tickerVisible = true;

  /// Движение сейчас не нужно никому: системный «убрать анимации» или нас
  /// не видно (скрытая вкладка, экран под другим маршрутом).
  ///
  /// Модалка здесь БЫЛА, и это оказалось ошибкой: под листом живёт не только
  /// фон, но и сам лист. Флаг гасил контроллеры у всех сразу — замирали и
  /// анимации внутри листа (значок отправки в чате Ады, прогресс, «сочиняю»).
  /// Движение при открытом листе стоит копейки по сравнению с тем, что оно
  /// полностью пропадает.
  @protected
  bool get motionPaused =>
      MotionPrefs.shouldReduceMotion || !_tickerVisible || !_appActive;

  @override
  void initState() {
    super.initState();
    _lifeObserver.onState = _onAppLifecycle;
    WidgetsBinding.instance.addObserver(_lifeObserver);
  }

  void _onAppLifecycle(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active == _appActive) return;
    _appActive = active;
    if (active) {
      // Часы декора после простоя гасятся; возврат в приложение — такой же
      // сигнал, как касание, иначе циклы останутся стоять до первого тапа.
      pokeDecorClock();
      _applyMotion(onlyPaused: true);
      _pausedByLifecycle.clear();
    } else {
      _pausedByLifecycle
        ..clear()
        ..addAll(_motionCtrls.where((c) => c.isAnimating));
      _applyMotion();
    }
  }

  void _ensureMotionListener() {
    if (_motionListenerAttached) return;
    MotionPrefs.enabled.addListener(_applyMotion);
    _motionListenerAttached = true;
  }

  /// Регистрирует вечный цикл: контроллер крутится, только если движение
  /// разрешено. Возвращает тот же контроллер для удобной инициализации.
  AnimationController ambientRepeat(
    AnimationController controller, {
    bool reverse = false,
  }) {
    _motionCtrls.add(controller);
    _motionReverse.add(reverse);
    _ensureMotionListener();
    if (!motionPaused) {
      controller.repeat(reverse: reverse);
    }
    return controller;
  }

  /// Подписаться на тумблер БЕЗ регистрации контроллера — для виджетов с
  /// условным повтором (зависит от `active`), которые переопределяют
  /// [onMotionChanged] и сами решают, что перезапустить.
  void watchMotion() => _ensureMotionListener();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _tickerVisible) return;
    _tickerVisible = visible;
    _applyMotion();
  }

  /// Хук на смену тумблера. Переопределяйте, если у виджета свой критерий
  /// «крутиться или нет» (например, активный таймер).
  @protected
  void onMotionChanged() {}

  void _applyMotion({bool onlyPaused = false}) {
    if (!mounted) return;
    final frozen = motionPaused;
    for (var i = 0; i < _motionCtrls.length; i++) {
      final c = _motionCtrls[i];
      if (frozen) {
        c.stop();
      } else if (!c.isAnimating &&
          (!onlyPaused || _pausedByLifecycle.contains(c))) {
        c.repeat(reverse: _motionReverse[i]);
      }
    }
    onMotionChanged();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_lifeObserver);
    if (_motionListenerAttached) {
      MotionPrefs.enabled.removeListener(_applyMotion);
    }
    super.dispose();
  }
}

/// Наблюдатель жизненного цикла для [MotionAwareRepeat]: сам миксин не может
/// реализовать весь интерфейс [WidgetsBindingObserver], поэтому подписываем
/// отдельный маленький объект.
class _MotionLifecycleObserver extends WidgetsBindingObserver {
  void Function(AppLifecycleState state)? onState;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      onState?.call(state);
}
