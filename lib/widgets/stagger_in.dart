import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Каскадное появление блока при открытии экрана.
///
/// Каждый [StaggerIn] проявляет блок (fade + подъём снизу) с задержкой
/// `index * step`. Дёшево для GPU: только Transform/Opacity, без saveLayer
/// и blur.
class StaggerIn extends StatefulWidget {
  /// Когда [suppressEntrance] = true, виджет стартует СРАЗУ в конечном
  /// состоянии (без fade+подъёма). Нужно для drag-proxy: ReorderableListView
  /// пересоздаёт перетаскиваемый элемент в оверлее, и без этого каскад
  /// «входа» проигрывался бы заново прямо во время драга — текст внутри
  /// карточки «прыгал» при поднятии. Флаг выставляется buildDragProxy
  /// на время монтирования прокси и снимается после кадра.
  static bool suppressEntrance = false;

  final int index;
  final bool gentle;
  final Duration step;
  final Duration duration;

  /// Дополнительная задержка ПЕРЕД началом каскада. Нужна экранам, которые
  /// монтируются во время переходной анимации роута (например, главный экран
  /// при запуске): без неё каскад успевает отыграть «за шторкой» перехода и
  /// список появляется уже готовым — резко. С ней элементы проявляются
  /// каскадом уже на видимом экране.
  final Duration extraDelay;

  /// false — блок монтируется сразу в конечном состоянии, без fade+подъёма.
  /// Нужно ленивым спискам: плитка, впервые построенная при прокрутке,
  /// должна быть видна немедленно, а не ждать `index * step` (в длинном
  /// списке это до 600 мс задержки плюс 380 мс проявления — на скорости
  /// листания человек видит пустые места).
  final bool animate;

  /// Общий контроллер каскада. Когда задан, плитка не заводит ни своего
  /// контроллера, ни таймера: фаза входа считается от одного тика, поэтому
  /// карточки проявляются ровным шагом, без рассыпающихся по кадрам стартов.
  final Animation<double>? clock;

  /// Полная длительность [clock] — по ней задержка [step] переводится в фазу.
  final Duration clockDuration;

  final Widget child;

  const StaggerIn({
    super.key,
    required this.index,
    this.gentle = false,
    this.step = const Duration(milliseconds: 55),
    this.duration = const Duration(milliseconds: 380),
    this.extraDelay = Duration.zero,
    this.animate = true,
    this.clock,
    this.clockDuration = const Duration(milliseconds: 760),
    required this.child,
  });

  @override
  State<StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<StaggerIn>
    with SingleTickerProviderStateMixin {
  /// Свой контроллер — только когда общий такт [StaggerIn.clock] не задан.
  AnimationController? _ctrl;

  /// Задержка входа. Именно `Timer`, а не `Future.delayed`: таймер можно
  /// отменить в `dispose`, и ушедший из списка элемент не держит своё
  /// состояние живым до конца задержки (до 600 мс).
  Timer? _delay;

  bool get _static => StaggerIn.suppressEntrance || !widget.animate;

  /// Линейный прогресс входа плитки при общем такте: 0 — ещё не началась,
  /// 1 — карточка на месте.
  double _clockProgress(double clockValue) {
    final totalMs = widget.clockDuration.inMilliseconds;
    if (totalMs <= 0) return 1;
    final durationMs = math.max(1, widget.duration.inMilliseconds);
    // Хвост каскада не может вылезти за общий контроллер.
    final maxDelay = math.max(0, totalMs - durationMs).toDouble();
    final delayMs = math.min(
      widget.index * widget.step.inMilliseconds +
          widget.extraDelay.inMilliseconds,
      maxDelay,
    );
    final elapsedMs = clockValue * totalMs - delayMs;
    return (elapsedMs / durationMs).clamp(0.0, 1.0);
  }

  /// Решено один раз при монтировании: плитка входит с анимацией или сразу
  /// стоит на месте. Флаг из widget.animate читать в build нельзя: список
  /// пересобирается на каждом кадре смены темы, `animate` у уже смонтированных
  /// плиток становится false, и подмена дерева посреди каскада роняла и
  /// пересоздавала содержимое карточек (карусель теряла жест и позицию).
  late final bool _entranceActive = !_static;

  @override
  void initState() {
    super.initState();
    // Внутри drag-proxy элемент монтируется заново — стартуем сразу
    // в финальном состоянии, чтобы входная анимация не «скакала»
    // во время перетаскивания.
    if (!_entranceActive || widget.clock != null) return;
    final ctrl = AnimationController(vsync: this, duration: widget.duration);
    _ctrl = ctrl;
    // Кап задержки: в длинных списках (30+ карточек) хвостовые элементы
    // не ждут index*step секунд, а появляются максимум через полсекунды.
    final raw = widget.index * widget.step.inMilliseconds;
    final capped = raw > 600 ? 600 : raw;
    final delay = capped + widget.extraDelay.inMilliseconds;
    _delay = Timer(Duration(milliseconds: delay), () {
      if (mounted) ctrl.forward();
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _ctrl?.dispose();
    super.dispose();
  }

  Widget _pose(double progress, Widget? child) {
    final t = (widget.gentle ? Curves.easeInOutSine : Curves.easeOutCubic).transform(progress);
    // Масштаб не трогаем: карточки меряются тестами по реальному
    // размеру, а «сжатый вход» искажал их на время каскада.
    return Opacity(
      opacity: widget.gentle ? t : Curves.easeOutQuart.transform(progress),
      child: Transform.translate(
        offset: Offset(0, (widget.gentle ? 6 : 16) * (1 - t)),
        // Граница перерисовки под прозрачностью: содержимое карточки
        // растеризуется один раз и потом только композитится с новой альфой.
        child: RepaintBoundary(child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Форма дерева всегда одна и та же (AnimatedBuilder → Opacity → Transform
    // → RepaintBoundary → child): если при пересборке родителя вернуть дочерний
    // виджет напрямую вместо AnimatedBuilder, Flutter пересоздаст всё поддерево,
    // и состояние карточки (карусель, нажатие) сбросится.
    final clock = widget.clock;
    final ctrl = _ctrl;
    final animation = !_entranceActive
        ? const AlwaysStoppedAnimation<double>(1)
        : clock ?? ctrl ?? const AlwaysStoppedAnimation<double>(1);
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        if (!_entranceActive) return _pose(1, child);
        final progress = clock != null
            ? _clockProgress(clock.value)
            : ctrl?.value ?? 1;
        return _pose(progress, child);
      },
      child: widget.child,
    );
  }
}
