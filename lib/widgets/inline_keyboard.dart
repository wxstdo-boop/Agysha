import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/rendering.dart';

import 'package:material_ui/material_ui.dart';

import 'tilt_surface.dart';
import '../services/haptics.dart';
import '../services/key_sound.dart';
import '../utils/design_tokens.dart';
import '../utils/motion_prefs.dart';
import 'press_scale.dart';

/// Встроенная клавиатура «под тему приложения».
///
/// Используется вместо системной там, где это уместно по замыслу экрана
/// (например, лист «Добавить друга»): панель живёт прямо в листе, окрашена в
/// цвета текущей темы и не зависит от раскладок и скинов чужой клавиатуры.
/// Поля ввода при этом делают `readOnly`, чтобы системная панель не
/// выскакивала поверх.
///
/// Символы отдаются наружу через [onChar]; управление — через [onBackspace]
/// и [onSpace]. Набор намеренно короткий: буквы (кириллица + латиница),
/// цифры, пробел, возврат и КЛАВИША-РЕГИСТР — этого достаточно, чтобы
/// спокойно набрать и имя, и счёт.
///
/// Регистр держит сама клавиатура (состояние [_shift]): тап по «⇧» делает
/// СЛЕДУЮЩУЮ букву заглавной и сам гаснет — как на системной панели, где
/// Shift одноразовый. Двойной тап включает Caps Lock; следующий тап
/// его выключает. Раньше во второй строке стоял ВТОРОЙ «стереть»: две
/// одинаковые кнопки возврата в одной панели читались ошибкой раскладки, а
/// заглавную букву набрать было нельзя вообще.
class InlineKeyboard extends StatefulWidget {
  final TextEditingController? sentenceInput;
  final ValueChanged<String> onChar;
  final VoidCallback onBackspace;
  final VoidCallback onSpace;

  /// Необязательная кнопка-действие прямо в клавиатуре (например, «Добавить»
  /// в листе друга): подпись и обработчик. Пусто — клавиатура остаётся
  /// «чистой», без кнопки. Так главное действие листа можно подтвердить,
  /// не отрывая палец от набора.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Акцентный тон кнопки-действия: её должно быть видно, она отличается от
  /// обычных клавиш набора.
  final bool actionEmphasized;

  /// Полоска-ручка над панелью: тап или движение вниз сворачивают клавиатуру.
  /// Если не задана, панель выглядит как раньше — без ручки.
  final VoidCallback? onCollapse;

  /// Состояние внешней полки; null у самостоятельной клавиатуры.
  final bool? shelfOpen;

  /// Высота одной клавиши.
  final double keyHeight;

  /// Widen painted letters without changing key caps or hit targets.
  final bool wideLetters;

  const InlineKeyboard({
    super.key,
    this.sentenceInput,
    required this.onChar,
    required this.onBackspace,
    required this.onSpace,
    this.actionLabel,
    this.onAction,
    this.actionEmphasized = true,
    this.onCollapse,
    this.shelfOpen,
    this.keyHeight = 46,
    this.wideLetters = false,
  });

  @override
  State<InlineKeyboard> createState() => _InlineKeyboardState();
}

// Зазоры между шляпками видны, но не теряют касания: сам слот больше
// шляпки и не меняет размер во время анимации.
const _keyCapInset = EdgeInsets.symmetric(horizontal: 0.15, vertical: 4);

Widget Function(BuildContext, double) _keyClick(Color color) {
  // Progress already comes from an eased fade in PressScale. Applying a
  // second easing here would cluster brightness around a single frame.
  return (_, progress) => Padding(
    padding: _keyCapInset,
    child: DecoratedBox(
      key: const ValueKey('inline_keyboard_press_overlay'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.md),
        color: color.withValues(alpha: 0.07 * progress),
      ),
    ),
  );
}

class _InlineKeyboardState extends State<InlineKeyboard>
    with TickerProviderStateMixin {
  /// Регистр включён: следующая буква уйдёт ЗАГЛАВНОЙ, после чего гаснет.
  bool _shift = false;
  bool _capsLock = false;
  Timer? _shiftTapGuard;

  /// Общий переход регистра без сдвига строки или изменения размера букв.
  late final AnimationController _caseAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final Animation<double> _caseCurve = CurvedAnimation(
    parent: _caseAnim,
    curve: Curves.easeInOutSine,
  );

  late final AnimationController _layoutAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );
  late final Animation<double> _layoutInk = Tween<double>(
    begin: 0.38,
    end: 1,
  ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_layoutAnim);

  // Screen coordinates stay stable while the handle itself is deforming.
  Offset _last = Offset.zero, _pull = Offset.zero, _target = Offset.zero;
  Offset _velocity = Offset.zero;
  final _drag = ValueNotifier(Offset.zero);
  static const _sideLimit = 28.0;
  late final _spring = createTicker(_step);
  Duration _elapsed = Duration.zero;
  bool _held = false;

  void _follow() {
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _spring.stop();
      _velocity = Offset.zero;
      _drag.value = Offset(0, _target.dy);
    } else if (!_spring.isActive) {
      _elapsed = Duration.zero;
      _spring.start();
    }
  }

  void _step(Duration elapsed) {
    var dt = (elapsed - _elapsed).inMicroseconds.clamp(0, 48000) / 1e6;
    _elapsed = elapsed;
    var pos = _drag.value;
    // Small integration steps keep the rebound consistent on slower displays.
    while (dt > 0) {
      final h = math.min(dt, .004);
      final accel =
          (_target - pos) * (_held ? 1050 : 260) -
          _velocity * (_held ? 58 : 23);
      _velocity += accel * h;
      pos += _velocity * h;
      dt -= h;
    }
    if ((_target - pos).distance < .025 && _velocity.distance < .45) {
      _spring.stop();
      _velocity = Offset.zero;
      pos = _target;
    }
    _drag.value = pos;
  }

  // Keep the uncompressed distance so reversing retraces the same path.
  double _resisted(double distance) {
    if (distance < 0) return distance / (1 - distance / 32);
    const free = 96.0;
    final extra = distance - free;
    return extra <= 0 ? distance : free + extra / (1 + extra / 108);
  }

  /// До этой величины тянем — панель возвращается; дальше — уезжает.
  static const double _collapseThreshold = 34;

  @override
  void initState() {
    super.initState();
    // Звук клавиш греется, пока панель выезжает: к первому тапу семпл уже
    // в памяти и звучит без задержки.
    widget.sentenceInput?.addListener(_sentenceChanged);
    _shift = _sentenceStart;
    _caseAnim.value = _shift ? 1 : 0;
    unawaited(KeySound.warmUp());
  }

  @override
  void didUpdateWidget(covariant InlineKeyboard old) {
    super.didUpdateWidget(old);
    if (old.sentenceInput != widget.sentenceInput) {
      old.sentenceInput?.removeListener(_sentenceChanged);
      widget.sentenceInput?.addListener(_sentenceChanged);
      _sentenceChanged();
    }
    if (widget.shelfOpen != true || old.shelfOpen != false) return;
    // Быстрое раскрытие может застать ту же панель на полпути наружу:
    // не ждём её размонтирования, иначе смещение от старого свайпа залипнет.
    _returnPanel();
  }

  @override
  void dispose() {
    widget.sentenceInput?.removeListener(_sentenceChanged);
    _shiftTapGuard?.cancel();
    _caseAnim.dispose();
    _layoutAnim.dispose();
    _spring.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _startHandle(Offset position) {
    _last = position;
    _held = true;
    final d = _drag.value.dy.clamp(-31.9, 203.9);
    final x = _drag.value.dx.clamp(-27.9, 27.9);
    _pull = Offset(
      x / (1 - x.abs() / _sideLimit),
      d < 0
          ? d / (1 + d / 32)
          : d <= 96
          ? d
          : 96 + (d - 96) / (1 - (d - 96) / 108),
    );
    _target = _drag.value;
  }

  void _onHandleDrag(Offset position) {
    _pull += position - _last;
    _last = position;
    _target = Offset(
      _pull.dx / (1 + _pull.dx.abs() / _sideLimit),
      _resisted(_pull.dy),
    );
    _follow();
  }

  void _onHandleRelease() {
    if (_target.dy > _collapseThreshold) {
      _onHandleTap();
    } else {
      _returnPanel();
    }
  }

  void _onHandleTap() {
    _held = false;
    _target = Offset(0, _target.dy);
    _follow();
    widget.onCollapse?.call();
  }

  void _returnPanel() {
    _held = false;
    _target = Offset.zero;
    _follow();
  }

  bool get _sentenceStart {
    final value = widget.sentenceInput?.value;
    if (value == null) return false;
    final end = value.selection.isValid
        ? value.selection.start
        : value.text.length;
    final before = value.text.substring(0, end).trimRight();
    return before.isEmpty || RegExp(r'[.!?…][»”")]*$').hasMatch(before);
  }

  void _sentenceChanged() {
    if (_capsLock || !mounted) return;
    final next = _sentenceStart;
    if (next != _shift) _setShift(next);
  }

  void _setShift(bool on) {
    setState(() => _shift = on);
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _caseAnim.value = on ? 1 : 0;
    } else if (on) {
      _caseAnim.forward();
    } else {
      _caseAnim.reverse();
    }
  }

  void _tapShift() {
    if (_capsLock) {
      _capsLock = false;
      _shiftTapGuard?.cancel();
      _setShift(false);
      return;
    }
    if (_shift) {
      // Only a second quick touch locks the mode. A deliberate later
      // touch cancels the existing one-shot Shift.
      _capsLock = _shiftTapGuard?.isActive ?? false;
      _shiftTapGuard?.cancel();
      if (!_capsLock) _setShift(false);
      return;
    }
    _setShift(true);
    _shiftTapGuard = Timer(const Duration(milliseconds: 185), () {});
  }

  static const List<String> _digits = [
    '1',
    '2',
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
    '0',
  ];
  static const List<String> _row1 = [
    'й',
    'ц',
    'у',
    'к',
    'е',
    'н',
    'г',
    'ш',
    'щ',
    'з',
    'х',
  ];
  static const List<String> _row2 = [
    'ф',
    'ы',
    'в',
    'а',
    'п',
    'р',
    'о',
    'л',
    'д',
    'ж',
    'э',
  ];
  static const List<String> _row3 = [
    'я',
    'ч',
    'с',
    'м',
    'и',
    'т',
    'ь',
    'б',
    'ю',
    'ъ',
  ];

  /// Латинская раскладка: имена друзей и ники часто пишут латиницей, а
  /// кириллическая панель их набрать не могла.
  static const List<String> _en1 = [
    'q',
    'w',
    'e',
    'r',
    't',
    'y',
    'u',
    'i',
    'o',
    'p',
  ];
  static const List<String> _en2 = [
    'a',
    's',
    'd',
    'f',
    'g',
    'h',
    'j',
    'k',
    'l',
  ];
  static const List<String> _en3 = ['z', 'x', 'c', 'v', 'b', 'n', 'm'];

  /// Символы: то, чего не хватало для «живого» текста — скобки, кавычки,
  /// вопросительный знак и прочее. Цифры уже есть в верхнем ряду.
  static const List<String> _sym1 = [
    '!',
    '"',
    '№',
    '%',
    ':',
    ';',
    '?',
    '*',
    '(',
    ')',
  ];
  static const List<String> _sym2 = [
    '-',
    '+',
    '=',
    '/',
    '\\',
    '@',
    '#',
    '&',
    '_',
    '^',
  ];
  static const List<String> _sym3 = [
    '[',
    ']',
    '{',
    '}',
    '<',
    '>',
    '|',
    '~',
    '`',
  ];

  /// Текущая раскладка панели.
  _KeyboardLayout _layout = _KeyboardLayout.ru;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Клавиатура живёт в своём масштабе текста. Системный «крупный шрифт»
    // (у владельца он включён) раздувал глиф до 36–42 px при шляпке 32 px:
    // буква упиралась в края, ряд читался «сжатым» и съехавшим, а подпись
    // вылезала из-под фона клавиши. Размер букв задаём сами и ровно.
    final Widget panel = MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: Container(
        key: const ValueKey('inline_keyboard_panel'),
        // Бока — минимальные: 11 клавиш в ряду на узком экране упирались
        // в скруглённые углы листа (владелец: «по бокам не влезает»).
        // Вертикаль оставляем воздушной.
        // Бока — 6 px: крайние клавиши больше не наезжают на скругление листа
        // и «не заезжают» в стенки окна. Сами клавиши чуть уже, зато ряд
        // читается целым — владелец просил именно уменьшить панель по бокам.
        // Боковые поля панели поджаты: клавиши должны быть шире, чтобы по ним
        // попадать пальцем (владелец: «кнопки на клавиатуре расширь»).
        padding: EdgeInsets.fromLTRB(
          0,
          widget.onCollapse == null ? 8 : 0,
          0,
          10,
        ),
        decoration: BoxDecoration(
          // Панель — нейтральное стекло: сквозь неё просвечивает лист, и
          // клавиатура читается его частью, а не чужой красной вставкой.
          // Оттенок берём из текста темы (onSurface), поэтому панель одинаково
          // спокойно выглядит на любой палитре — и светлой, и тёмной.
          color: Color.alphaBlend(
            theme.colorScheme.onSurface.withValues(alpha: 0.06),
            theme.colorScheme.surfaceContainer.withValues(alpha: 0.30),
          ),
          // Скруглены ВСЕ углы: панель сидит внутри листа, и нижние углы
          // раньше обрезались о скругление окна.
          borderRadius: BorderRadius.circular(Radii.xl),
          border: Border.all(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.16),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onCollapse != null)
              _CollapseHandle(
                theme: theme,
                onTap: _onHandleTap,
                onStart: _startHandle,
                onDrag: _onHandleDrag,
                onRelease: _onHandleRelease,
                onCancel: _returnPanel,
              ),
            _row(theme, _digits, widget.keyHeight),
            // Держим один набор клавиш и фиксированную высоту. Если
            // кросс-фейдить целые ряды, их полупрозрачные фоны наслаиваются
            // при быстрой смене; проявляем только надписи новых клавиш.
            SizedBox(
              height: 3 * (widget.keyHeight + 8),
              child: Center(
                child: Column(
                  key: ValueKey(_layout),
                  mainAxisSize: MainAxisSize.min,
                  children: _layoutRows(theme),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: _Key(
                    theme: theme,
                    label: _layout.badge,
                    labelInk: _layoutInk,
                    height: widget.keyHeight,
                    onTap: _cycleLayout,
                  ),
                ),
                Expanded(
                  flex: 1,
                  child: _Key(
                    theme: theme,
                    label: ',',
                    height: widget.keyHeight,
                    small: true,
                    onTap: () => widget.onChar(','),
                  ),
                ),
                Expanded(
                  // Кнопка-действие отъедает часть строки у пробела: так она
                  // заметная, но не отдельная «полка» под клавиатурой.
                  flex: widget.actionLabel == null ? 4 : 3,
                  child: _Key(
                    theme: theme,
                    label: 'пробел',
                    height: widget.keyHeight,
                    onTap: widget.onSpace,
                  ),
                ),
                Expanded(
                  flex: 1,
                  child: _Key(
                    theme: theme,
                    label: '.',
                    height: widget.keyHeight,
                    small: true,
                    onTap: () => widget.onChar('.'),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: _Key(
                    theme: theme,
                    icon: Icons.backspace_outlined,
                    height: widget.keyHeight,
                    // Возврат повторяется при удержании — как у системной
                    // клавиатуры: стереть длинное имя одним тапом было нельзя.
                    repeat: true,
                    onTap: widget.onBackspace,
                  ),
                ),
                if (widget.actionLabel != null) ...[
                  Expanded(
                    flex: 3,
                    child: _Key(
                      theme: theme,
                      label: widget.actionLabel,
                      height: widget.keyHeight,
                      emphasized: widget.actionEmphasized,
                      onTap: widget.onAction ?? () {},
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
    return AnimatedBuilder(
      animation: _drag,
      child: RepaintBoundary(child: panel),
      builder: (_, child) {
        final d = _drag.value.dy;
        final x = _drag.value.dx;
        final strain = x.abs() / _sideLimit;
        final stretch = d < 0 ? -d : math.max(0.0, d - 96) * .32;
        return Opacity(
          opacity: 1 - (d / 212).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(x * .44, math.max(0.0, d) - stretch * .5),
            child: TiltSurface(
              key: const ValueKey('keyboard_elastic_panel'),
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(0, 0, 1 + strain * strain * .058)
                ..setEntry(
                  1,
                  1,
                  1 +
                      stretch / (5 * widget.keyHeight + 50) -
                      strain * strain * .018,
                )
                ..setEntry(0, 1, -x * .88 / (5 * widget.keyHeight + 50))
                ..setEntry(1, 0, x * .00055),
              child: child,
            ),
          ),
        );
      },
    );
  }

  /// Три ряда букв текущей раскладки. Символы показываются на том же числе
  /// рядов, поэтому высота панели при переключении не прыгает.
  List<Widget> _layoutRows(ThemeData theme) {
    final height = widget.keyHeight;
    final ink = _layoutInk;
    switch (_layout) {
      case _KeyboardLayout.ru:
        return [
          _row(theme, _row1, height, ink: ink),
          _row(theme, _row2, height, ink: ink),
          // В нижнем ряду букв — РЕГИСТР. «Стереть» на панели ОДИН (в нижней
          // строке): второй возврат рядом с буквами читался ошибкой раскладки,
          // а заглавную букву набрать было нельзя вообще.
          _row(theme, _row3, height, leadingShift: true, ink: ink),
        ];
      case _KeyboardLayout.en:
        return [
          _row(theme, _en1, height, ink: ink),
          _row(theme, _en2, height, ink: ink),
          _row(
            theme,
            _en3,
            height,
            leadingShift: true,
            trailingBackspace: true,
            ink: ink,
          ),
        ];
      case _KeyboardLayout.symbols:
        return [
          _row(theme, _sym1, height, ink: ink),
          _row(theme, _sym2, height, ink: ink),
          _row(theme, _sym3, height, ink: ink),
        ];
    }
  }

  /// RU → EN → символы → RU. Одноразовый Shift сбрасывается, но
  /// Caps Lock остаётся включённым до ручного выключения.
  void _cycleLayout() {
    Haptics.select();
    _shiftTapGuard?.cancel();
    setState(() {
      _layout = switch (_layout) {
        _KeyboardLayout.ru => _KeyboardLayout.en,
        _KeyboardLayout.en => _KeyboardLayout.symbols,
        _KeyboardLayout.symbols => _KeyboardLayout.ru,
      };
      _shift = _capsLock || _sentenceStart;
    });
    final reduceMotion =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    // У старого набора больше нет видимых клавиш; в новом регистр сразу
    // соответствует тому, какой символ отдаст тап.
    _caseAnim.value = _shift ? 1 : 0;
    if (reduceMotion) {
      _layoutAnim.value = 1;
    } else {
      // Не начинаем новое затухание, если предыдущее ещё не закончилось.
      // Повторные тапы меняют набор сразу и не сбрасывают яркость букв.
      if (!_layoutAnim.isAnimating) _layoutAnim.forward(from: 0);
    }
  }

  /// Одноразовый Shift гаснет после буквы; Caps Lock выключает сам человек.
  void _tap(String ch) {
    final text = _shift ? ch.toUpperCase() : ch;
    if (_shift && !_capsLock && text != ch) {
      _shiftTapGuard?.cancel();
      _setShift(false);
    }
    widget.onChar(text);
  }

  Widget _row(
    ThemeData theme,
    List<String> chars,
    double height, {
    bool leadingShift = false,
    bool trailingBackspace = false,
    Animation<double>? ink,
  }) {
    return Row(
      children: [
        if (leadingShift)
          Expanded(
            child: _Key(
              theme: theme,
              icon: _shift
                  ? Icons.keyboard_capslock
                  : Icons.keyboard_capslock_outlined,
              height: height,
              active: _shift,
              onTap: _tapShift,
            ),
          ),
        for (final c in chars)
          Expanded(
            // Fade on a common optical centre. Large vertical travel produces
            // two overlapping baselines when shift reverses during typing.
            child: _CaseGlyph(
              lower: c,
              upper: c.toUpperCase(),
              wide: widget.wideLetters && c != c.toUpperCase(),
              animation: _caseCurve,
              ink: ink,
              height: height,
              theme: theme,
              onTap: () => _tap(c),
            ),
          ),
        if (trailingBackspace)
          Expanded(
            child: _Key(
              theme: theme,
              icon: Icons.backspace_outlined,
              height: height,
              repeat: true,
              onTap: widget.onBackspace,
            ),
          ),
      ],
    );
  }
}

/// Раскладки панели. Порядок переключения — RU → EN → символы.
enum _KeyboardLayout {
  ru('EN'),
  en('!#'),
  symbols('RU');

  /// Что написано на клавише-переключателе: СЛЕДУЮЩАЯ раскладка, а не
  /// текущая — так понятно, куда попадёшь по тапу.
  final String badge;
  const _KeyboardLayout(this.badge);
}

/// Полоска над клавишами: тянется вниз или нажимается — клавиатура уезжает.
/// Отдельная маленькая зона, чтобы не отнимать место у клавиш.
class _CollapseHandle extends StatelessWidget {
  final ThemeData theme;
  final VoidCallback onTap;
  final ValueChanged<Offset> onStart, onDrag;
  final VoidCallback onRelease;
  final VoidCallback onCancel;

  const _CollapseHandle({
    required this.theme,
    required this.onTap,
    required this.onStart,
    required this.onDrag,
    required this.onRelease,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Haptics.light();
        onTap();
      },
      // Панель ведёт себя как окно Ады за маркер: идёт за пальцем, а на
      // отпускании коротко доезжает вниз или возвращается на место.
      onPanStart: (d) {
        Haptics.light();
        onStart(d.globalPosition);
      },
      onPanUpdate: (d) => onDrag(d.globalPosition),
      onPanEnd: (_) => onRelease(),
      onPanCancel: onCancel,
      child: SizedBox(
        height: 26,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 46,
            height: 4,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}

/// Полка клавиатуры: свёрнутая — узкая ручка, развёрнутая — панель клавиш.
///
/// Высоту ведёт ОДИН контроллер: панель клавиш и ручка живут в одной колонке,
/// и их высоты идут навстречу друг другу (t и 1−t). Раньше здесь стояли
/// `AnimatedSize` + `AnimatedSwitcher`: свёрнутая ручка рождалась вверху
/// высокой панели и потом уезжала вниз, а старая панель гасла поверх неё —
/// на сворачивании это читалось как рывок и мигание внизу листа.
class InlineKeyboardShelf extends StatefulWidget {
  /// Развёрнута ли панель.
  final bool open;
  final bool showHandle;

  /// Свернуть панель (ручка внутри самой панели).
  final VoidCallback onCollapse;

  /// Развернуть панель тапом по ручке.
  final VoidCallback onExpand;

  final TextEditingController? sentenceInput;
  final ValueChanged<String> onChar;
  final VoidCallback onBackspace;
  final VoidCallback onSpace;

  final double keyHeight;

  /// Widen painted letters without changing key caps or hit targets.
  final bool wideLetters;

  const InlineKeyboardShelf({
    super.key,
    required this.open,
    this.showHandle = true,
    required this.onCollapse,
    required this.onExpand,
    this.sentenceInput,
    required this.onChar,
    required this.onBackspace,
    required this.onSpace,
    this.keyHeight = 46,
    this.wideLetters = false,
  });

  @override
  State<InlineKeyboardShelf> createState() => _InlineKeyboardShelfState();
}

class _InlineKeyboardShelfState extends State<InlineKeyboardShelf>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 330),
    value: widget.open ? 1 : 0,
  );

  // The key grid is expensive to mount. Don't lay it out behind the
  // opening chat/friend sheet. A direct tap always takes priority.
  Animation<double>? _entrance;
  bool _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    final animation = ModalRoute.of(context)?.animation;
    if (identical(_entrance, animation) && animation != null) return;
    _entrance?.removeStatusListener(_onEntrance);
    _entrance = animation;
    _ready = widget.open || animation?.status != AnimationStatus.forward;
    if (!_ready) animation?.addStatusListener(_onEntrance);
  }

  void _onEntrance(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _entrance?.removeStatusListener(_onEntrance);
    if (mounted && !_ready) setState(() => _ready = true);
  }

  @override
  void didUpdateWidget(covariant InlineKeyboardShelf old) {
    super.didUpdateWidget(old);
    if (widget.open) _ready = true;
    if (old.open == widget.open) return;
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _ctrl.value = widget.open ? 1 : 0;
    } else if (widget.open) {
      _ctrl.forward();
    } else {
      _ctrl.reverse();
    }
  }

  @override
  void dispose() {
    _entrance?.removeStatusListener(_onEntrance);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Содержимое полки собираем один раз на сборку полки, а не на каждом
    // кадре анимации: иначе AnimatedBuilder пересобирал бы всю клавиатуру
    // 60 раз в секунду, пока панель выезжает или уезжает. Меняются только
    // обёртки высоты и прозрачности.
    final panel = !_ready
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 12),
            child: IgnorePointer(
              ignoring: !widget.open,
              child: InlineKeyboard(
                keyHeight: widget.keyHeight,
                wideLetters: widget.wideLetters,
                shelfOpen: widget.open,
                sentenceInput: widget.sentenceInput,
                onChar: widget.onChar,
                onBackspace: widget.onBackspace,
                onSpace: widget.onSpace,
                onCollapse: widget.onCollapse,
              ),
            ),
          );
    final handle = IgnorePointer(
      ignoring: widget.open,
      child: InlineKeyboardHandle(onExpand: widget.onExpand),
    );
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = Curves.easeInOutSine.transform(_ctrl.value);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The top edge follows the shrinking shelf down in one pass.
            Offstage(
              offstage: t <= 0.001,
              child: TickerMode(
                enabled: t > 0.001,
                child: ClipRect(
                  clipBehavior: t == 1 ? Clip.none : Clip.hardEdge,
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: t,
                    child: Opacity(
                      opacity: t,
                      child: RepaintBoundary(child: panel),
                    ),
                  ),
                ),
              ),
            ),
            // Ручка растёт и проявляется навстречу панели — с той же кривой,
            // поэтому сумма высот меняется плавно, без щелчка в конце.
            if (widget.showHandle && t < 0.999)
              ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: 1 - t,
                  child: Opacity(opacity: 1 - t, child: handle),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Узкая полоска на месте свёрнутой клавиатуры: тап возвращает панель.
/// Живёт по тому же адресу, где была клавиатура, поэтому лист не прыгает.
class InlineKeyboardHandle extends StatelessWidget {
  final VoidCallback onExpand;
  final String label;

  const InlineKeyboardHandle({
    super.key,
    required this.onExpand,
    this.label = 'Клавиатура',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Сырой pointer вместо onTap: после опускания клавиатуры первое касание
    // иногда уходило в арену жестов ещё уезжавшей панели — ручка открывалась
    // лишь со второго тапа. Listener срабатывает до арены и всегда, а
    // повторный вызов раскрытия идемпотентен.
    return Listener(
      behavior: HitTestBehavior.opaque,
      // Раскрываем на ОТПУСКАНИИ, а не на касании: раньше панель уезжала
      // вверх в тот же кадр, и отдача (уменьшение + 3D-наклон) не успевала
      // показаться — кнопка казалась «мёртвой» (владелец: «3д отдачи нет
      // и уменьшения нажатия»). Сырой Listener не участвует в арене
      // жестов, поэтому pointer-up доходит всегда, даже если панель в этот
      // момент ещё доигрывает схлопывание.
      onPointerDown: (_) => Haptics.light(),
      onPointerUp: (_) => onExpand(),
      // Та же отдача, что у клавиш: свёрнутая панель — тоже кнопка.
      child: PressScale(
        pressedScale: 0.9,
        softTilt: true,
        enableTilt: true,
        maxTiltAngle: 0.14,
        duration: const Duration(milliseconds: 90),
        releaseDuration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        releaseCurve: Curves.easeOutCubic,
        smoothPressOverlay: true,
        keyStretch: true,
        surfaceStretch: 0.07,
        repeatGuard: Duration.zero,
        keySurface: DecoratedBox(
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              theme.colorScheme.onSurface.withValues(alpha: 0.05),
              theme.colorScheme.surfaceContainer.withValues(alpha: 0.34),
            ),
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.10),
            ),
          ),
        ),
        child: Container(
          height: 38,
          margin: const EdgeInsets.fromLTRB(8, 2, 8, 6),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _KeyboardMark(size: 18),
              const SizedBox(width: 8),
              TiltLabel(
                child: Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.glassText,
                    fontWeight: Weights.semibold,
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

/// Три клавиши вместо системной пиктограммы клавиатуры.
class _KeyboardMark extends StatelessWidget {
  const _KeyboardMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return CustomPaint(
      size: Size(size, size * 0.72),
      painter: _KeyboardMarkPainter(ink),
    );
  }
}

class _KeyboardMarkPainter extends CustomPainter {
  const _KeyboardMarkPainter(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, size.height * 0.08, size.width, size.height * 0.84),
      Radius.circular(size.height * 0.22),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (size.height * 0.08).clamp(1.1, 1.8)
        ..color = ink,
    );
    final fill = Paint()..color = ink;
    final gap = size.width * 0.07;
    final w = (size.width * 0.72 - gap * 2) / 3;
    final h = size.height * 0.22;
    final y = size.height * 0.28;
    final x0 = size.width * 0.14;
    for (var i = 0; i < 3; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x0 + i * (w + gap), y, w, h),
          Radius.circular(h * 0.45),
        ),
        fill,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x0, y + h + size.height * 0.1, w * 3 + gap * 2, h * 0.7),
        Radius.circular(h * 0.4),
      ),
      fill,
    );
  }

  @override
  bool shouldRepaint(covariant _KeyboardMarkPainter oldDelegate) =>
      oldDelegate.ink != ink;
}

/// Одна клавиша: «вдавливание» под пальцем, тактильный отклик и (для возврата)
/// авто-повтор при удержании.
class _Key extends StatefulWidget {
  final ThemeData theme;
  final String? label;
  final Animation<double>? labelInk;
  final IconData? icon;
  final double height;
  final VoidCallback onTap;

  /// Акцентная клавиша-действие: залита брендовым красным плотнее прочих и
  /// с белым текстом — она читается как кнопка, а не как буква.
  final bool emphasized;

  /// Повторять действие, пока палец держится (для «стереть»).
  final bool repeat;

  /// Клавиша-режим в активном состоянии (например, включённый регистр):
  /// подсвечена, чтобы было видно, что следующий ввод — заглавный.
  final bool active;

  /// Узкая клавиша (запятая, точка, переключатель раскладки): буква мельче,
  /// чтобы не упиралась в края.
  final bool small;

  const _Key({
    required this.theme,
    required this.height,
    required this.onTap,
    this.label,
    this.labelInk,
    this.icon,
    this.repeat = false,
    this.emphasized = false,
    this.active = false,
    this.small = false,
  });

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  Timer? _hold;
  final Set<int> _holdPointers = <int>{};

  /// Задержка до первого повтора и шаг между повторами: сначала пауза, чтобы
  /// одиночный тап не «строчил», потом — ровное частое стирание.
  static const Duration _delay = Duration(milliseconds: 380);
  static const Duration _tick = Duration(milliseconds: 70);

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  void _startHold(int pointer) {
    if (!widget.repeat || !_holdPointers.add(pointer)) return;
    if (_holdPointers.length > 1) return;
    _hold = Timer(_delay, () {
      _hold = Timer.periodic(_tick, (_) {
        Haptics.select();
        widget.onTap();
      });
    });
  }

  void _stopHold(int pointer) {
    if (!_holdPointers.remove(pointer) || _holdPointers.isNotEmpty) return;
    _hold?.cancel();
    _hold = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final cs = theme.colorScheme;
    // Клавиши — стекло темы: обычная шляпка чуть светлее панели, нажатая
    // (регистр) и кнопка-действие залиты акцентом палитры. Красного в
    // клавиатуре нет: она должна читаться частью листа, а не отдельной
    // яркой вставкой.
    final keyColor = widget.emphasized
        ? cs.primary.withValues(alpha: 0.92)
        : widget.active
        ? cs.primary.withValues(alpha: 0.72)
        : Color.alphaBlend(
            cs.onSurface.withValues(alpha: 0.06),
            cs.surfaceContainerHighest.withValues(alpha: 0.30),
          );
    return PressScale(
      keySurface: Padding(
        padding: _keyCapInset,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: keyColor,
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(
              color:
                  (widget.active || widget.emphasized
                          ? cs.primary
                          : cs.onSurface)
                      .withValues(
                        alpha: widget.active || widget.emphasized ? 0.55 : 0.10,
                      ),
            ),
          ),
        ),
      ),
      pressedScale: 0.935,
      keyStretch: true,
      surfaceStretch: .13,
      softTilt: true,
      duration: const Duration(milliseconds: 210),
      releaseDuration: const Duration(milliseconds: 360),
      trackOverlappingPointers: true,
      curve: Curves.easeInOutSine,
      minTapProgress: 0.34,
      maxTiltAngle: 0.11,
      smoothPressOverlay: true,
      pressOverlay: _keyClick(
        widget.emphasized || widget.active ? Colors.white : cs.onSurface,
      ),
      // Каждый тап клавиши обязан отозваться: общий «страж повтора»
      // (150 мс) на быстром наборе глотал каждое второе нажатие, и шляпка
      // казалась «залипшей». Заодно страховка: если отпускание потерялось,
      // отдача снимается сама.
      repeatGuard: Duration.zero,
      maxPressDuration: const Duration(seconds: 8),
      // Listener покрывает весь неподвижный слот и отдаёт символ сразу,
      // не дожидаясь отпускания; PressScale двигает только изображение.
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if ((event.buttons & kPrimaryButton) == 0) return;
          // Commit input before scheduling platform sound/haptic feedback.
          widget.onTap();
          _startHold(event.pointer);
          Haptics.select();
          unawaited(KeySound.tap());
        },
        onPointerUp: (event) => _stopHold(event.pointer),
        onPointerCancel: (event) => _stopHold(event.pointer),
        child: Padding(
          padding: _keyCapInset,
          child: Container(
            height: widget.height,
            alignment: Alignment.center,
            child: widget.icon != null
                ? AnimatedSwitcher(
                    duration: const Duration(milliseconds: 280),
                    switchInCurve: Curves.easeInOutSine,
                    switchOutCurve: Curves.easeInOutSine,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.88, end: 1).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutCubic,
                          ),
                        ),
                        child: child,
                      ),
                    ),
                    child: Icon(
                      widget.icon,
                      key: ValueKey(widget.icon),
                      size: 22,
                      color: widget.active ? Colors.white : cs.onSurfaceVariant,
                    ),
                  )
                : TiltLabel(child: _buildLabel(theme)),
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(ThemeData theme) {
    final label = Text(
      widget.label!,
      key: ValueKey<String>(widget.label!),
      style: theme.textTheme.titleMedium?.copyWith(
        fontSize: widget.small ? 19 : null,
        fontWeight: Weights.semibold,
        color: widget.emphasized ? Colors.white : theme.colorScheme.glassText,
      ),
    );
    // У переключателя одна актуальная подпись, иначе серия тапов снова
    // наслоит старые названия. Состояние отдачи самой кнопки не сбрасываем.
    final ink = widget.labelInk;
    if (ink != null) return FadeTransition(opacity: ink, child: label);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 170),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: label,
    );
  }
}

/// Одна буква клавиши, у которой регистр меняется ПЛАВНО.
///
/// Обе версии живут в одном слоте и меняют только прозрачность.
/// При отмене переход продолжается с текущего кадра без пересборки глифов.
class _CaseGlyph extends StatelessWidget {
  final String lower;
  final String upper;
  final bool wide;
  final Animation<double> animation;
  final Animation<double>? ink;
  final double height;
  final ThemeData theme;
  final VoidCallback onTap;

  /// На сколько поднять строчную букву, чтобы её оптический центр совпал с
  /// центром шляпки. `Center` центрует строку шрифта (ascent + descent), а у
  /// Roboto они несимметричны: x-height оказывается на 2 px ниже середины.
  /// Заглавные буквы и цифры уже стоят по центру — их не трогаем.
  static const double _lowerOpticalLift = 2;

  const _CaseGlyph({
    required this.lower,
    required this.upper,
    required this.wide,
    required this.animation,
    this.ink,
    required this.height,
    required this.theme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // Геометрия и отдача ровно как у служебных клавиш: раньше буквы были
    // на 2 px выше шляпок и «отдавали» сильнее, из-за чего ряд читался
    // съехавшим вниз, теперь буква и шляпка наклоняются вместе.
    return PressScale(
      keySurface: Padding(
        padding: _keyCapInset,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              theme.colorScheme.onSurface.withValues(alpha: 0.06),
              theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.30),
            ),
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.10),
            ),
          ),
        ),
      ),
      pressedScale: 0.935,
      keyStretch: true,
      surfaceStretch: .13,
      softTilt: true,
      duration: const Duration(milliseconds: 210),
      releaseDuration: const Duration(milliseconds: 360),
      trackOverlappingPointers: true,
      curve: Curves.easeInOutSine,
      minTapProgress: 0.34,
      maxTiltAngle: 0.11,
      smoothPressOverlay: true,
      pressOverlay: _keyClick(theme.colorScheme.onSurface),
      // Каждый тап клавиши обязан отозваться: общий «страж повтора»
      // (150 мс) на быстром наборе глотал каждое второе нажатие, и шляпка
      // казалась «залипшей». Заодно страховка: если отпускание потерялось,
      // отдача снимается сама.
      repeatGuard: Duration.zero,
      maxPressDuration: const Duration(seconds: 8),
      // Как и у служебных клавиш — символ на касании: тап через
      // `GestureDetector` отменялся, стоило пальцу сдвинуться, и на
      // быстром наборе буквы терялись.
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          Haptics.select();
          unawaited(KeySound.tap());
          onTap();
        },
        child: Padding(
          padding: _keyCapInset,
          // Ширина ОБЯЗАТЕЛЬНО полная: без неё Stack обнимал саму букву
          // (26 px в шляпке 32 px), буква стояла прижатой к левому краю,
          // а правая полоса шляпки вообще не ловила тап — владелец:
          // «съехали влево» и «буква о не нажимается».
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: _fadeInk(
              lower == upper
                  ? Center(child: _glyph(lower))
                  : ClipRect(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          FadeTransition(
                            opacity: ReverseAnimation(animation),
                            child: Transform.translate(
                              key: const ValueKey('ada_letter_optical_lift'),
                              offset: const Offset(0, -_lowerOpticalLift),
                              child: _glyph(lower),
                            ),
                          ),
                          FadeTransition(
                            opacity: animation,
                            child: _glyph(upper),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _fadeInk(Widget child) {
    final fade = ink;
    return fade == null
        ? child
        : FadeTransition(
            opacity: fade,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.86, end: 1).animate(fade),
              child: child,
            ),
          );
  }

  Widget _glyph(String ch) {
    final label = Text(
      ch,
      style: theme.textTheme.titleMedium?.copyWith(
        // Крупнее системного titleMedium: буква занимает половину шляпки и
        // читается с ходу. Было 22 — владелец сказал, что клавиши «скукожились
        // и уменьшились»: вернули крупный размер, на котором он работал раньше.
        fontSize: 26,
        // Тот же вес, что у «пробела» и «стереть»: буквы больше не выглядят
        // тоньше служебных клавиш.
        fontWeight: Weights.semibold,
        letterSpacing: 0.2,
        color: theme.colorScheme.glassText,
      ),
    );
    if (!wide) return TiltLabel(child: label);
    return TiltLabel(
      child: _WideGlyph(
        key: const ValueKey('ada_wide_keyboard_letter'),
        child: label,
      ),
    );
  }
}

/// Reserve the actual painted width inside the cap, not an approximate
/// overhang around a FittedBox (which used to shrink the entire glyph again).
class _WideGlyph extends SingleChildRenderObjectWidget {
  const _WideGlyph({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderWideGlyph();
}

class _RenderWideGlyph extends RenderProxyBox {
  static const _stretch = 1.18;
  static const _edge = 0.6;
  Matrix4 _paintMatrix = Matrix4.identity();

  BoxConstraints _glyphConstraints(BoxConstraints outer) =>
      const BoxConstraints().copyWith(maxHeight: outer.maxHeight);

  double _paintWidth(double naturalWidth, BoxConstraints outer) => math.min(
    naturalWidth * _stretch,
    math.max(0, outer.maxWidth - 2 * _edge),
  );

  Size _fit(Size natural, BoxConstraints outer) =>
      outer.constrain(Size(_paintWidth(natural.width, outer), natural.height));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final glyph = child;
    if (glyph == null) return constraints.smallest;
    return _fit(
      glyph.getDryLayout(_glyphConstraints(constraints)),
      constraints,
    );
  }

  @override
  void performLayout() {
    final glyph = child;
    if (glyph == null) {
      size = constraints.smallest;
      return;
    }
    glyph.layout(_glyphConstraints(constraints), parentUsesSize: true);
    final natural = glyph.size;
    size = _fit(natural, constraints);
    final painted = _paintWidth(natural.width, constraints);
    _paintMatrix = Matrix4.translationValues(
      (size.width - painted) * .5,
      (size.height - natural.height) * .5,
      0,
    )..scaleByDouble(natural.width > 0 ? painted / natural.width : 1, 1, 1, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final glyph = child;
    if (glyph == null || size.isEmpty) return;
    context.pushTransform(
      needsCompositing,
      offset,
      _paintMatrix,
      (context, offset) => context.paintChild(glyph, offset),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_paintMatrix);
}
