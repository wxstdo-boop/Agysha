import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ClipOp;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../utils/glyph_styling.dart';
import '../utils/italic_controller.dart';
import '../utils/motion_prefs.dart';
import 'beautiful_selection.dart';

/// Плавное появление и исчезновение КАЖДОЙ буквы в любом поле ввода.
///
/// Штатный [TextField] рисует текст целиком за один кадр: новая буква
/// «вспыхивает», удалённая пропадает мгновенно. Чтобы получить плавность по
/// буквам, настоящее поле остаётся «мозгом» (ввод, курсор, выделение, IME,
/// перенос строк, все decoration), но его текст делаем прозрачным, а сами
/// буквы рисуем своим слоем ровно там же, где их нарисовало бы поле.
///
/// Слой берёт геометрию у живого [RenderEditable] (позиция, ширина, стиль,
/// `maxLines`, `strutStyle`, `textScaler`, направление), поэтому совпадает
/// пиксель-в-пиксель при любом `InputDecoration` — настраивать ничего не нужно.
///
/// Как это работает по буквам:
///  * при наборе новый символ проявляется из полностью прозрачного;
///  * при стирании символ гаснет «призраком» на своём прежнем месте, мягко
///    уезжая влево (справа налево, без падения вниз), а при стирании
///    нескольких букв они гаснут волной от правой к левой.
///
/// Использование:
/// ```dart
/// SmoothTyping(
///   controller: _ctrl,
///   builder: (style) => TextField(
///     controller: _ctrl,
///     style: style,          // обязателен: иначе буквы будут видны дважды
///     ...
///   ),
/// )
/// ```
class SmoothTyping extends StatefulWidget {
  static bool animatedCaret(BuildContext context) =>
      !MotionPrefs.shouldReduceMotion &&
      !MediaQuery.disableAnimationsOf(context);

  static TextSelectionControls? handles(BuildContext context) {
    final state = context.findAncestorStateOfType<_SmoothTypingState>();
    if (state == null ||
        !state.widget.smoothCursor ||
        !state.widget.enabled ||
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context) ||
        Theme.of(context).platform != TargetPlatform.android) {
      return null;
    }
    return state._handles;
  }

  /// Круглые ручки на любом поле. Внутри плавной каретки — те же шарики,
  /// которые едут вместе с ней; иначе обычное меню с вставкой.
  /// Один экземпляр: новый объект на каждом кадре прятал панель вставки.
  static final TextSelectionControls roundHandles = RoundSelectionControls();

  static TextSelectionControls balls(BuildContext context) =>
      handles(context) ?? roundHandles;

  /// Контроллер настоящего [TextField].
  final TextEditingController controller;

  /// Стиль текста, который набирает пользователь (метрики, размер, вес).
  /// Необязателен: без него берём тему так же, как это делает [TextField].
  final TextStyle? style;

  /// Цвет букв. Если не задан — берём из [style] или из темы.
  final Color? color;

  /// Сколько проявляется введённая буква.
  final Duration duration;

  /// Starting glyph visibility; keep it nonzero in input that should feel
  /// responsive even when several characters arrive before the next frame.
  final double initialOpacity;

  /// Сколько гаснет стёртая буква. Чуть длиннее ввода: удаление должно
  /// читаться мягким, а не мигать.
  final Duration eraseDuration;

  /// «Призраки» — гаснущие копии удалённых букв. Именно они и есть источник
  /// заедания на быстром стирании: их десяток одновременно, и каждый кадр
  /// пересобирал слой. Для полей, где значение летят ~20 раз в секунду
  /// (зажатый бэкспейс на цифровой панели), отключай — появление букв
  /// остаётся плавным, а удаление мгновенным и ровным.
  final bool ghosts;

  /// Выключить эффект (например, для полей-паролей со «звёздочками»).
  final bool enabled;
  // Guard large pastes before the parent switches to native text.
  final int? glyphLimit;

  /// Цвет каретки. По умолчанию — `primary` темы (как у [TextField]). Здесь,
  /// а не в `TextField.cursorColor`, потому что именно тут каретка получает
  /// плавное появление: значение поля перебило бы наследованный цвет.
  final Color? cursorColor;
  final bool smoothCursor;
  final bool animateHeight;

  /// Строит само поле. Полученный стиль обязательно подставить в
  /// `TextField.style` — в нём спрятан (или возвращён) цвет текста.
  final Widget Function(TextStyle style) builder;

  const SmoothTyping({
    super.key,
    required this.controller,
    this.glyphLimit,
    required this.builder,
    this.style,
    this.color,
    this.cursorColor,
    this.smoothCursor = false,
    this.animateHeight = false,
    // Быстрее прежних 280 мс, но всё ещё плавно: буква успевает проявиться
    // и не отстаёт от пальцев. Общий темп для всех полей приложения.
    this.duration = const Duration(milliseconds: 220),
    this.initialOpacity = 0,
    // Стирание заметно медленнее ввода: буква должна успеть раствориться,
    // а не мигнуть. 420 мс — тот темп, на котором глазу видно движение
    // влево; 300 мс с быстрым стартом читались как мгновенное исчезновение.
    this.eraseDuration = const Duration(milliseconds: 420),
    this.ghosts = true,
    this.enabled = true,
  }) : assert(initialOpacity >= 0 && initialOpacity <= 1);

  @override
  State<SmoothTyping> createState() => _SmoothTypingState();
}

/// Одна буква текущего текста.
class _Glyph {
  final String ch;

  /// Прозрачность в начале анимации (0 — «из пустоты»).
  final double from;

  /// Момент старта анимации в секундах; `null` — буква «дома» (alpha = 1).
  double? t0;

  _Glyph(this.ch, {required this.from, this.t0});

  // Paragraph coordinates exclude the scroll offset and field animation.
  Rect? lineBox;
  Rect? paintedBox;
  Offset shift = Offset.zero;
  double movedAt = 0;
  bool acrossField = false;
  double travel = .225;
  Offset displacement(double now) {
    if (shift == Offset.zero) return Offset.zero;
    final t = ((now - movedAt) / travel).clamp(0.0, 1.0);
    return shift * (1 - Curves.easeInOutSine.transform(t));
  }

  double alphaAt(double now, double dur) {
    final start = t0;
    if (start == null) return 1;
    final t = ((now - start) / dur).clamp(0.0, 1.0);
    return from + (1 - from) * Curves.easeOutCubic.transform(t);
  }
}

/// Простейший «проситель перерисовки» для `CustomPainter.repaint`.
class _Repaint extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// Удалённая буква, которая ещё не догорела.
class _Ghost {
  final String ch;
  final Offset pos;

  /// Куда буква уезжает, пока гаснет. Только влево, до 16 px (около
  /// половины ширины буквы): стирание читается как движение справа налево.
  /// Вертикального сдвига нет намеренно — раньше буква уезжала к «дыре» и
  /// могла уйти на строку ниже, это и читалось как «тормозит вниз».
  final Offset drift;
  final double from;
  final double t0;

  /// Сколько живёт ИМЕННО ЭТА буква. При удержании «стереть» призраки
  /// копятся и каждый кадр их десяток: они гаснут короче (см. rapid в
  /// [_rebuild]) и сменяют друг друга без провалов, а одиночное удаление
  /// сохраняет прежний мягкий темп.
  final double life;
  double? releaseAt;

  _Ghost(
    this.ch,
    this.pos,
    this.from,
    this.t0, {
    this.drift = Offset.zero,
    this.life = 0.42,
  });

  double alphaAt(double now) {
    final t = ((now - t0) / life).clamp(0.0, 1.0);
    // S-кривая: буква не «вспыхивает» исчезновением в первые 100 мс (как с
    // easeOut) и не пропадает рывком в конце (как с easeIn). Плотность
    // держится первые ~20% времени, потом плавно уходит в ноль, поэтому
    // стирание читается как долгое растворение, а не как мгновенное
    // исчезновение с еле заметным следом.
    final release = releaseAt;
    final tail = release == null
        ? 1.0
        : 1 -
              Curves.easeInOutSine.transform(
                ((now - release) / .11).clamp(0.0, 1.0),
              );
    return from * (1 - Curves.easeInOutCubic.transform(t)) * tail;
  }

  /// Положение буквы в текущий момент: влево, без вертикального сдвига.
  Offset posAt(double now) {
    final t = ((now - t0) / life).clamp(0.0, 1.0);
    return pos + drift * Curves.easeOutCubic.transform(t);
  }
}

class _SmoothTypingState extends State<SmoothTyping>
    with TickerProviderStateMixin {
  final _caretMotion = _CaretMotion();
  late final _handles = _CaretHandles(_caretMotion, _repaint, () => _now);
  late final _blinkFade = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 155),
  );
  Timer? _blinkTimer;
  void _resetBlink(bool enabled) {
    _blinkTimer?.cancel();
    _blinkTimer = null;
    if (!enabled) return;
    _blinkFade.forward();
    if (EditableText.debugDeterministicCursor) return;
    _blinkTimer = Timer.periodic(const Duration(milliseconds: 620), (_) {
      if (_blinkFade.value > .5) {
        _blinkFade.reverse();
      } else {
        _blinkFade.forward();
      }
    });
  }

  final GlobalKey _fieldKey = GlobalKey();

  /// Плавное появление каретки. Flutter при входе в фокус ставит
  /// непрозрачность «палки» сразу в 1 — она возникает кадром. Здесь цвет
  /// каретки разгоняется от прозрачного за [_caretFade]: единственная точка,
  /// где это можно сделать одинаково для ВСЕХ полей приложения, раз все они
  /// идут через этот виджет. В покое значение 1 — каретка обычная.
  late final AnimationController _caretCtrl = AnimationController(
    vsync: this,
    duration: _caretFade,
    value: 1.0,
  );
  static const Duration _caretFade = Duration(milliseconds: 220);
  final GlobalKey _overlayKey = GlobalKey();

  /// Перерисовка слоя букв без пересборки дерева — например, когда поле
  /// само проскроллилось (тап в середину длинной строки).
  final _Repaint _repaint = _Repaint();
  late final VoidCallback _ping = _repaint.ping;
  ViewportOffset? _attachedOffset;

  late final Ticker _ticker;

  /// Собственные монотонные часы (секунды). Идут от тикера: в бою — реальное
  /// время кадров, в тестах — виртуальные `pump`. Тикер останавливается,
  /// когда все буквы «дома», поэтому в простое ничего не перерисовывается.
  double _clock = 0;
  double _base = 0;

  /// Микро-задержка между появлением соседних символов при массовой вставке,
  // чтобы целая строка не возникала вспышкой, а набиралась плавной волной.
  static const Duration _charStagger = Duration(milliseconds: 8);
  double get _charStaggerSec => _charStagger.inMicroseconds / 1000000.0;

  final List<_Glyph> _glyphs = <_Glyph>[];
  final List<_Ghost> _ghosts = <_Ghost>[];

  /// Когда последний раз удаляли буквы (секунды анимационных часов).
  /// Нужен, чтобы отличить одиночное стирание от удержания «стереть»: во
  /// втором случае призраки живут короче и не наслаиваются друг на друга.
  double _lastDeleteAt = -1;

  /// Рамки букв прошлого кадра (в координатах слоя). Из них рождаются
  /// «призраки» в момент удаления — своей геометрии у удалённой буквы уже нет.
  String _boxedText = '';

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    widget.controller.addListener(_onControllerChanged);
    // Уже существующий текст показываем сразу, без входной анимации.
    _rebuild(animate: false);
  }

  @override
  void didUpdateWidget(covariant SmoothTyping oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _rebuild(animate: false);
    }
    if (oldWidget.enabled != widget.enabled) {
      // Сменили «настоящее поле ↔ наш слой»: буквы уже на экране,
      // входную анимацию заново не проигрываем.
      _rebuild(animate: false);
      _ghosts.clear();
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _attachedOffset?.removeListener(_ping);
    _blinkTimer?.cancel();
    _blinkFade.dispose();
    _caretCtrl.dispose();
    for (final p in _ghostPainters.values) {
      p.dispose();
    }
    _ghostPainters.clear();
    _repaint.dispose();
    _ticker.dispose();
    super.dispose();
  }

  /// Текущее время для анимации (секунды, монотонно в пределах поля).
  double get _now => _clock;

  void _ensureTicking() {
    if (_ticker.isActive) return;
    _base = _clock;
    _ticker.start();
  }

  double get _dur =>
      math.max(0.0001, widget.duration.inMicroseconds / 1000000.0);

  double get _eraseDur =>
      math.max(_dur, widget.eraseDuration.inMicroseconds / 1000000.0);

  void _onControllerChanged() {
    if (!mounted) return;
    if (_blinkTimer != null) _resetBlink(true);
    // Без setState: само поле перерисовывается контроллером, а наш слой
    // букв — через _repaint. Раньше каждый введённый/стёртый символ
    // пересобирал всё дерево поля, и при быстром стирании это читалось
    // как «заедает». Признак «нужны новые рамки» теперь считается
    // пейнтером в момент рисования, а не в build.
    _rebuild(animate: true);
    _repaint.ping();
  }

  /// Пересобирает список букв: вычитает общий префикс/суффикс и анимирует
  /// только реально изменившуюся середину.
  void _rebuild({required bool animate}) {
    // Caret-only fields (PINs, keys) keep glyphs exclusively in EditableText.
    if (!widget.enabled || (widget.glyphLimit != null && widget.controller.text.length > widget.glyphLimit!)) {
      _glyphs.clear();
      _ghosts.clear();
      _boxedText = '';
      return;
    }
    final newChars = widget.controller.text.characters.toList();
    final old = _glyphs;
    if (!animate) _boxedText = '';
    final n = old.length;
    final m = newChars.length;

    var p = 0;
    while (p < n && p < m && old[p].ch == newChars[p]) {
      p++;
    }
    var s = 0;
    while (s < n - p && s < m - p && old[n - 1 - s].ch == newChars[m - 1 - s]) {
      s++;
    }

    final now = _now;

    if (m == 0 && n > 28) {
      // A bulk clear already fades the editor. Thousands of delayed ghosts
      // would stick to old line positions as its viewport collapses.
      _ghosts.clear();
      _boxedText = '';
    } else if (animate && n > p + s && widget.ghosts) {
      // Keep the last painted coordinates on the grapheme itself. IMEs
      // can send several backspaces before Flutter paints the next frame.
      final rapid = _lastDeleteAt >= 0 && now - _lastDeleteAt < .115;
      if (rapid) {
        for (final fading in _ghosts) {
          fading.releaseAt ??= now;
        }
      }
      final ghostLife = rapid ? math.min(.11, _eraseDur) : _eraseDur;
      _lastDeleteAt = now;
      final last = n - s - 1;
      for (var i = math.max(p, last - 27); i <= last; i++) {
        final box = old[i].paintedBox;
        if (box == null) continue;
        // Справа налево: правая буква начинает гаснуть сразу, каждая
        // следующая левее — на пару миллисекунд позже. Сдвиг только
        // горизонтальный и маленький, поэтому буква не «падает вниз».
        final delay = rapid ? 0.0 : (last - i) * 0.006;
        _ghosts.add(
          _Ghost(
            old[i].ch,
            box.topLeft + Offset(old[i].displacement(now).dx, 0),
            old[i].alphaAt(now, _dur),
            now + delay,
            drift: Offset(-math.min(rapid ? 1.0 : 3.0, box.width * .22), 0),
            life: ghostLife,
          ),
        );
      }
      if (_ghosts.length > 28) {
        _ghosts.removeRange(0, _ghosts.length - 28);
      }
    }

    final next = <_Glyph>[];
    for (var i = 0; i < m; i++) {
      if (!animate) {
        next.add(_Glyph(newChars[i], from: 1, t0: null));
      } else if (i < p) {
        next.add(old[i]);
      } else if (i >= m - s) {
        final oi = n - (m - i);
        next.add(old[oi]);
      } else {
        // Волна задержек считается ОТ НАЧАЛА изменённой середины и
        // ограничена сверху. Раньше задержка бралась от индекса буквы во всей
        // строке: 20-я буква ждала своей очереди ~160 мс, а на длинном тексте
        // буквы вообще «не успевали» за пальцами.
        final k = (i - p).clamp(0, 6);
        next.add(
          _Glyph(
            newChars[i],
            from: widget.initialOpacity,
            t0: now + k * _charStaggerSec,
          ),
        );
      }
    }
    _glyphs
      ..clear()
      ..addAll(next);

    if (_ghosts.isNotEmpty || _glyphs.any((g) => g.t0 != null)) {
      _ensureTicking();
    }
  }

  void _onTick(Duration elapsed) {
    _clock = _base + elapsed.inMicroseconds / 1000000.0;
    final now = _clock;
    final dur = _dur;
    var active = _caretMotion.moving(now);
    for (final g in _glyphs) {
      if (g.shift != Offset.zero) {
        if (now - g.movedAt >= g.travel) {
          g.shift = Offset.zero;
        } else {
          active = true;
        }
      }
      final start = g.t0;
      if (start == null) continue;
      if (now - start >= dur) {
        g.t0 = null;
      } else {
        active = true;
      }
    }
    _ghosts.removeWhere(
      (gh) =>
          now - gh.t0 >= gh.life ||
          (gh.releaseAt != null && now - gh.releaseAt! >= .11),
    );
    if (_ghosts.isNotEmpty) active = true;
    if (!active) _ticker.stop();
    // Перерисовываем только слой букв через RepaintBoundary — без setState,
    // иначе каждый кадр анимации пересобирает дерево и «залипает».
    _repaint.ping();
  }

  void _storeBoxes(String text, List<Rect?> boxes) {
    _boxedText = text;
    for (var i = 0; i < boxes.length; i++) {
      _glyphs[i].paintedBox = boxes[i];
    }
    if (_glyphs.any((g) => g.shift != Offset.zero)) _ensureTicking();
  }

  /// Держимся за прокрутку живого поля: она меняется и без правки текста.
  void _attachOffset(ViewportOffset offset) {
    if (identical(_attachedOffset, offset)) return;
    _attachedOffset?.removeListener(_ping);
    _attachedOffset = offset;
    offset.addListener(_ping);
  }

  /// Правило стиля отдельных букв у контроллера (например, широкое тире).
  /// Слой обязан применять ТУ ЖЕ функцию, что и поле: иначе нарисованные
  /// буквы уедут относительно настоящего курсора.
  GlyphStyling? get _styler {
    final TextEditingController c = widget.controller;
    // Явное приведение: `GlyphStyling` не наследник контроллера, поэтому
    // проверка `is` тип не сужает.
    return c is GlyphStyling ? c as GlyphStyling : null;
  }

  /// Готовые пейнтеры гаснущих букв: ключ — символ + ступень прозрачности.
  ///
  /// Зачем кэш. Раньше на КАЖДУЮ гаснущую букву в КАЖДОМ кадре создавался
  /// новый [TextPainter] с полной раскладкой — при удержании «стереть» их
  /// одновременно десяток, то есть десяток раскладок на кадр. На слабом GPU
  /// это и читалось как «буквы заедают» при стирании. Прозрачность
  /// квантуется на 10 ступеней (глаз разницы не видит), поэтому пейнтер
  /// переиспользуется из кадра в кадр и раскладка происходит один раз.
  final Map<String, TextPainter> _ghostPainters = <String, TextPainter>{};
  String _ghostCacheKey = '';

  void _syncGhostCache(TextStyle style, TextScaler scaler) {
    final key = '${style.hashCode}|${scaler.hashCode}';
    if (key == _ghostCacheKey) return;
    _ghostCacheKey = key;
    for (final p in _ghostPainters.values) {
      p.dispose();
    }
    _ghostPainters.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fallback = theme.useMaterial3
        ? (theme.textTheme.bodyLarge ?? const TextStyle())
        : (theme.textTheme.titleMedium ?? const TextStyle());
    final effective = fallback.merge(widget.style);
    final visible =
        widget.color ??
        widget.style?.color ??
        effective.color ??
        theme.colorScheme.onSurface;

    final selectionInk =
        theme.textSelectionTheme.selectionColor ??
        theme.colorScheme.primary.withValues(alpha: 0.34);
    final Widget bare = KeyedSubtree(
      key: _fieldKey,
      child: widget.builder(
        widget.enabled
            ? effective.copyWith(color: const Color(0x00000000))
            : effective,
      ),
    );
    final Widget field = widget.enabled
        ? Theme(
            data: theme.copyWith(
              textSelectionTheme: theme.textSelectionTheme.copyWith(
                selectionColor: const Color(0x00000000),
              ),
            ),
            child: bare,
          )
        : bare;

    // Кэш призраков живёт столько же, сколько стиль поля.
    _syncGhostCache(
      effective.copyWith(color: visible),
      MediaQuery.textScalerOf(context),
    );

    // Цвет каретки: явный, иначе как у [TextField] — `primary` темы. Через
    // [DefaultSelectionStyle], а не `TextField.cursorColor`: последний
    // перебивает унаследованное значение, и плавность бы пропала.
    final caretBase = widget.cursorColor ?? theme.colorScheme.primary;
    final follow = widget.smoothCursor && SmoothTyping.animatedCaret(context);

    // Дерево одинаковое в обоих режимах: поле всегда первый ребёнок Stack.
    // Иначе при переключении эффекта (например, «глазок» у ключа) поле
    // пересоздавалось бы и теряло фокус.
    return Focus(
      // Слушатель фокуса поля: вход — каретка проявляется, выход — гаснет.
      // `canRequestFocus: false` — сам узел фокус не забирает и не мешает
      // настоящему полю, он только сообщает о его фокусе (hasFocus включает
      // фокусных потомков).
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        _resetBlink(focused && follow);
        if (focused) {
          _caretCtrl.forward(from: 0);
        } else {
          if (follow) {
            _caretCtrl.reverse();
          } else {
            _caretCtrl.value = 1;
          }
        }
      },
      child: AnimatedBuilder(
        animation: _caretCtrl,
        // Пересобирается ТОЛЬКО обёртка цвета каретки: Stack и поле идут
        // готовым `child` и не трогаются на каждом кадре фейда.
        child: Stack(
          fit: StackFit.loose,
          children: <Widget>[
            if (widget.animateHeight)
              AnimatedSize(
                alignment: Alignment.topCenter,
                duration: SmoothTyping.animatedCaret(context)
                    ? const Duration(milliseconds: 320)
                    : Duration.zero,
                curve: Curves.easeInOutSine,
                child: field,
              )
            else
              field,
            if (widget.enabled || follow)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: _overlayKey,
                      painter: _SmoothTypingPainter(
                        repaint: follow
                            ? Listenable.merge([
                                _repaint,
                                _caretCtrl,
                                _blinkFade,
                              ])
                            : _repaint,
                        drawCursor: follow
                            ? (canvas, editable, origin) {
                                _caretMotion.draw(
                                  canvas,
                                  editable,
                                  origin,
                                  caretBase.withValues(alpha: _caretCtrl.value),
                                  _now,
                                  _blinkFade.value,
                                  _ensureTicking,
                                );
                              }
                            : null,
                        selectionInk: widget.enabled
                            ? selectionInk
                            : const Color(0x00000000),
                        fieldKey: _fieldKey,
                        overlayKey: _overlayKey,
                        glyphs: _glyphs,
                        ghosts: _ghosts,
                        ghostPainters: _ghostPainters,
                        styler: _styler,
                        style: effective.copyWith(color: visible),
                        nowGetter: () => _now,
                        duration: _dur,
                        needBoxes: () => _boxedText != widget.controller.text,
                        onBoxes: _storeBoxes,
                        animateWrap:
                            !MotionPrefs.shouldReduceMotion &&
                            !MediaQuery.disableAnimationsOf(context),
                        onOffset: _attachOffset,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        builder: (context, child) => DefaultSelectionStyle(
          selectionColor: widget.enabled ? Colors.transparent : selectionInk,
          cursorColor: follow
              ? Colors.transparent
              : caretBase.withValues(alpha: _caretCtrl.value),
          child: child!,
        ),
      ),
    );
  }
}

// Только отрисовка каретки. Координаты выделения, ввода и прокрутки
// остаются у RenderEditable. Позиции хранятся без смещения прокрутки.
class _CaretHandles extends MaterialTextSelectionControls
    with TextSelectionHandleControls {
  _CaretHandles(this.motion, this.frames, this.now);
  final _CaretMotion motion;
  final Listenable frames;
  final double Function() now;
  @override
  Size getHandleSize(double textLineHeight) => const Size(22, 28);

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) =>
      BeautifulSelectionControls().getHandleAnchor(type, textLineHeight);

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textHeight, [
    VoidCallback? onTap,
  ]) {
    final ball = BeautifulSelectionControls().buildHandle(
      context,
      type,
      textHeight,
      onTap,
    );
    if (type != TextSelectionHandleType.collapsed) return ball;
    return SizedBox.fromSize(
      size: getHandleSize(textHeight),
      child: Flow(
        clipBehavior: Clip.none,
        delegate: _HandleFlow(motion, now, frames),
        children: [ball],
      ),
    );
  }
}

class _HandleFlow extends FlowDelegate {
  _HandleFlow(this.motion, this.now, Listenable frames)
    : super(repaint: frames);
  final _CaretMotion motion;
  final double Function() now;
  @override
  void paintChildren(FlowPaintingContext context) {
    final target = motion.to;
    final t = motion.phase(now());
    final delta = target == null ? Offset.zero : motion.handleDelta(t, target);
    context.paintChild(
      0,
      transform: Matrix4.translationValues(delta.dx, delta.dy, 0),
    );
  }

  @override
  bool shouldRepaint(_HandleFlow old) => motion != old.motion;
}

class _CaretMotion {
  Rect? from, to;
  Rect _viewport = Rect.zero;

  // The selection overlay lives outside the editable's clip. Keep its
  // animated handle inside the visible lines after wrapping or scrolling.
  Offset handleDelta(double t, Rect target) {
    final point = position(t).bottomCenter;
    return Offset(
          point.dx.clamp(_viewport.left, _viewport.right),
          point.dy.clamp(_viewport.top, _viewport.bottom),
        ) -
        target.bottomCenter;
  }

  double start = 0, duration = 0;
  Offset tangent = Offset.zero;
  bool moving(double now) => duration > 0 && now < start + duration;
  double phase(double now) =>
      duration == 0 ? 1 : ((now - start) / duration).clamp(0.0, 1.0);

  // Cubic Hermite interpolation retains the current velocity when another
  // keystroke arrives. Limit tangents per axis to prevent overshooting.
  Rect position(double t) => Rect.lerp(
    from,
    to,
    t * t * (3 - 2 * t),
  )!.shift(tangent * (t * (1 - t) * (1 - t)));

  Offset velocity(double t) {
    if (duration == 0 || t >= 1) return Offset.zero;
    return ((to!.topLeft - from!.topLeft) * (6 * t * (1 - t)) +
            tangent * ((1 - t) * (1 - 3 * t))) /
        duration;
  }

  double slope(double speed, double distance) {
    if (distance == 0 || speed * distance <= 0) return 0;
    return distance * (speed * duration / distance).clamp(0.0, 2.8);
  }

  void draw(
    Canvas canvas,
    RenderEditable editable,
    Offset origin,
    Color color,
    double now,
    double blink,
    VoidCallback tick,
  ) {
    final selection = editable.selection;
    if (!editable.hasFocus ||
        selection == null ||
        !selection.isValid ||
        !selection.isCollapsed) {
      to = null;
      duration = 0;
      return;
    }
    // RenderEditable already returns viewport coordinates, including scroll.
    _viewport = Offset.zero & editable.size;
    final target = editable.getLocalRectForCaret(selection.extent);
    if (to != target) {
      final previous = to;
      final remaining = start + duration - now;
      final progress = phase(now);
      final speed = velocity(progress);
      final old = to == null ? target : position(progress);
      from = old;
      to = target;
      start = now;
      final diff = target.topLeft - old.topLeft;
      final rows = diff.dy.abs() / math.max(1.0, target.height);
      final changedLine =
          previous != null &&
          (previous.top - target.top).abs() > target.height * .45;
      final wrap = rows > .45 && diff.dx.abs() > target.height;
      // Typing the next character or auto-scrolling mid-wrap must not
      // restart a full cross-line flight on every frame.
      if (previous != null && !changedLine && remaining > 0) {
        duration = math.max(remaining, rows > .45 ? .115 : .085);
      } else if (rows > .45) {
        duration = (wrap ? .31 : .235) + .026 * (rows - 1).clamp(0.0, 4.0);
      } else {
        duration = diff.distance < .45
            ? 0
            : (editable.obscureText ? .19 : .135);
      }
      tangent = Offset(slope(speed.dx, diff.dx), slope(speed.dy, diff.dy));
      if (duration > 0) tick();
    }
    final t = phase(now);
    final visibility = moving(now) ? 1.0 : blink;
    final rect = position(t).shift(origin);
    canvas.save();
    canvas.clipRect(origin & editable.size);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect,
        editable.cursorRadius ?? const Radius.circular(1),
      ),
      Paint()
        ..color = color.withValues(alpha: (color.a * visibility).clamp(0, 1)),
    );
    canvas.restore();
  }
}

class _SmoothTypingPainter extends CustomPainter {
  _SmoothTypingPainter({
    required this.drawCursor,
    required this.selectionInk,
    required this.fieldKey,
    required this.overlayKey,
    required this.glyphs,
    required this.ghosts,
    required this.ghostPainters,
    required this.styler,
    required this.style,
    required this.nowGetter,
    required this.duration,
    required this.needBoxes,
    required this.onBoxes,
    required this.animateWrap,
    required this.onOffset,
    super.repaint,
  });

  final void Function(Canvas, RenderEditable, Offset)? drawCursor;
  final Color selectionInk;
  final GlobalKey fieldKey;
  final GlobalKey overlayKey;
  final List<_Glyph> glyphs;
  final List<_Ghost> ghosts;
  final Map<String, TextPainter> ghostPainters;
  final GlyphStyling? styler;
  final TextStyle style;
  final double Function() nowGetter;
  final double duration;
  final bool Function() needBoxes;
  final bool animateWrap;
  final void Function(String text, List<Rect?> boxes) onBoxes;
  final void Function(ViewportOffset offset) onOffset;

  /// Раскладка основного текста, переиспользуемая между кадрами.
  ///
  /// При стирании меняются только «призраки»: сами буквы уже стоят на
  /// месте. Раньше каждый кадр заново раскладывал ВЕСЬ текст, и на длинном
  /// поле это читалось как «заедает, когда исчезает». Теперь, пока ни одна
  /// буква не проявляется, раскладка берётся из кэша, а кадр рисует только
  /// гаснущие копии.
  TextPainter? _cachedTp;
  String _cachedTpKey = '';

  void _disposeCachedTp() {
    _cachedTp?.dispose();
    _cachedTp = null;
    _cachedTpKey = '';
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (drawCursor == null && glyphs.isEmpty && ghosts.isEmpty) return;

    final BuildContext? fieldCtx = fieldKey.currentContext;
    final BuildContext? overlayCtx = overlayKey.currentContext;
    if (fieldCtx == null || overlayCtx == null) return;
    final RenderObject? fieldRo = fieldCtx.findRenderObject();
    final RenderObject? overlayRo = overlayCtx.findRenderObject();
    if (fieldRo == null || overlayRo is! RenderBox) return;

    final RenderEditable? editable = _findEditable(fieldRo);
    if (editable == null || !editable.attached) return;
    onOffset(editable.offset);

    // Где поле нарисовало бы текст — в координатах нашего слоя.
    // Resolve siblings through their common ancestor. The route and its
    // overlapping press/slide transforms must not enter the glyph position.
    final origin = MatrixUtils.transformPoint(
      editable.getTransformTo(overlayRo),
      Offset.zero,
    );
    if (!origin.isFinite) return;

    if (glyphs.isEmpty && ghosts.isEmpty) {
      drawCursor?.call(canvas, editable, origin);
      return;
    }

    // A masked controller can animate bullets, never the underlying input.
    if (editable.obscureText) {
      drawCursor?.call(canvas, editable, origin);
      if (glyphs.any((g) => g.ch != '•') || ghosts.any((g) => g.ch != '•')) {
        return;
      }
    } else {
      _paintRoundedSelection(canvas, editable, origin);
      drawCursor?.call(canvas, editable, origin);
    }
    if (glyphs.isEmpty && ghosts.isEmpty) return;

    // Точно те же ограничения, что у поля (см. RenderEditable._adjustConstraints).
    final double caretMargin = 1.0 + editable.cursorWidth;
    final bool multiline = editable.maxLines != 1;
    final BoxConstraints c = editable.constraints;
    final double availMax = math.max(0.0, c.maxWidth - caretMargin);
    final double maxWidth = multiline ? availMax : double.infinity;
    final double minWidth = math.min(c.minWidth, availMax);

    // Пока ни одна буква не проявляется, раскладка основного текста не
    // меняется — берём её из кэша. Иначе каждый кадр гаснущих «призраков»
    // заново раскладывал весь текст, и стирание подтормаживало.
    final bool animating = glyphs.any((g) => g.t0 != null);
    final String text = glyphs.map((g) => g.ch).join();
    final String cacheKey = animating
        ? ''
        : [
            text,
            style.hashCode,
            _format?.revision,
            minWidth,
            maxWidth,
            multiline,
            editable.textAlign,
            editable.textDirection,
            editable.textScaler,
            editable.strutStyle?.hashCode,
            editable.textWidthBasis,
            editable.textHeightBehavior,
            editable.maxLines,
          ].join('|');
    TextPainter tp;
    if (cacheKey.isNotEmpty && cacheKey == _cachedTpKey && _cachedTp != null) {
      tp = _cachedTp!;
    } else {
      _disposeCachedTp();
      tp = TextPainter(
        text: _span(),
        textAlign: editable.textAlign,
        textDirection: editable.textDirection,
        strutStyle: editable.strutStyle,
        textScaler: editable.textScaler,
        textWidthBasis: editable.textWidthBasis,
        textHeightBehavior: editable.textHeightBehavior,
        // Кап по строкам — ТОЛЬКО для однострочного поля (как это делает
        // само поле, см. RenderEditable._layoutText: `maxLines == 1 ? 1 : null`).
        // Многострочное поле прокручивается и раскладывает ВЕСЬ текст: кап по
        // `maxLines` обрезал раскладку слоя на видимых строках, и при прокрутке
        // строки уезжали ЗА поле, а набранное после `maxLines`-й строки вообще
        // не рисовалось — в поле оставалась пустая строка.
        maxLines: editable.maxLines == 1 ? 1 : null,
      )..layout(minWidth: minWidth, maxWidth: maxWidth);
      if (cacheKey.isNotEmpty) {
        _cachedTp = tp;
        _cachedTpKey = cacheKey;
      }
    }

    // Внутренняя прокрутка поля: однострочные «уезжают» по горизонтали,
    // многострочные с лимитом строк — по вертикали. Без этого наш текст
    // стоял бы на месте, пока поле уже проскроллено.
    final Offset scroll = multiline
        ? Offset(0.0, -editable.offset.pixels)
        : Offset(-editable.offset.pixels, 0.0);
    final Offset at = origin + scroll;
    final bool overflow = multiline
        ? tp.height > editable.size.height
        : tp.width + caretMargin > editable.size.width;

    if (needBoxes()) {
      final boxes = <Rect?>[];
      var cu = 0;
      for (final g in glyphs) {
        final b = tp.getBoxesForSelection(
          TextSelection(baseOffset: cu, extentOffset: cu + g.ch.length),
        );
        if (b.isEmpty) {
          boxes.add(null);
        } else {
          // Верх рамки выделения — не верх строки: при высоте шрифта 1.5
          // рамка смещена вниз на половину межстрочного просвета. Гаснущая
          // копия, нарисованная с такого верха, оказывалась на 4–6 px ниже
          // текста — на глаз это «буква уезжает вниз при стирании». Верх
          // строки даёт каретка: её прямоугольник начинается ровно с него.
          final caret = tp.getOffsetForCaret(
            TextPosition(offset: cu),
            Rect.zero,
          );
          final r = b.first.toRect();
          if (animateWrap) {
            final previous = g.lineBox;
            final next = Rect.fromLTWH(
              r.left,
              caret.dy,
              r.width,
              tp.preferredLineHeight,
            );
            if (previous != null &&
                ((previous.top - next.top).abs() > .5 ||
                    (previous.left - next.left).abs() > .5)) {
              final now = nowGetter();
              final delta =
                  previous.topLeft + g.displacement(now) - next.topLeft;
              // A line break can move a word from the far right to the far
              // left. Never sweep it across the intervening, unchanged text.
              // Font fallback and changing glyph metrics can move a baseline by
              // a few pixels without the word actually changing lines.
              final sameLine =
                  (previous.top - next.top).abs() < next.height * .5;
              g.acrossField = !sameLine && delta.dx.abs() > next.height;
              // При вставке нескольких строк предыдущая позиция может
              // оказаться далеко от новой. Не срезаем путь до одной строки.
              final rows = delta.dy.abs() / math.max(1.0, next.height);
              g.travel = sameLine
                  ? .18
                  : .28 + .055 * (rows - 1).clamp(0.0, 4.0);
              if (g.acrossField) g.travel = math.max(g.travel, .31);
              final limit = g.acrossField
                  ? next.height * .32
                  : math.max(next.height, editable.size.height);
              g.shift = Offset(
                sameLine
                    ? delta.dx.clamp(-next.height, next.height)
                    : delta.dx.clamp(-8.0, 8.0),
                sameLine ? 0 : delta.dy.clamp(-limit, limit),
              );
              g.movedAt = now;
            }
            g.lineBox = next;
          }
          boxes.add(
            Rect.fromLTWH(
              at.dx + caret.dx,
              at.dy + caret.dy,
              r.width,
              r.height,
            ),
          );
        }
        cu += g.ch.length;
      }
      onBoxes(tp.plainText, boxes);
    }

    final Color base = style.color ?? const Color(0xFF000000);

    final clipRect = origin & editable.size;

    canvas.save();
    if (overflow) {
      canvas.clipRect(clipRect);
    }
    canvas.translate(at.dx, at.dy);
    if (animateWrap && glyphs.any((g) => g.shift != Offset.zero)) {
      _paintReflow(canvas, tp, clipRect.shift(-at));
    } else {
      tp.paint(canvas, Offset.zero);
    }
    if (!identical(tp, _cachedTp)) tp.dispose();
    canvas.restore();

    // Призраки ВСЕГДА обрезаем границами поля. Удалённая буква рисуется на
    // своём прежнем месте, а строка к этому моменту уже сдвинулась — без
    // клипа гаснущая буква «вылезала» за поле/подчёркивание (баг с буквами
    // за полосой при стирании).
    canvas.save();
    canvas.clipRect(clipRect);
    // Страховка от неограниченного роста кэша на очень длинном тексте.
    // Чистим ДО цикла, чтобы не уничтожить пейнтер, который уже отдан
    // текущему кадру.
    if (ghostPainters.length > 600) {
      for (final p in ghostPainters.values) {
        p.dispose();
      }
      ghostPainters.clear();
    }
    for (final gh in ghosts) {
      final now = nowGetter();
      final a = gh.alphaAt(now);
      if (a <= 0.01) continue;
      _ghostPainter(editable, gh.ch, a, base).paint(canvas, gh.posAt(now));
    }
    canvas.restore();
  }

  // Paint complete runs from the same shaped paragraph. No per-letter
  // layout during motion, no second scroll animation and no changes to IME
  // geometry, selection ranges or the caret.
  void _paintReflow(Canvas canvas, TextPainter tp, Rect viewport) {
    final now = nowGetter();
    final runs = <({Rect rect, Offset delta, double alpha})>[];
    final visible = viewport.inflate(tp.preferredLineHeight);
    for (final g in glyphs) {
      final r = g.lineBox;
      if (r == null ||
          r.isEmpty ||
          g.shift == Offset.zero ||
          (!visible.overlaps(r) &&
              !visible.overlaps(r.shift(g.displacement(now))))) {
        continue;
      }
      final delta = g.displacement(now);
      if (delta.distanceSquared < .0001) continue;
      final alpha = g.acrossField
          ? Curves.easeOutSine.transform(
              ((now - g.movedAt) / g.travel).clamp(0.0, 1.0),
            )
          : 1.0;
      if (runs.isNotEmpty) {
        final last = runs.last;
        if (last.rect.top == r.top &&
            last.alpha == alpha &&
            (last.delta - delta).distanceSquared < .001 &&
            last.rect.inflate(.5).overlaps(r)) {
          runs.last = (
            rect: last.rect.expandToInclude(r),
            delta: last.delta,
            alpha: alpha,
          );
          continue;
        }
      }
      runs.add((rect: r, delta: delta, alpha: alpha));
    }
    canvas.save();
    for (final run in runs) {
      canvas.clipRect(run.rect, clipOp: ClipOp.difference, doAntiAlias: false);
    }
    tp.paint(canvas, Offset.zero);
    canvas.restore();
    // Строки с одинаковым смещением рисуем одним проходом по абзацу.
    final groups = <(Offset, double), Path>{};
    for (final run in runs) {
      (groups[(run.delta, run.alpha)] ??= Path()).addRect(run.rect);
    }
    groups.forEach((key, path) {
      final (delta, alpha) = key;
      canvas.save();
      canvas.translate(delta.dx, delta.dy);
      canvas.clipPath(path, doAntiAlias: false);
      if (alpha < 1) {
        canvas.saveLayer(
          path.getBounds(),
          Paint()..color = const Color(0xffffffff).withValues(alpha: alpha),
        );
      }
      tp.paint(canvas, Offset.zero);
      if (alpha < 1) canvas.restore();
      canvas.restore();
    });
  }

  /// Гаснущая буква из кэша. Прозрачность квантуется на 16 ступеней: на
  /// глаз это неотличимо (ошибка ≤3%), зато раскладка текста происходит один
  /// раз на ступень, а не каждый кадр.
  TextPainter _ghostPainter(
    RenderEditable editable,
    String ch,
    double alpha,
    Color base,
  ) {
    const steps = 16;
    final step = (alpha * steps).round().clamp(0, steps);
    final key = '$ch#$step';
    final cached = ghostPainters[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(
        text: ch,
        style: _glyphStyle(
          ch,
        ).copyWith(color: base.withValues(alpha: base.a * step / steps)),
      ),
      textDirection: editable.textDirection,
      textScaler: editable.textScaler,
      strutStyle: editable.strutStyle,
      maxLines: 1,
    )..layout();
    ghostPainters[key] = painter;
    return painter;
  }

  ItalicController? get _format =>
      styler is ItalicController ? styler as ItalicController : null;

  InlineSpan _span() {
    var offset = 0;
    TextStyle run(String glyph) {
      final base = _glyphStyle(glyph);
      final result = _format?.atOffset(base, offset) ?? base;
      offset += glyph.length;
      return result;
    }

    final Color base = style.color ?? const Color(0xFF000000);
    if (glyphs.isEmpty) return const TextSpan(text: '');
    return TextSpan(
      style: style,
      children: <InlineSpan>[
        for (final g in glyphs)
          TextSpan(
            text: g.ch,
            // Отдельный шрифт для отдельных букв (широкое тире) — ровно
            // то же правило, что применило настоящее поле.
            style: run(g.ch).copyWith(
              color: base.withValues(
                alpha: base.a * g.alphaAt(nowGetter(), duration),
              ),
            ),
          ),
      ],
    );
  }

  /// Стиль буквы с учётом правила контроллера.
  TextStyle _glyphStyle(String glyph) {
    final GlyphStyling? s = styler;
    return s == null ? style : s.styleForGlyph(style, glyph);
  }

  /// Капсула вместо прямоугольника темы. Прямоугольник рисовался под
  /// слоем букв и обрезался скруглением поля, поэтому концы «улетали» за фон.
  void _paintRoundedSelection(
    Canvas canvas,
    RenderEditable editable,
    Offset origin,
  ) {
    final selection = editable.selection;
    if (!editable.hasFocus ||
        selection == null ||
        !selection.isValid ||
        selection.isCollapsed) {
      return;
    }
    final boxes = editable.getBoxesForSelection(selection);
    if (boxes.isEmpty) return;
    final paint = Paint()..color = selectionInk;
    canvas.save();
    canvas.clipRect(origin & editable.size);
    final viewport = origin & editable.size;
    Rect? line;
    void drawLine(Rect bounds) {
      final rect = bounds.intersect(viewport).deflate(.45);
      if (rect.isEmpty) return;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
        paint,
      );
    }

    // One capsule per line, even with mixed scripts, emoji or fallback fonts.
    for (final box in boxes) {
      final rect = box.toRect().shift(origin);
      if (rect.isEmpty) continue;
      if (line != null &&
          (line.center.dy - rect.center.dy).abs() < .45 * line.height &&
          rect.left <= line.right + 1 &&
          rect.right >= line.left - 1) {
        line = line.expandToInclude(rect);
      } else {
        if (line != null) drawLine(line);
        line = rect;
      }
    }
    if (line != null) drawLine(line);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SmoothTypingPainter oldDelegate) => true;

  static RenderEditable? _findEditable(RenderObject ro) {
    if (ro is RenderEditable) return ro;
    RenderEditable? found;
    ro.visitChildren((RenderObject child) {
      found ??= _findEditable(child);
    });
    return found;
  }
}
