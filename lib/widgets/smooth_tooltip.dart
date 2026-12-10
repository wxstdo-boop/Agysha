import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import '../l10n/translations.dart';
import '../utils/motion_prefs.dart';
import 'press_scale.dart';

/// Стиль текста тултипа — один и тот же для замера и для отрисовки,
/// иначе пузырь не совпадёт с реальным текстом.
const TextStyle _kTooltipTextStyle = TextStyle(
  fontSize: 12,
  height: 1.2,
  fontWeight: FontWeight.w500,
);

const Duration _kEnter = Duration(milliseconds: 340);
const Duration _kExit = Duration(milliseconds: 400);
const double _kRadius = 9;
const double _kArrowW = 13;
const double _kArrowH = 6;
const double _kPadX = 11;
const double _kPadY = 6;

/// Общий реестр активных пузырей по тексту подсказки. При переходе между
/// экранами старые и новые экземпляры SmoothTooltip (например, таблетки
/// разделов) одновременно снимают/ставят пузырь для ОДНОГО И ТОГО ЖЕ текста —
/// в общем оверлее они налезали друг на друга и подсказка «показывалась по
/// два раза». Реестр хранит живые СОСТОЯНИЯ владельцев по тексту: перед новым
/// показом для данного текста все ЧУЖИЕ пузыри той же подписи принудительно
/// гасятся (вместе со своими таймерами), поэтому в оверлее одновременно
/// существует не более одного пузыря на подпись.
///
/// Раньше реестр хранил только OverlayEntry, а состояния чужих владельцев
/// оставались «живыми»: их отложенные таймеры продолжали тикать и заново
/// показывали пузырь уже после снятия — отсюда «тултип появляется по много
/// раз» и «вечное» самопоявление при переходах между экранами.
final Map<String, Set<_SmoothTooltipState>> _activeTips =
    <String, Set<_SmoothTooltipState>>{};

/// Гасит все ЧУЖИЕ пузыри с тем же текстом и регистрирует [keep].
void _purgeForeignTips(String msg, _SmoothTooltipState keep) {
  final set = _activeTips[msg];
  if (set != null) {
    for (final s in set.toList()) {
      if (!identical(s, keep)) s._forceHide();
    }
  }
  (_activeTips[msg] ??= <_SmoothTooltipState>{}).add(keep);
}

/// Снимает [state] с реестра (при гашении пузыря или смерти владельца).
void _unregisterTip(String msg, _SmoothTooltipState state) {
  final set = _activeTips[msg];
  if (set == null) return;
  set.remove(state);
  if (set.isEmpty) _activeTips.remove(msg);
}

/// Всплывающая подсказка со стрелкой-указателем.
///
/// - Размер пузыря считается ТОЧНО (TextPainter): текст никогда не вылезает
///   за границы, а пузырь центрируется ровно на кнопке, стрелка указывает на
///   её центр.
/// - Пузырь и стрелка — ОДНА закрашенная фигура (см. [_BubblePainter]): у
///   стрелки нет отдельной полупрозрачной подложки, поэтому указатель не
///   темнее и не «стекляннее» самого пузыря.
/// - Появление при зажатии, исчезание плавное (кроме системной настройки сокращения движения): и при
///   отпускании, и при повторном нажатии, и при уходе с экрана — пузырь
///   доигрывает фейд даже после того, как виджет-владелец уже удалён.
class SmoothTooltip extends StatefulWidget {
  final String message;
  final Duration? waitDuration;
  final Duration showDuration;

  /// Disable the duplicate spoken hint when the control has this exact label.
  final bool excludeFromSemantics;

  /// Показывать СВЕРХУ кнопки (стрелка снизу). Если false и сверху нет
  /// места — уходит вниз автоматически.
  final bool preferredAbove;
  final Widget child;

  const SmoothTooltip({
    super.key,
    required this.message,
    this.waitDuration,
    this.showDuration = const Duration(milliseconds: 1200),
    this.excludeFromSemantics = false,
    this.preferredAbove = true,
    required this.child,
  });

  @override
  State<SmoothTooltip> createState() => _SmoothTooltipState();
}

class _SmoothTooltipState extends State<SmoothTooltip> {
  final GlobalKey _anchorKey = GlobalKey();
  Timer? _showTimer;
  Timer? _hideTimer;
  Timer? _backstop;
  Timer? _routeMonitor;
  OverlayEntry? _entry;
  _TipShellState? _shell;
  bool _showing = false;
  bool _pointerDown = false;
  bool _reshowPending = false;

  // Геометрия текущего пузыря (считается один раз на показ).
  double _w = 0;
  double _unitH = 0;
  bool _above = true;

  // Стиль, разрешённый из DefaultTextStyle КНОПКИ (шрифт приложения).
  // Пузырь живёт в OverlayEntry — выше Material, где Flutter подставляет
  // fallback-стиль (monospace + жёлтое двойное подчёркивание). Без явного
  // стиля замер и отрисовка шли бы РАЗНЫМИ шрифтами: пузырь выходил уже
  // текста, и последняя буква обрезалась.
  TextStyle _textStyle = _kTooltipTextStyle;
  // Точный масштаб шрифта якоря (кнопки). Пузырь живёт в OverlayEntry и
  // наследует textScaler из контекста оверлея - он МОЖЕТ НЕ СОВПАДАТЬ с
  // context-ом кнопки (отдельная ветка MediaQuery, динамический масштаб
  // шрифта на разных экранах). Если замерить текст на масштабе кнопки, а
  // отрисовать на масштабе оверлея, пузырь выйдет уже текста и последние
  // буквы обрежутся (TextOverflow.clip). Храним явный textScaler якоря и
  // применяем его К ОДНОЙ И ТОЙ ЖЕ мере замера и отрисовки - иначе
  // «пол текста не видно».
  TextScaler? _textScaler;

  @override
  void dispose() {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    _backstop?.cancel();
    _routeMonitor?.cancel();
    _unregisterTip(widget.message, this);
    final shell = _shell;
    final entry = _entry;
    _shell = null;
    _entry = null;
    _showing = false;
    if (shell != null && shell.mounted) {
      shell.detachAndFadeOut();
    } else if (entry != null) {
      try {
        entry.remove();
      } catch (_) {}
    }
    super.dispose();
  }

  /// Экстренно снять пузырь (владелец умер/сменился, либо чужой экземпляр с
  /// той же подписью перехватил показ) — ВМЕСТЕ со всеми отложенными
  /// таймерами. Без отмены таймеров отложенный `_hide`/`_show` дёрнул бы уже
  /// снятый OverlayEntry, а состояние навсегда осталось бы «показывающим».
  void _forceHide() {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    _backstop?.cancel();
    _routeMonitor?.cancel();
    _showTimer = null;
    _hideTimer = null;
    _backstop = null;
    _reshowPending = false;
    _pointerDown = false;
    _showing = false;
    _shell = null;
    final e = _entry;
    _entry = null;
    if (e != null) {
      try {
        e.remove();
      } catch (_) {}
    }
    _unregisterTip(widget.message, this);
  }

  // ── Жесты ──────────────────────────────────────────────────────────

  bool get _reduceMotion =>
      MotionPrefs.shouldReduceMotion || MediaQuery.disableAnimationsOf(context);

  void _onDown() {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    _backstop?.cancel();
    _pointerDown = true;
    // Тултип показан — убираем ЕГО ЖЕ плавным фейдом (не мгновенно) и
    // показываем заново, когда он догорит: никаких «мёртвых» щелчков.
    final wasShowing = _showing;
    _reshowPending = wasShowing;
    if (wasShowing) {
      _showing = false;
      final shell = _shell;
      if (shell != null && shell.mounted) {
        shell.fadeOut();
      } else {
        _dropExisting();
      }
    }
    _showTimer = Timer(
      wasShowing
          ? (_reduceMotion ? Duration.zero : _kExit)
          : (widget.waitDuration ?? const Duration(milliseconds: 200)),
      _show,
    );
  }

  void _onUp() {
    _pointerDown = false;
    // Отпустил — даём дочитать showDuration, затем плавно прячем.
    if (_showing) {
      _hideTimer?.cancel();
      _hideTimer = Timer(widget.showDuration, _hide);
    }
    // Перепоявление после плавного гашения НЕ отменяем: иначе короткий
    // «нажал-отпустил» оставлял кнопку вообще без подсказки.
    if (!_reshowPending) _showTimer?.cancel();
  }

  void _onCancel() {
    _onUp();
  }

  // ── Показ / скрытие ───────────────────────────────────────────────

  void _show() {
    if (!mounted || widget.message.isEmpty) return;
    // Не показываем подсказку, если экран-владелец уже НЕ на вершине: при
    // переходе на другой экран отложенный таймер иначе «выстреливал» пузырём
    // поверх нового экрана (и так — на каждом переходе), а вернувшись, можно
    // было получить ещё и накопленные пузыри. Показываем только своё.
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    final anchor = _anchorKey.currentContext;
    final box = anchor?.findRenderObject();
    if (anchor == null || box is! RenderBox || !box.hasSize || !box.attached) {
      return;
    }
    final overlay = Overlay.of(context);
    final oBox = overlay.context.findRenderObject();
    if (oBox is! RenderBox || !oBox.hasSize) return;

    // Точная геометрия: пузырь строится ровно по измеренному тексту.
    _textStyle = DefaultTextStyle.of(
      context,
    ).style.merge(_kTooltipTextStyle).copyWith(decoration: TextDecoration.none);
    // Явный масштаб шрифта якоря: замер и отрисовка обязаны совпадать,
    // иначе пузырь оказывается уже реального текста.
    _textScaler = MediaQuery.textScalerOf(context);
    final size = _measure(oBox.size.width, _textScaler);
    _w = size.width;
    _unitH = size.height;
    final pos = box.localToGlobal(Offset.zero, ancestor: oBox);
    final gap = 7.0;
    final belowTop = pos.dy + box.size.height + gap;
    final aboveTop = pos.dy - _unitH - gap;
    _above = widget.preferredAbove && aboveTop >= 8.0;
    // Защита от RangeError: если пузырь высокий/широкий (длинный текст на
    // несколько строк) и не влазится в оверлей — привязываем его к ближайшей
    // границе вместо падения.
    final maxTop = (oBox.size.height - _unitH - 4.0).clamp(
      4.0,
      double.infinity,
    );
    final top = (_above ? aboveTop : belowTop).clamp(4.0, maxTop);
    final maxLeft = (oBox.size.width - _w - 6.0).clamp(6.0, double.infinity);
    final left = (pos.dx + box.size.width / 2 - _w / 2).clamp(6.0, maxLeft);

    _dropExisting(); // на случай остатков предыдущего показа
    _showing = true;
    _reshowPending = false;
    final message = widget.message;
    final reduceMotion = _reduceMotion;
    bool removed = false;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _TipShell(
        message: message,
        reduceMotion: reduceMotion,
        top: top,
        left: left,
        width: _w,
        above: _above,
        textStyle: _textStyle,
        textScaler: _textScaler,
        onReady: _attachShell,
        remove: () {
          if (removed) return;
          removed = true;
          if (entry.mounted) {
            // An owner can replace the entry while an old exit is queued.
            // OverlayEntry.mounted may stay true until the next frame.
            try {
              entry.remove();
            } catch (_) {}
          }
        },
        onGone: () => _gone(entry),
      ),
    );
    // Перед вставкой гасим ЧУЖИЕ пузыри с той же подписью — иначе при
    // переходе между экранами дубль налезает и подсказка показывается дважды.
    _purgeForeignTips(widget.message, this);
    _entry = entry;
    overlay.insert(entry);
    // A route can be covered without disposing its button. In that case its
    // pointer-up and the usual hide timer may never arrive, so watch route
    // visibility while this overlay is alive and fade it as soon as it is
    // covered.
    _routeMonitor?.cancel();
    _routeMonitor = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      final activeRoute = ModalRoute.of(context);
      if (activeRoute != null && !activeRoute.isCurrent) _hide();
    });
    // Абсолютная страховка от «залипания»: даже если up/cancel потерялись
    // (смена экрана, системное окно) — подсказка уйдёт сама.
    _backstop?.cancel();
    // A missing pointer-up (for example, opening another app while holding
    // the control) must never leave an overlay or its registry entry alive.
    // Keep this independent of pointer state and force-remove the entry if
    // the normal fade path did not finish.
    final backstopDelay = widget.showDuration + const Duration(seconds: 2);
    _backstop = Timer(
      backstopDelay < const Duration(seconds: 8)
          ? const Duration(seconds: 8)
          : backstopDelay,
      _forceHide,
    );
    // Палец уже отпущен (этот показ догонял чужое гашение) — живём ровно
    // showDuration, а не до страховочного таймера.
    if (!_pointerDown) {
      _hideTimer = Timer(widget.showDuration, _hide);
    }
  }

  void _hide() {
    if (!_showing) return;
    _routeMonitor?.cancel();
    _routeMonitor = null;
    _hideTimer?.cancel();
    _backstop?.cancel();
    final shell = _shell;
    if (shell != null && shell.mounted) {
      shell.fadeOut();
    } else {
      _dropExisting();
    }
  }

  /// Пузырь сам сообщил, что его больше нет в оверлее.
  /// Гасим связи только если речь о НАСТОЯЩЕМ показе: старый пузырь,
  /// доигрывающий фейд после повторного нажатия, не должен «уронить» новый.
  void _gone(OverlayEntry entry) {
    if (_entry != entry) return;
    _entry = null;
    _shell = null;
    _showing = false;
    _unregisterTip(widget.message, this);
    _backstop?.cancel();
    _routeMonitor?.cancel();
    _routeMonitor = null;
  }

  /// Пузырь снят с оверлея владельцем.
  void _dropExisting() {
    _backstop?.cancel();
    _routeMonitor?.cancel();
    _routeMonitor = null;
    _showing = false;
    _shell = null;
    final e = _entry;
    _entry = null;
    if (e != null) {
      try {
        e.remove();
      } catch (_) {}
    }
    _unregisterTip(widget.message, this);
  }

  void _attachShell(_TipShellState shell) {
    _shell = shell;
  }

  // ── Точная геометрия пузыря ────────────────────────────────────────

  Size _measure(double overlayW, TextScaler? scaler) {
    // Доступная ширина текста: от края оверлея отступаем левый/правый
    // clamp-запас пузыря (по 6) и его горизонтальные паддинги (по [_kPadX]).
    // Долгая подсказка переносится на 2-4 строки, а высота пузыря считается
    // РЕАЛЬНО по числу строк (TextPainter, maxLines: 4).
    // Шкалу шрифта берём из MediaQuery (TextScaler): без неё TextPainter
    // меряет на unit-scale, а реальный Text рисуется на системном масштабе
    // шрифта — пузырь выходит меньше текста и буквы «заезжают».
    final textScaler = scaler ?? TextScaler.linear(1.0);
    // Доступная ширина текста (оверлей минус клин-запасы и паддинги).
    final maxTextW = (overlayW - 12 - 2 * _kPadX).clamp(80.0, 244.0);

    // 1) Естественная (однострочная) ширина подписи.
    final probe = TextPainter(
      text: TextSpan(text: widget.message, style: _textStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: double.infinity);
    final natW = probe.width;
    probe.dispose();

    // 2) Сужаем текст только когда он реально длиннее доступной ширины —
    //    короткие подписи («Назад») остаются компактными, а не «раздуваются».
    final wrapped = natW > maxTextW;
    final T = wrapped ? maxTextW : natW;

    // 3) Замер И отрисовка на ОДНОЙ и той же ширине T → перенос строк и
    //    высота идентичны; пузырь обтекает текст, поэтому «заезжание» букв
    //    и полоса переполнения невозможны.
    final tp = TextPainter(
      text: TextSpan(text: widget.message, style: _textStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 4,
    )..layout(maxWidth: T);
    final textH = tp.height;
    // Дробная ширина текста округляется ВВЕРХ: иначе крайняя буква стоит
    // ровно на границе бокса и её последний пиксель срезается. Для
    // перенесённого текста берём всю доступную ширину — тогда перенос строк
    // при отрисовке совпадает с замеренным.
    final textW = (wrapped ? T : tp.width).ceilToDouble();
    tp.dispose();

    return Size(textW + 2 * _kPadX, textH + 2 * _kPadY + _kArrowH);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      key: _anchorKey,
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _onDown(),
      onPointerUp: (_) => _onUp(),
      onPointerCancel: (_) => _onCancel(),
      // Подпись-подсказка уходит и в дерево доступности: для кнопки без
      // видимого текста (значки шапки — обновить, статистика, настройки)
      // TalkBack иначе произносит просто «кнопка» без названия. `tooltip`
      // (а не `label`) — чтобы не дублировать подпись там, где у ребёнка
      // уже есть свой текст или `Semantics.label`.
      child: widget.excludeFromSemantics
          ? widget.child
          : Semantics(tooltip: widget.message, child: widget.child),
    );
  }
}

/// Сам пузырь вместе с анимацией. Живёт в элементе Overlay, а не в дереве
/// [SmoothTooltip], поэтому переживает его удаление и может плавно доиграть
/// исчезание, когда экран уже сменился.
class _TipShell extends StatefulWidget {
  final String message;
  final bool reduceMotion;
  final double top;
  final double left;
  final double width;
  final bool above;
  final TextStyle textStyle;
  final TextScaler? textScaler;
  final void Function(_TipShellState state) onReady;

  /// Убирает наш [OverlayEntry] из оверлея.
  final VoidCallback remove;

  /// Наш пузырь больше не виден — сообщаем владельцу (только для активного
  /// показа; при [detachAndFadeOut] владельца уже нет).
  final VoidCallback onGone;

  const _TipShell({
    required this.message,
    required this.reduceMotion,
    required this.top,
    required this.left,
    required this.width,
    required this.above,
    required this.textStyle,
    required this.textScaler,
    required this.onReady,
    required this.remove,
    required this.onGone,
  });

  @override
  State<_TipShell> createState() => _TipShellState();
}

class _TipShellState extends State<_TipShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  late final Animation<Offset> _slide;
  Timer? _removeTimer;
  bool _leaving = false;
  bool _removed = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: _kEnter,
      reverseDuration: _kExit,
      value: widget.reduceMotion ? 1 : 0,
    );
    // One curve in both directions also means reversing mid-entry never
    // jumps to another value. Both ends ease in so the card does not flash.
    final curved = CurveTween(curve: Curves.easeInOutCubic).animate(_ctrl);
    _fade = curved;
    _scale = Tween<double>(begin: 0.965, end: 1.0).animate(curved);
    _slide = Tween<Offset>(
      begin: Offset(0, widget.above ? 0.105 : -0.105),
      end: Offset.zero,
    ).animate(curved);
    if (!widget.reduceMotion) unawaited(_ctrl.forward());
    widget.onReady(this);
  }

  @override
  void dispose() {
    _removeTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  /// Обратный ход той же кривой; по завершении — [onDone].
  void _leave(void Function() onDone) {
    if (_leaving) return;
    _leaving = true;
    _removeTimer?.cancel();
    if (widget.reduceMotion) {
      // Detaching can run while the overlay is building its current frame.
      final binding = WidgetsBinding.instance;
      binding.addPostFrameCallback((_) {
        if (mounted) _finish(onDone);
      });
      binding.ensureVisualUpdate();
      return;
    }
    unawaited(
      _ctrl.reverse().then((_) {
        if (mounted) _finish(onDone);
      }),
    );
    // Страховка: если анимацию прервали (оверлей перестроили) — убираемся сами.
    _removeTimer = Timer(_kExit + const Duration(milliseconds: 200), () {
      if (mounted) _finish(onDone);
    });
  }

  void _finish(void Function() onDone) {
    // Снятие элемента может не успеть смонтировать dispose до страховочного
    // таймера — иначе OverlayEntry.remove() сработал бы дважды.
    if (_removed) return;
    _removed = true;
    _removeTimer?.cancel();
    onDone();
  }

  /// Плавный уход с уведомлением владельца (он же снимает элемент).
  void fadeOut() => _leave(() {
    widget.remove();
    widget.onGone();
  });

  /// Вызывается, когда владелец (кнопка) умер или перестал следить за нами:
  /// доигрываем исчезание и снимаем себя с оверлея НИКОГО не уведомляя —
  /// иначе старый пузырь «уронил» бы новый показ.
  void detachAndFadeOut() => _leave(widget.remove);
  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: widget.top,
      left: widget.left,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: _fade,
          child: SlideTransition(
            position: _slide,
            child: ScaleTransition(
              scale: _scale,
              alignment: widget.above
                  ? Alignment.bottomCenter
                  : Alignment.topCenter,
              child: RepaintBoundary(
                child: _Bubble(
                  message: widget.message,
                  width: widget.width,
                  above: widget.above,
                  textStyle: widget.textStyle,
                  textScaler: widget.textScaler,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Пузырь + стрелка одной фигурой.
class _Bubble extends StatelessWidget {
  final String message;
  final double width;
  final bool above;
  final TextStyle textStyle;
  final TextScaler? textScaler;

  const _Bubble({
    required this.message,
    required this.width,
    required this.above,
    required this.textStyle,
    required this.textScaler,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest;
    final fg = cs.onSurface;
    // Стрелка (6 px) и паддинг (6 px) сливаются в один отступ со стороны
    // хвостика, поэтому текст стоит ровно по центру «тела» пузыря.
    // Хвост при above смотрит ВНИЗ (пузырь над кнопкой), при !above — ВВЕРХ.
    final tailSide = _kArrowH + _kPadY;
    final bodySide = _kPadY;
    return SizedBox(
      width: width,
      child: CustomPaint(
        painter: _BubblePainter(
          color: bg,
          tint: cs.primary,
          above: above,
          dark: dark,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            _kPadX,
            above ? bodySide : tailSide,
            _kPadX,
            above ? tailSide : bodySide,
          ),
          // DefaultTextStyle ОБЯЗАТЕЛЕН: пузырь рисуется в OverlayEntry — выше
          // Material, где Flutter подставляет fallback-стиль (monospace +
          // жёлтое двойное подчёркивание). Задаём стиль явно, тем же объектом,
          // которым мерили ширину — иначе текст рисуется шире пузыря.
          child: ExcludeSemantics(
            excluding: true,
            child: DefaultTextStyle(
              style: textStyle.copyWith(color: fg),
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.clip,
              // Явный textScaler якоря: отрисовка идёт той же шкалой, по
              // которой мерили пузырь - буквы не вылезают за границу.
              child: Text(message, textScaler: textScaler),
            ),
          ),
        ),
      ),
    );
  }
}

/// Тело пузыря и стрелка-указатель — ОДИН path, одна заливка, одна тень.
///
/// Раньше стрелка рисовалась отдельным треугольником ПОД контейнером: у
/// полупрозрачного цвета поверхности overlap давал двойную альфу, а тень
/// контейнера просвечивала сквозь стрелку — указатель выглядел мутным и
/// темнее пузыря. Целая фигура этого не допускает.
class _BubblePainter extends CustomPainter {
  final Color color;
  final Color tint;
  final bool above;
  final bool dark;

  const _BubblePainter({
    required this.color,
    required this.tint,
    required this.above,
    required this.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bodyH = size.height - _kArrowH;
    final bodyTop = above ? 0.0 : _kArrowH;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, bodyTop, size.width, bodyH),
      Radius.circular(_kRadius),
    );
    final tailBaseY = above ? size.height - _kArrowH : _kArrowH;
    final tailTipY = above ? size.height : 0.0;
    final cx = size.width / 2;
    final tail = Path()
      ..moveTo(cx - _kArrowW / 2, tailBaseY + (above ? -1 : 1))
      ..lineTo(cx + _kArrowW / 2, tailBaseY + (above ? -1 : 1))
      ..lineTo(cx, tailTipY)
      ..close();
    final path = Path.combine(
      PathOperation.union,
      Path()..addRRect(body),
      tail,
    );
    final rect = Offset.zero & size;

    // Тень — по контуру всей фигуры сразу (тело + хвост).
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? 0.35 : 0.13)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
    // Frosted glass: specular highlight over a tinted, slightly
    // translucent base. Paint the tail, body and rim with the same mask.
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(
              color,
              Colors.white,
              dark ? 0.15 : 0.88,
            )!.withValues(alpha: 0.97),
            Color.lerp(
              color,
              tint,
              dark ? 0.085 : 0.02,
            )!.withValues(alpha: 0.94),
            Color.lerp(
              color,
              Colors.black,
              dark ? 0.32 : 0.085,
            )!.withValues(alpha: 0.97),
          ],
          stops: const [0, 0.48, 1],
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipPath(path);
    // Large, smooth reflections create depth without turning the small
    // tooltip into a block of visible speckles.
    final bodyBounds = body.outerRect;
    final crown = Rect.fromCenter(
      center: Offset(size.width * 0.32, bodyTop),
      width: size.width * 1.65,
      height: bodyH * 1.7,
    );
    canvas.drawOval(
      crown,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: dark ? 0.18 : 0.78),
            Colors.white.withValues(alpha: dark ? 0.065 : 0.22),
            Colors.transparent,
          ],
          stops: const [0, 0.46, 1],
        ).createShader(crown),
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: dark ? 0.27 : 0.16),
          ],
          stops: const [0, 0.54, 1],
        ).createShader(bodyBounds),
    );
    for (final (u, v, radius, alpha) in _stains) {
      final center = Offset(size.width * u, size.height * v);
      final wash = Rect.fromCenter(
        center: center,
        width: radius * 2.0,
        height: radius * 1.28,
      );
      canvas.drawOval(
        wash,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.black.withValues(alpha: alpha),
              Colors.transparent,
            ],
            stops: const [0, 1],
          ).createShader(wash),
      );
    }
    _drawGrain(canvas, size);
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: dark ? 0.38 : 0.86),
            Colors.white.withValues(alpha: dark ? 0.12 : 0.52),
            Colors.black.withValues(alpha: dark ? 0.36 : 0.17),
          ],
          stops: const [0, 0.52, 1],
        ).createShader(rect),
    );
  }

  static const _stains = [
    (0.13, 0.34, 28.0, 0.065),
    (0.27, 0.84, 34.0, 0.085),
    (0.64, 0.20, 37.0, 0.055),
    (0.89, 0.69, 28.0, 0.075),
  ];

  void _drawGrain(Canvas canvas, Size size) {
    // The dirty-glass surface is stable, not swimming specks on every
    // animation frame. Keep the paint bounded even with large text scales.
    final rng = math.Random(502);
    final count = (size.width * size.height / 51).round().clamp(22, 380);
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final p = Offset(
        rng.nextDouble() * size.width,
        rng.nextDouble() * size.height,
      );
      final radius = 0.28 + rng.nextDouble() * 0.67;
      final light = rng.nextDouble() > 0.58;
      final opacity = rng.nextDouble() * 0.071 + 0.041;
      canvas.drawCircle(
        p,
        radius,
        paint
          ..color = (light ? Colors.white : Colors.black).withValues(
            alpha: light && !dark ? opacity * 0.68 : opacity,
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BubblePainter old) =>
      old.color != color ||
      old.tint != tint ||
      old.above != above ||
      old.dark != dark;
}

/// Стандартная кнопка «Назад» со стрелкой + тултипом со стрелкой-указателем
/// и круглым фоном зажатия.
class BackButtonTooltip extends StatelessWidget {
  const BackButtonTooltip({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      child: SmoothTooltip(
        message: Translations.t('back', context, 'Назад'),
        preferredAbove: false,
        child: PressScale(
          pressedScale: 0.95,
          enableTilt: true,
          maxTiltAngle: 0.12,
          duration: const Duration(milliseconds: 140),
          releaseDuration: const Duration(milliseconds: 220),
          // Круглая подкраска при зажатии — как у кнопок в шапке главной.
          pressOverlay: pressTintOverlay(
            BorderRadius.circular(999),
            strength: 0.08,
          ),
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cs.surfaceContainerHigh.withValues(
                alpha: dark ? 0.32 : 0.42,
              ),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: dark ? 0.22 : 0.30),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.14 : 0.04),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const CircleBorder(),
                splashColor: cs.primary.withValues(alpha: 0.22),
                highlightColor: cs.primary.withValues(alpha: 0.16),
                onTap: () => Navigator.of(context).maybePop(),
                child: Center(
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: 20,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
