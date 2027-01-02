import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import 'tilt_surface.dart';
import '../utils/motion_prefs.dart';
import '../utils/spring_math.dart';
import 'swipe_to_delete.dart' show SwipeToDeleteScope;

/// Small keys and cards need a visible roll even
/// on a horizontal drag while keeping strokes on a single affine plane.
void applyLabelSafeTilt(Matrix4 matrix, double pitch, double yaw) {
  matrix
    ..rotateZ(-0.31 * yaw + 0.14 * pitch)
    ..rotateY(yaw)
    ..rotateX(pitch);
}

/// A small visible roll keeps horizontal gestures legible even on a flat
/// projection. The whole surface shares one affine transform, including text.
void applySurfaceTilt(Matrix4 matrix, double pitch, double yaw) {
  matrix
    ..rotateZ(-0.20 * yaw - 0.06 * pitch)
    ..rotateY(yaw)
    ..rotateX(pitch);
}

/// Smooth radial resistance: unit slope near zero, no hard stop or jump
/// in velocity at the sides or corners.
Offset cushionTilt(Offset raw) {
  final r2 = raw.distanceSquared;
  return raw / math.sqrt(math.sqrt(1 + r2 * r2));
}

/// Orthographic tilt keeps the text on the same plane. Press along the
/// surface normal, then flex the two axes without shearing the baseline.
void applyBubbleTilt(
  Matrix4 matrix,
  double pitch,
  double yaw,
  Offset aim,
  double flex, {
  double roll = .14,
  double pitchRoll = .018,
  double relief = 5,
}) {
  matrix
    ..rotateZ(-roll * yaw - pitchRoll * pitch)
    ..rotateY(yaw)
    ..rotateX(pitch)
    ..setTranslationRaw(
      relief * matrix.entry(0, 2),
      relief * matrix.entry(1, 2),
      0,
    )
    ..scaleByDouble(
      1 + flex * (aim.dx.abs() - .45 * aim.dy.abs()),
      1 + flex * (aim.dy.abs() - .45 * aim.dx.abs()),
      1,
      1,
    );
}

/// A lighter version of the PIN key's directional stretch for larger surfaces.
void applyPressStretch(Matrix4 matrix, Offset direction, double amount) {
  final length = direction.distance;
  if (length == 0 || amount <= 0) return;
  final angle = direction.direction;
  final stretch = amount * math.min(length, 1.0);
  matrix
    ..rotateZ(angle)
    ..scaleByDouble(1 + stretch, 1 - 0.38 * stretch, 1, 1)
    ..rotateZ(-angle);
}

/// Плавная отдача «вдавливания» и тактильного 3D-наклона для карточек и кнопок:
/// при зажатии элемент мягко уменьшается до [pressedScale] и элегантно наклоняется
/// в сторону пальца, а при отпускании так же
/// плавно пружинит в исходное состояние.
///
/// Обёртка не перехватывает тапы: она только слушает нажатие/движение/отпускание
/// пальца (Listener), а само действие остаётся у вложенных виджетов и скролла.
class PressScale extends StatefulWidget {
  final Widget child;
  final double pressedScale;

  /// Сколько длится вдавливание.
  final Duration duration;

  /// Сколько длится возврат. Отдельно от [duration]: «уйти» под палец
  /// хочется быстро и послушно, а вернуться — заметно мягче, иначе отпускание
  /// читается как щелчок. `null` — тот же [duration], как было раньше.
  final Duration? releaseDuration;

  /// Кривая ОТДАЧИ. Нажатие и возврат — разные ощущения: вдавливание
  /// делаем плавным ([curve]), а возврат — пружинисто-быстрым, как у
  /// кнопки «+» и Ады, иначе фон «тает» слишком вяло.
  final Curve? releaseCurve;

  final Curve curve;

  /// Отключённое «вдавливание» (например, когда палец ушёл на перетаскивание
  /// родителя): нажатие не учитывается, элемент мягко возвращается в размер.
  final bool enabled;

  /// Насколько элемент ПРИГЛУШАЕТСЯ под пальцем (0 — не трогаем прозрачность).
  /// Нужно большим карточкам: одно уменьшение на крупной плашке читается
  /// слабо, а лёгкая просадка плотности вместе с ним даёт понятный отклик.
  final double pressedOpacity;

  /// Включён ли тактильный 3D-наклон карточки по направлению касания.
  final bool enableTilt;

  /// Projective tilt for artwork only, never for a surface with labels.
  final bool artworkPerspective;
  /// Project a flat sprite without carrying negative depth into its opacity layer.
  final bool planarSprite;
  final bool elasticEdges;
  final bool liquidCard;
  final Alignment pressAlignment;
  final bool matchTiltTiming;

  /// Use the slower PIN-key tilt.
  final bool softTilt;

  /// A background layer behind a label or icon.
  final Widget? keySurface;

  /// Move only the backing plate, keeping selection anchors in screen space.
  final bool fixedLabel;

  /// Finish the tilt pulse even on a short tap.
  final bool completeTapTilt;

  /// Stretch of a message background when its label stays fixed.
  final double surfaceStretch;
  /// Stretch the key or shortcut background independently of its glyph.
  final bool keyStretch;
  final bool followLabel;

  /// Give a scroll gesture priority over continuing to deform a pressed row.
  final Axis? scrollAxis;
  final Duration pressDelay;
  final FilterQuality samplingQuality;

  /// Только «глубина»: горизонтальная составляющая наклона гасится, и
  /// содержимое не съезжает влево/вправо под пальцем. Нужно широким
  /// текстовым ячейкам (таблетка разделов): там боковой сдвиг читался как
  /// «текст скукоживается влево и возвращается».
  final bool tiltDepthOnly;

  /// Максимальный угол наклона (радианы). По умолчанию 0.16 (~9°) — тилт
  /// остаётся заметным, но больше не «выкручивает» карточку: 0.22 на мелких
  /// ячейках и строках читался как рывок в сторону.
  final double maxTiltAngle;

  /// Подложка отдачи: цвет, который мягко проявляется под содержимым
  /// вместе с нажатием (и сжимается вместе с ним). `null` — подложки нет.
  /// Нужно «текстовым» кнопкам без своей плашки: зажатие читается не
  /// только по уменьшению буквы, но и по мягкому пятну под ней.
  final Color? pressTint;

  /// Плотность подложки в пике нажатия (0..1).
  final double pressTintStrength;

  /// Скругление подложки отдачи.
  final BorderRadius? pressTintRadius;

  /// Свечение ПОВЕРХ содержимого (0..1 прогресс нажатия в аргументе).
  /// Нужно кнопкам со своей сплошной заливкой: подложка [pressTint] лежит
  /// ПОД ней и на красной кнопке не видна — отсвет должен идти поверх,
  /// «изнутри» самой плашки.
  final Widget Function(BuildContext context, double progress)? pressOverlay;

  /// Drive the overlay with its own symmetric fade instead of the scale
  /// curve. Small surfaces such as keyboard caps can then avoid a flash when
  /// a quick tap reverses the compression mid-frame.
  final bool smoothPressOverlay;
  final Duration? overlayDuration;

  /// Reflections follow the damped direction of the tilted surface.
  final Widget Function(double intensity, Offset direction)? reflection;

  /// Страховка от «залипшей» отдачи: если по каким-то причинам pointer-up
  /// до элемента не дошёл (виджет переехал в дереве, жест отобрал родитель),
  /// отдача снимается сама через это время. `null` — без страховки.
  final Duration? maxPressDuration;

  /// Пауза, в течение которой повторный тап НЕ анимируется. По умолчанию
  /// 150 мс — защита от «грязного» двойного свечения. Разделам главного
  /// экрана нужен ноль: каждый их тап обязан снова показать отдачу.
  final Duration repeatGuard;

  /// On very fast taps, complete this fraction of the press before releasing.
  /// Purely visual; actions still run when they receive the pointer.
  final double minTapProgress;

  /// Keep key feedback active until every overlapping contact has lifted.
  /// Does not coalesce the child’s pointer events or affect its hit region.
  final bool trackOverlappingPointers;

  /// A grouped card can let an interactive row own the whole press.
  final bool deferToChildPress;

  /// Nested controls with their own tilt claim only their contact. Pointer
  /// listeners run from the hit child out to its containing surface.
  static void claimContact(BuildContext context, int pointer) {
    context.findAncestorStateOfType<_PressScaleState>()?._claimed.add(pointer);
  }

  const PressScale({
    super.key,
    required this.child,
    this.pressedScale = 0.975,
    this.duration = const Duration(milliseconds: 240),
    this.releaseDuration = const Duration(milliseconds: 360),
    this.releaseCurve,
    this.curve = Curves.easeOutCubic,
    this.enabled = true,
    this.pressedOpacity = 1.0,
    this.enableTilt = true,
    this.artworkPerspective = false,
    this.planarSprite = false,
    this.elasticEdges = true,
    this.liquidCard = false,
    this.pressAlignment = Alignment.center,
    this.matchTiltTiming = false,
    this.softTilt = false,
    this.keySurface,
    this.fixedLabel = false,
    this.completeTapTilt = false,
    this.surfaceStretch = .245,
    this.keyStretch = false,
    this.followLabel = false,
    this.scrollAxis,
    this.pressDelay = Duration.zero,
    this.samplingQuality = FilterQuality.high,
    this.tiltDepthOnly = false,
    this.maxTiltAngle = 0.15,
    this.pressTint,
    this.pressTintStrength = 0.12,
    this.pressTintRadius,
    this.pressOverlay,
    this.reflection,
    this.smoothPressOverlay = false,
    this.overlayDuration,
    this.maxPressDuration,
    this.repeatGuard = const Duration(milliseconds: 150),
    this.minTapProgress = 0,
    this.trackOverlappingPointers = false,
    this.deferToChildPress = false,
  }) : assert(minTapProgress >= 0 && minTapProgress <= 1);

  @override
  State<PressScale> createState() => _PressScaleState();
}

/// Тикеры отдачи не глушатся [TickerMode]: палец уже отпущен, и наклон
/// должен доехать до плоскости своей кривой, даже если в этот момент поверх
/// открывается шторка (профиль выключает TickerMode списку на время выбора
/// статуса). Иначе AnimationController замирает на середине, а после
/// включения TickerMode перескакивает в конец кадром — карточка «выдёргивается».
class _PressTickerProvider implements TickerProvider {
  const _PressTickerProvider();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

class _PressScaleState extends State<PressScale> {
  Duration get _pressTime => widget.liquidCard && widget.duration.inMilliseconds < 560
      ? const Duration(milliseconds: 560) : widget.duration;
  Duration get _releaseTime {
    final duration = widget.releaseDuration ?? widget.duration;
    return widget.liquidCard && duration.inMilliseconds < 780
        ? const Duration(milliseconds: 780) : duration;
  }

  static const TickerProvider _vsync = _PressTickerProvider();
  late final AnimationController _ctrl;
  // Retain subscriptions when a parent list or theme rebuilds the button.
  late final Listenable _pressFrames = Listenable.merge([
    _ctrl,
    _swipeAnim,
    _tiltNotifier,
    _tiltFade,
  ]);
  // The slower tint can run for hundreds of milliseconds after scale and
  // tilt settle. Only surfaces that paint it need to rebuild their matrices.
  // Descendant backgrounds listen independently through PressScaleScope.
  late final Listenable _tintedFrames = Listenable.merge([_pressFrames, _tintAnim]);
  bool get _paintsTint => widget.pressTint != null ||
      widget.reflection != null ||
      (widget.pressOverlay != null && widget.smoothPressOverlay);

  late final CurvedAnimation _pressAnim;

  /// Отдельный канал ПОДЛОЖКИ отдачи: фон под пальцем живёт своей, более
  /// медленной и симметричной кривой, чем вдавливание. Раньше подложка шла
  /// той же кривой, что и масштаб (у каждой карточки своя длительность,
  /// местами 160 мс), и вспыхивала/пропадала резче, чем читается «мягко».
  late final AnimationController _tintCtrl;

  /// Сглаженная подложка: мягкий вход и мягкий выход (easeInOutSine —
  /// нулевая скорость на обоих концах, без «толчка» на первом кадре).
  late final Animation<double> _tintAnim;

  /// Гашение отдачи, пока строку смахивают на удаление: 1 — обычный вид,
  /// 0 — отдача полностью снята. Раньше значение «сваливалось» в 0 одним
  /// кадром, и карточка под пальцем дёргалась обратно в полный размер.
  late final AnimationController _swipeCtrl;

  /// Сглаженная кривая свайпа. При гашении — easeInOut (мягкий вход и
  /// выход), при возврате — easeOut: карточка «выдыхается» в исходный
  /// размер без рывка на последнем кадре.
  late final Animation<double> _swipeAnim;

  /// Предыдущее состояние свайпа — дёргаем [_swipeCtrl] только на смене,
  /// а не каждый кадр.
  bool _swiping = false;

  /// Плавное снятие наклона при уходе в свайп. Раньше наклон обнулялся
  /// одним кадром: карточка из положения наклона «щёлкала» в плоскость и
  /// обратно. Теперь сила наклона гаснет и возвращается кривой, а сами
  /// углы обнуляются уже при нулевой силе — скачка не видно.
  late final AnimationController _tiltFade;

  /// Кривая гашения наклона: вход мягкий, выход — «выдох», без рывка на
  /// последнем кадре.
  late final Animation<double> _tiltFadeAnim;

  Offset _tilt = Offset.zero;

  /// Куда наклон едет прямо сейчас (см. [_updateTilt]) и тикер, который
  /// ведёт [_tilt] к цели. Раньше сглаживание шло «одним шагом на каждое
  /// событие пальца»: при неровном потоке move-событий (а он неровный —
  /// 30–120 Гц плюс паузы) карточка шла рывками. Тикер считает по кадрам,
  /// а не по событиям, поэтому движение ровное на любом железе.
  Alignment _touchOrigin = Alignment.center;
  double _touchWidth = 300;
  Offset _tiltTarget = Offset.zero;
  late final Ticker _tiltTicker;
  Duration _lastTiltTick = Duration.zero;

  /// Скорость наклона: тикер ведёт угол к цели пружиной, а не «долей за
  /// кадр». Без скорости движение начиналось скачком (первый кадр сразу
  /// давал 12% пути) и останавливалось кадром — отсюда читались рывки
  /// в начале и в конце каждого движения пальца.
  Offset _tiltVelocity = Offset.zero;

  /// Глубина перспективы для матрицы наклона (см. [_updateTilt], build).
  /// Без неё поворот вокруг оси — это просто сжатие по одной стороне:
  /// карточка «плющилась», а не разворачивалась в объём, и наклон читался
  /// как кривой рендер. Считается от размера, чтобы доля перспективы была
  /// одинаковой и у карточки, и у квадрата 80 px.
  double _perspectiveEntry = 0.0015;

  final ValueNotifier<Offset> _tiltNotifier = ValueNotifier<Offset>(
    Offset.zero,
  );

  /// Страховка от залипшей отдачи (см. [PressScale.maxPressDuration]).
  Timer? _stuckGuard;

  /// Момент последнего отпускания. Быстрые повторные тапы (чаще 150 мс)
  /// не запускают новую волну отдачи: иначе подложка вспыхивала несколько
  /// раз подряд и читалась как «грязь» под пальцем.
  DateTime? _lastReleaseAt;

  /// Лежит ли палец на элементе прямо сейчас. По нему отдача «самолечится»:
  /// если по какой-то причине нажатие осталось висеть без пальца, первый
  /// же кадр перестройки мягко его снимет.
  bool _pointerDown = false;
  final _claimed = <int>{};
  final Set<int> _keyPointers = <int>{};

  /// Самолечение уже запланировано (чтобы не плодить post-frame колбэки).
  bool _selfHealScheduled = false;

  /// Где палец коснулся элемента и ушёл ли он в перетаскивание/прокрутку.
  /// Наклон живёт только у настоящего нажатия: если палец поехал, карточка
  /// не должна кривиться вслед за прокруткой — иначе наклон «залипает».
  Offset? _downPos;
  bool _dragged = false;

  /// Палец считается ушедшим в жест после этого сдвига (логические пиксели).
  /// 36 px: при 26 px наклон гас от обычного «уплывания» пальца при
  /// нажатии, и карточка резко выпрямлялась посреди касания.
  static const double _dragSlop = 36.0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: _vsync, duration: _pressTime);
    // CurvedAnimation keeps the current curve when a quick release
    // reverses a press halfway through. Switching curves at that point
    // changes the scale in one frame, even when the finger has not moved.
    _pressAnim = CurvedAnimation(
      parent: _ctrl,
      curve: widget.liquidCard ? Curves.easeInOutSine : widget.curve,
      reverseCurve: widget.liquidCard ? Curves.easeInOutSine : widget.releaseCurve,
    );
    _tintCtrl = AnimationController(
      vsync: _vsync,
      // Вход 420 мс, выход 760 мс: фон набегает ещё медленнее и дольше
      // растворяется. 300/560 всё ещё читались как «вспышка под пальцем»,
      // особенно на длинном зажатии карточки.
      duration: widget.overlayDuration ?? (widget.liquidCard ? const Duration(milliseconds: 590) : widget.smoothPressOverlay
          ? _pressTime
          : const Duration(milliseconds: 420)),
      reverseDuration: widget.overlayDuration ?? (widget.liquidCard ? const Duration(milliseconds: 810) : widget.smoothPressOverlay
          ? _releaseTime
          : const Duration(milliseconds: 760)),
    );
    _tintAnim = CurvedAnimation(
      parent: _tintCtrl,
      // Long overlays already ease their own opacity. Composing two
      // curves makes most of the colour change happen at the midpoint.
      curve: widget.overlayDuration == null ? Curves.easeInOutSine : Curves.linear,
      reverseCurve: widget.overlayDuration == null ? Curves.easeInOutSine : Curves.linear,
    );
    _swipeCtrl = AnimationController(
      vsync: _vsync,
      value: 1.0,
      duration: Duration(milliseconds: widget.liquidCard ? 440 : 280),
    );
    _swipeAnim = CurvedAnimation(
      parent: _swipeCtrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    _tiltTicker = _vsync.createTicker(_onTiltTick);
    _tiltFade =
        AnimationController(
          vsync: _vsync,
          duration: widget.matchTiltTiming || widget.liquidCard ? _pressTime : Duration(milliseconds: widget.softTilt ? 215 : 175),
          reverseDuration:
              widget.matchTiltTiming || widget.liquidCard || (widget.artworkPerspective && widget.reflection != null)
              ? _releaseTime
              : Duration(milliseconds: widget.softTilt ? 440 : 350),
        )..addStatusListener((status) {
          if (status != AnimationStatus.dismissed) return;
          // Наклон уже невидим (сила 0) — можно обнулить углы без рывка.
          _tilt = Offset.zero;
          _tiltVelocity = Offset.zero;
          _tiltNotifier.value = Offset.zero;
        });
    // Вход — easeInOut, а НЕ easeOut: у easeOut уже первый кадр отдаёт
    // треть пути, и карточка «прыгала» в наклон, вместо того чтобы в него
    // въезжать. Выход — та же симметричная кривая: угол плавно истаивает.
    _tiltFadeAnim = CurvedAnimation(
      parent: _tiltFade,
      curve: Curves.easeInOutSine,
    );
  }

  @override
  void didUpdateWidget(covariant PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    _pressAnim
      ..curve = widget.liquidCard ? Curves.easeInOutSine : widget.curve
      ..reverseCurve = widget.liquidCard ? Curves.easeInOutSine : widget.releaseCurve;
    if (!widget.enabled) {
      _keyPointers.clear();
      // Жест забрал палец (прокрутка, перетаскивание таблетки разделов):
      // отдачу и наклон снимаем сразу. Раньше здесь оставались следы
      // нажатия — и при удержании таблетки её красноватый фон иногда
      // оставался «нажатым» насовсем, потому что следующий `_down` уже
      // не приходил.
      _stuckGuard?.cancel();
      _pointerDown = false;
      _downPos = null;
      _dragged = false;
      _stopTiltFollow();
      _tiltFade.reverse();
      _releaseFeedback();
    }
  }

  /// Отпускание отдачи: гасим оба канала — и вдавливание, и подложку.
  ///
  /// Проверять только `value > 0` НЕЛЬЗЯ. У контроллера, которому только что
  /// вызвали `forward()`, значение ещё ноль до первого тика, и такая проверка
  /// пропускала `reverse()` — а набиравший ход прямой ход спокойно доезжал до
  /// единицы. Подложка оставалась залитой насовсем: анимаций больше нет,
  /// `_pointerDown` уже false, страховочный таймер снят. Именно так красная
  /// плашка таблетки разделов «зависала» при тапе во время доводки карусели.
  /// Поэтому спрашиваем `isAnimating` тоже.
  void _releaseFeedback() {
    if (_ctrl.value > 0 || _ctrl.isAnimating) {
      _ctrl.duration = _releaseTime;
      _ctrl.reverse();
    }
    if (_tintCtrl.value > 0 || _tintCtrl.isAnimating) _tintCtrl.reverse();
  }

  @override
  void dispose() {
    _clearDeferred();
    _tiltTicker.dispose();
    _stuckGuard?.cancel();
    _tiltNotifier.dispose();
    _tiltFade.dispose();
    _swipeCtrl.dispose();
    _tintCtrl.dispose();
    _pressAnim.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _updateTilt(Offset pos, {bool smooth = false}) {
    // «Оптимизация» наклон НЕ выключает: это отклик на палец, а не фоновая
    // анимация, и живёт он только пока палец на элементе. Уважаем лишь
    // системное «убрать анимации».
    if (!widget.enableTilt || MotionPrefs.shouldReduceMotion) {
      return;
    }
    final size = context.size;
    if (size == null || size.width <= 0 || size.height <= 0) return;
    // Тактильный 3D-наклон работает для всех карточек, плашек и кнопок.
    // Порог — только для настоящих микро-иконок: у короткой реплики чата
    // высота легко меньше 20px, и раньше она оставалась совсем без отклика.
    if (size.width < 12 || size.height < 12) return;
    // Перспектива в долях размера: край, ушедший к зрителю, крупнеет на
    // ~4% при полном наклоне — этого хватает, чтобы объём читался, и не
    // хватает, чтобы фон «выезжал» за плашку и текст по краям «поплыл».
    // Одна и та же доля на любой размер: карточка и квадрат 80 px
    // разворачиваются одинаково, без раздувания угла у мелких.
    if (widget.artworkPerspective) {
      final maxSide = math.max(size.width, size.height);
      _perspectiveEntry = (0.35 / maxSide).clamp(0.0006, 0.0035);
    }
    final rawNx = (pos.dx / size.width - 0.5) * 2.0;
    final rawNy = (pos.dy / size.height - 0.5) * 2.0;
    // Плюс «потяг» за пальцем от точки нажатия: кнопка отзывается наклоном
    // и когда палец лежит ровно по центру, а не только по краям.
    final start = _downPos;
    final dragNx = start == null ? 0.0 : (pos.dx - start.dx) / size.width * 2.0;
    final dragNy = start == null
        ? 0.0
        : (pos.dy - start.dy) / size.height * 2.0;
    final raw = Offset(rawNx * .92 + dragNx * .34, rawNy * .92 + dragNy * .34);
    // Fade the centre press continuously. Normalizing tiny displacements
    // to a minimum angle made the surface flip when crossing the centre.
    final bias = .52 * math.exp(-5 * raw.distanceSquared);
    final target = cushionTilt(raw - Offset(0, bias));
    // A held fingertip often reports alternating subpixel positions. Ignore
    // jitter relative to the last accepted target, so slow drags accumulate.
    final delta = target - _tiltTarget;
    final travel = delta.distance;
    if (smooth && travel <= .012) return;
    // Keep just the noise radius behind the finger. Crossing the threshold
    // starts with zero displacement instead of stepping by the full radius.
    _tiltTarget = smooth ? target - delta * (.012 / travel) : target;
    if (!smooth) {
      _tiltTicker.stop();
      _tiltVelocity = Offset.zero;
      _tilt = target;
      _tiltNotifier.value = _tilt;
      return;
    }
    if (!_tiltTicker.isActive) {
      _lastTiltTick = Duration.zero;
      _tiltTicker.start();
    }
  }

  /// Останавливает догон пальца, не оставляя скорость «в воздухе»: иначе
  /// следующее движение (или новое касание) начиналось бы с рывка,
  /// унаследованного от прошлого нажатия.
  void _stopTiltFollow() {
    _tiltTicker.stop();
    _tiltVelocity = Offset.zero;
  }

  /// Кадровое сглаживание наклона: доля перехода считается от времени кадра,
  /// а не от «одного события пальца», — поэтому движение одинаково ровное
  /// и на 60, и на 120 Гц, и не замирает на полпути, если палец остановился.
  void _onTiltTick(Duration elapsed) {
    final dt = ((elapsed - _lastTiltTick).inMicroseconds / 1e6).clamp(
      0.0,
      0.05,
    );
    _lastTiltTick = elapsed;
    // Одна критически задемпфированная пружина, без промежуточного фильтра:
    // двойное сглаживание (фильтр + пружина) давало заметное отставание —
    // карточка «жевала» движение пальца и казалась вязкой. Критическое
    // демпфирование само по себе не пропускает дребезг в матрицу: у него
    // нет перелёта, а скорость гасит мелкие рывки событий.
    // 18 вместо 26: на быстрой пружине наклон «дёргался» вслед за каждым
    // событием пальца. Критическое демпфирование без перелёта даёт мягкий
    // въезд и такой же мягкий останов — это и читается «приятно».
    final omega = widget.liquidCard || widget.followLabel ? 10.5 : 18.0; // 1/с; 2 / 18 ≈ 110 мс до цели
    final diff = _tiltTarget - _tilt;
    final sx = criticallyDampedStep(
      value: _tilt.dx,
      velocity: _tiltVelocity.dx,
      target: _tiltTarget.dx,
      omega: omega,
      dt: dt,
    );
    final sy = criticallyDampedStep(
      value: _tilt.dy,
      velocity: _tiltVelocity.dy,
      target: _tiltTarget.dy,
      omega: omega,
      dt: dt,
    );
    _tilt = Offset(sx.value, sy.value);
    _tiltVelocity = Offset(sx.velocity, sy.velocity);
    // Пружина ушла в покой — тикер можно гасить, но только когда и скорость,
    // и смещение к цели практически нулевые: иначе остановка читалась бы
    // отдельным кадром.
    if (diff.distance < 0.0015 && _tiltVelocity.distance < 0.02) {
      _tilt = _tiltTarget;
      _tiltVelocity = Offset.zero;
      _tiltTicker.stop();
    }
    _tiltNotifier.value = _tilt;
  }

  // Проверка `mounted` обязательна: при быстром смахивании элемент успевает
  // размонтироваться до pointer-up, и `reverse()` на уничтоженном
  // контроллере ронял диспетчер жестов (флин в пикере это ловил).
  Timer? _delay;
  PointerDownEvent? _deferred;
  void _clearDeferred() {
    _delay?.cancel();
    _delay = null;
    _deferred = null;
  }

  void _down(PointerDownEvent e) {
    if (widget.pressDelay == Duration.zero) return _beginPress(e);
    _clearDeferred();
    _deferred = e;
    _delay = Timer(widget.pressDelay, () {
      _clearDeferred();
      _beginPress(e);
    });
  }

  void _beginPress(PointerDownEvent e) {
    if (_claimed.contains(e.pointer)) return;
    if (!mounted || !widget.enabled) return;
    if (SwipeToDeleteScope.of(context)) return;
    context.getInheritedWidgetOfExactType<PressScaleScope>()?.onChildDown?.call(
      e.pointer,
    );
    if (widget.trackOverlappingPointers) _keyPointers.add(e.pointer);
    final released = _lastReleaseAt;
    if (released != null &&
        widget.repeatGuard > Duration.zero &&
        DateTime.now().difference(released) < widget.repeatGuard) {
      return;
    }
    if (_swipeCtrl.value < 1.0 || _swipeCtrl.isAnimating) _swipeCtrl.forward();
    _downPos = e.localPosition;
    if (widget.liquidCard) {
      final size = context.size;
      if (size != null && !size.isEmpty) {
        _touchWidth = size.width;
        _touchOrigin = Alignment(
          (2 * e.localPosition.dx / size.width - 1).clamp(-1.0, 1.0),
          (2 * e.localPosition.dy / size.height - 1).clamp(-1.0, 1.0),
        );
      }
    }
    _dragged = false;
    _pointerDown = true;
    // Наклон включается своим каналом — и гаснет он тоже плавно.
    if (widget.enableTilt) _tiltFade.forward();
    // Первое касание: угол можно поставить сразу — вход всё равно ведёт
    // кривая _tiltFade (0 → 1), поэтому рывка нет. Если же
    // элемент ещё гасит прошлый наклон, ведём новую цель тикером: иначе
    // направление перескочило бы кадром на уже видимом угле.
    _updateTilt(e.localPosition, smooth: _tiltFade.value > 0.01);
    // Длительность переключаем ДО старта: контроллер живёт один, и без этого
    // после первого же нажатия он запомнил бы длину отпускания.
    _ctrl.duration = _pressTime;
    _ctrl.forward();
    _tintCtrl.forward();
    _armStuckGuard();
  }

  /// Если pointer-up потерялся, снимаем отдачу сами — иначе подложка
  /// раздела остаётся «нажатой» навсегда.
  void _armStuckGuard() {
    _stuckGuard?.cancel();
    final limit = widget.maxPressDuration;
    if (limit == null) return;
    _stuckGuard = Timer(limit, () {
      // Снимаем отдачу независимо от прогресса: у только что нажатой
      // карточки `_ctrl.value` ещё ноль, а подложка уже набирает ход.
      if (!mounted) return;
      _pointerDown = false;
      _keyPointers.clear();
      _stopTiltFollow();
      _tiltFade.reverse();
      _releaseFeedback();
    });
  }

  void _move(PointerMoveEvent e) {
    final pending = _deferred;
    if (pending != null && pending.pointer == e.pointer) {
      if ((pending.position - e.position).distance > 8) _clearDeferred();
      return;
    }
    if (_claimed.contains(e.pointer)) return;
    if (!mounted || !widget.enabled || !_pointerDown) return;
    // Палец поехал — это прокрутка или перетаскивание, а не нажатие:
    // гасим наклон и больше не ведём его, иначе карточка «заедает»
    // в кривом положении до конца движения и дёргает ленту.
    final start = _downPos;
    if (!widget.liquidCard && widget.scrollAxis != null && !_dragged && start != null) {
      final distance = e.localPosition - start;
      final along = widget.scrollAxis == Axis.horizontal
          ? distance.dx
          : distance.dy;
      if (along.abs() > 10) {
        _dragged = true;
        _stopTiltFollow();
        _tiltFade.reverse();
        _releaseFeedback();
      }
    }
    if (widget.liquidCard && !_dragged && start != null &&
        (e.localPosition - start).distance > _dragSlop &&
        Scrollable.maybeOf(context)?.position.isScrollingNotifier.value == true) {
      _dragged = true;
      _stopTiltFollow();
      _tiltFade.reverse();
      _releaseFeedback();
    }
    if (!widget.liquidCard && widget.keySurface == null && !_dragged && start != null) {
      if ((e.localPosition - start).distance > _dragSlop) {
        _dragged = true;
        _stopTiltFollow();
        _tiltFade.reverse();
      }
    }
    if (_dragged) return;
    if (SwipeToDeleteScope.of(context)) {
      // Смахивание забирает палец у кнопки: отдачу больше не ведём.
      // Нажатие здесь НЕ обнуляем: гасит один канал — [_swipeCtrl]
      // (280 мс, easeInOutCubic), а видимая отдача считается как
      // `нажатие × _swipeAnim`. Раньше значение контроллера сбрасывалось
      // кадром, и фон карточки под пальцем пропадал мгновенно — владелец
      // видел «резко погасший фон» при свайпе и при доводе удаления.
      return;
    }
    _updateTilt(e.localPosition, smooth: true);
    // НЕ вызываем setState: _tiltNotifier обновляет только Transform в AnimatedBuilder,
    // без инвалидации и пересборки дерева виджетов карточки на каждый пиксель движения!
  }

  bool _releasedLastPointer(PointerEvent e) {
    if (!widget.trackOverlappingPointers) return true;
    return _keyPointers.remove(e.pointer) && _keyPointers.isEmpty;
  }

  void _up(PointerUpEvent e) {
    final pending = _deferred;
    if (pending != null && pending.pointer == e.pointer) {
      _clearDeferred();
      _beginPress(pending);
    }
    if (widget.pressDelay != Duration.zero && !_pointerDown) return;
    if (_claimed.remove(e.pointer)) return;
    if (!_releasedLastPointer(e)) return;
    final completePulse =
        mounted &&
        widget.minTapProgress > 0 &&
        _pointerDown &&
        !_dragged &&
        _ctrl.value < widget.minTapProgress &&
        !MotionPrefs.shouldReduceMotion &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    _stuckGuard?.cancel();
    _lastReleaseAt = DateTime.now();
    _downPos = null;
    _dragged = false;
    _pointerDown = false;
    if (!mounted) return;
    // Догон пальца останавливаем на том угле, который виден сейчас.
    // Раньше тикер продолжал ехать к цели уже после отпускания, а показ
    // брал замороженный снимок — и в момент смены источника (конец
    // вдавливания) карточка перескакивала на другой угол.
    _stopTiltFollow();
    // Наклон гаснет СВОИМ каналом и ВСЕГДА, независимо от прогресса
    // вдавливания: раньше при отпускании до первого кадра анимации
    // (`_ctrl.value` ещё 0) наклон оставался висеть на карточке навсегда.
    // A quick tap can end before the first tilt frame. Keep the glass
    // moving until its minimum press pulse actually reaches the screen.
    if (!completePulse || !widget.completeTapTilt) _tiltFade.reverse();
    // Give a same-frame key tap a small pulse instead of reversing at
    // zero. The ticker future is cancelled by a newer press or cancellation.
    if (completePulse) {
      final progress = widget.minTapProgress;
      final duration = Duration(
        microseconds:
            (_pressTime.inMicroseconds * (progress - _ctrl.value)).round(),
      );
      unawaited(
        _ctrl.animateTo(progress, duration: duration).then((_) {
          if (mounted && !_pointerDown) {
            if (widget.completeTapTilt) _tiltFade.reverse();
            _releaseFeedback();
          }
        }),
      );
    } else {
      _releaseFeedback();
    }
  }

  void _cancel(PointerCancelEvent e) {
    if (_deferred?.pointer == e.pointer) _clearDeferred();
    if (widget.pressDelay != Duration.zero && !_pointerDown) return;
    if (_claimed.remove(e.pointer)) return;
    if (!_releasedLastPointer(e)) return;
    _stuckGuard?.cancel();
    _lastReleaseAt = DateTime.now();
    _downPos = null;
    _dragged = false;
    _pointerDown = false;
    if (!mounted) return;
    _stopTiltFollow();
    _tiltFade.reverse();
    _releaseFeedback();
  }

  @override
  Widget build(BuildContext context) {
    final swipe = context
        .dependOnInheritedWidgetOfExactType<SwipeToDeleteScope>();
    final isSwiping = swipe?.isSwiping ?? false;
    // Свайп начинается и заканчивается — гасим отдачу плавно, а не кадром.
    if (isSwiping != _swiping) {
      _swiping = isSwiping;
      if (isSwiping) {
        // Только безопасные для build действия: контроллер нажатия
        // сбрасывает сам обработчик движения (см. [_move]) — здесь
        // трогать его value нельзя, это уведомило бы слушателей посреди
        // сборки дерева.
        // Наклон не обнуляем кадром — его гасит кривая.
        _tiltFade.reverse();
        // Рампу тона ЗАМОРАЖИВАЕМ на текущем значении: иначе она ещё
        // ~300 мс продолжала набираться под свайпом, и произведение
        // «рампа × гашение» сначала росло — владелец видел, что фон под
        // пальцем не гаснет, а вспыхивает сильнее. `stop()` не уведомляет
        // слушателей, поэтому в build он безопасен.
        if (_tintCtrl.isAnimating) _tintCtrl.stop();
        _swipeCtrl.reverse();
      } else {
        // A short swipe can end while the press is still visible. Finish
        // fading it instead of zeroing the controller during build.
        if (!_pointerDown) {
          _tiltFade.reverse();
          _ctrl.duration = _releaseTime;
          _ctrl.reverse();
          _tintCtrl.reverse();
        } else if (_ctrl.value > 0) {
          if (widget.enableTilt) _tiltFade.forward();
          // Свайп отменили, палец всё ещё на карточке — рампа тона
          // продолжается с того значения, на котором её заморозили.
          // Стартуем после кадра: `forward()` синхронно оповещает
          // слушателей статуса, а мы внутри build.
          if (_pointerDown && _tintCtrl.value < 1) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_pointerDown || _swiping) return;
              if (_tintCtrl.status == AnimationStatus.dismissed ||
                  _tintCtrl.isAnimating) {
                return;
              }
              _tintCtrl.forward();
            });
          }
        }
        if (_pointerDown || (_ctrl.isDismissed && _tintCtrl.isDismissed)) _swipeCtrl.forward();
      }
    }
    // Самолечение залипшей отдачи: палец уже не на элементе, но вдавливание
    // держится на полном значении — значит pointer-up где-то потерялся
    // (перекрытие, уход приложения в фон). Снимаем его после кадра сборки:
    // уведомлять слушателей контроллера посреди build нельзя.
    if (!_pointerDown &&
        _ctrl.value > 0 &&
        _ctrl.status == AnimationStatus.completed &&
        !_selfHealScheduled) {
      _selfHealScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _selfHealScheduled = false;
        if (!mounted || _pointerDown) return;
        if (_ctrl.status != AnimationStatus.completed) return;
        _stopTiltFollow();
        _tiltFade.reverse();
        _ctrl.duration = _releaseTime;
        _ctrl.reverse();
        _tintCtrl.reverse();
      });
    }

    // Содержимое (вдавливание, подложка, свечение) и наклон живут в одном
    // слое: наклон — внутренний Transform, вдавливание — внешний. Порядок
    // важен: внешним должен остаться масштаб нажатия, иначе матрица наклона
    // перекрывает его и кнопка «не сжимается» для тестов и для глаз.
    final pressed = AnimatedBuilder(
      animation: _paintsTint ? _tintedFrames : _pressFrames,
      builder: (context, child) {
        final v = _pressAnim.value * _swipeAnim.value;
        final s = 1.0 + (widget.pressedScale - 1.0) * v * (widget.liquidCard ? 1.05 : 1);
        // Подложка — своим каналом (см. [_tintCtrl]) и тоже гаснет вместе
        // со свайпом: у всех карточек она проявляется и растворяется
        // одинаково мягко, независимо от их скорости вдавливания.
        final tintV = _tintAnim.value * _swipeAnim.value;

        // Подложка отдачи живёт ВНУТРИ Transform: она проявляется и
        // сжимается вместе с содержимым, без резкого появления фона.
        Widget content = child!;
        final tint = widget.pressTint;
        if (tint != null) {
          content = DecoratedBox(
            decoration: BoxDecoration(
              color: tint.withValues(
                alpha: (widget.pressTintStrength * tintV).clamp(0.0, 1.0),
              ),
              borderRadius: widget.pressTintRadius,
            ),
            child: content,
          );
        }

        final surface = widget.keySurface;
        final fixed = widget.fixedLabel && surface != null;
        if (surface != null) {
          final glass = Matrix4.identity();
          if (v > 0 &&
              !MotionPrefs.shouldReduceMotion &&
              !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
            if (fixed) {
              // A centred hold also expands the backing plate. Keep the
              // paragraph and selection handles outside its transform.
              final direction = _tiltNotifier.value;
              final amount = widget.surfaceStretch * v;
              // Pull toward the contact without cancelling the depression.
              final pull = 1 + .15 * math.sin(math.pi * v);
              glass.setTranslationRaw(direction.dx * 3.8 * v, direction.dy * 2.8 * v, 0);
              applyPressStretch(glass, direction, amount * .38 * pull);
            } else if (widget.liquidCard && widget.elasticEdges) {
              // Stretch only the message plate. The shared transform still
              // carries the text, without shearing distances between glyphs.
              final point = _tiltNotifier.value;
              final corner = (point.dx * point.dy).abs().clamp(0.0, 1.0);
              final weight = corner * corner * (3 - 2 * corner);
              // Keep the extension in logical pixels bounded on wide bubbles.
              final extra = math.min(.056, 13 / math.max(1.0, _touchWidth));
              applyPressStretch(glass, point, (.026 + extra * weight) * v);
            } else if (widget.keyStretch) {
              // A centre press bulges along the horizontal axis too.
              final bulge = v * (.52 + .16 * math.sin(math.pi * v)) * widget.surfaceStretch;
              glass.scaleByDouble(1 + bulge * .48, 1 - bulge * .19, 1, 1);
              applyPressStretch(glass, _tiltNotifier.value, bulge * .65);
            }
          }
          final plate = Transform(
            key: const ValueKey('key_glass'),
            transform: glass,
            alignment: Alignment.center,
            child: Stack(
              fit: StackFit.expand,
              children: [
                surface,
                if (widget.keyStretch && widget.reflection != null)
                  widget.reflection!(tintV, _tiltNotifier.value),
                if (widget.pressOverlay != null)
                  widget.pressOverlay!(
                    context,
                    widget.smoothPressOverlay ? tintV : v,
                  ),
              ],
            ),
          );
          content = fixed
              ? plate
              : Stack(
                  fit: StackFit.passthrough,
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(child: IgnorePointer(child: plate)),
                    content,
                  ],
                );
        } else if (widget.pressOverlay != null) {
          // passthrough, а НЕ loose: Stack по умолчанию даёт детям СВОБОДНЫЕ
          // ограничения, и любой ребёнок, который сам не тянется на всю
          // ширину (шляпка клавиши, плитка звука), сжимался до текста и
          // прилипал влево — «клавиши съехали влево и не под фон».
          content = Stack(
            fit: StackFit.passthrough,
            children: [
              content,
              Positioned.fill(
                child: IgnorePointer(
                  child: widget.pressOverlay!(
                    context,
                    widget.smoothPressOverlay ? tintV : v,
                  ),
                ),
              ),
            ],
          );
        }

        // Дерево НЕ меняет форму между кадрами. Раньше в покое
        // возвращался голый child, а при нажатии — child в Transform:
        // Flutter пересоздавал поддерево вместе с распознавателями
        // жестов, и нажатие, начатое до первого кадра анимации, терялось
        // (кнопка «не нажималась с первого раза»). В покое единичная
        // матрица и Opacity 1.0 не создают лишних слоёв.
        // Текущий угол один и тот же до, во время и после отпускания:
        // его гасит только _tiltFade. Отдельный «снимок» на возврате давал
        // скачок в кадре, где вдавливание переключалось с прямого хода на
        // обратный.
        final currentTilt = _tiltNotifier.value;
        final tiltFade = _tiltFadeAnim.value;
        final reflection = widget.reflection;
        if (reflection != null && !(widget.keyStretch && surface != null)) {
          content = Stack(
            fit: StackFit.passthrough,
            children: [
              content,
              Positioned.fill(
                child: IgnorePointer(
                  child: reflection(
                    tintV,
                    widget.artworkPerspective
                        ? currentTilt * tiltFade
                        : currentTilt,
                  ),
                ),
              ),
            ],
          );
        }
        // «Оптимизация» наклон больше не выключает: это отклик на палец,
        // а не декоративный цикл. Дорогой перспективный слой поднимается
        // только пока палец на элементе.
        final tiltActive =
            widget.enableTilt &&
            !MotionPrefs.shouldReduceMotion &&
            !(MediaQuery.maybeDisableAnimationsOf(context) ?? false) &&
            tiltFade > 0.001 &&
            currentTilt != Offset.zero;
        late final Matrix4 tiltMatrix;
        if (tiltActive) {
          tiltMatrix = Matrix4.identity();
          // Угол зависит ТОЛЬКО от силы наклона (tiltFade), а не от прогресса
          // нажатия: свайп гасит нажатие мгновенно, но наклон уходит плавно.
          final angle = widget.maxTiltAngle * tiltFade * (widget.liquidCard ? .65 : 1);
          final tiltX = -currentTilt.dy * angle;
          final tiltY = widget.tiltDepthOnly ? 0.0 : currentTilt.dx * angle;
          if (surface != null) {
            applyLabelSafeTilt(tiltMatrix, tiltX, tiltY);
          } else if (widget.artworkPerspective) {
            tiltMatrix
              ..setEntry(3, 2, _perspectiveEntry)
              ..rotateX(tiltX)
              ..rotateY(tiltY);
            if (widget.planarSprite) {
              // Preserve the exact homography on z=0, including perspective.
              tiltMatrix
                ..setEntry(0, 2, 0)
                ..setEntry(1, 2, 0)
                ..setEntry(2, 0, 0)
                ..setEntry(2, 1, 0)
                ..setEntry(2, 2, 1)
                ..setEntry(3, 2, 0);
            }
          } else {
            final limit = widget.softTilt ? .18 : .155;
            final yaw = widget.tiltDepthOnly
                ? 0.0
                : currentTilt.dx *
                      math.min(limit, widget.maxTiltAngle) * (widget.liquidCard ? .85 : 1) *
                      tiltFade;
            applyBubbleTilt(
              tiltMatrix,
              tiltX,
              yaw,
              currentTilt,
              // A label shares the rigid face. Directional stretching moved
              // glyphs relative to one another as the finger changed axes.
              0,
              // Keep the centre press visible without cancelling yaw on
              // diagonal drags. Blend continuously as horizontal travel grows.
              pitchRoll:
                  .018 + .057 * math.exp(-40 * currentTilt.dx * currentTilt.dx),
              roll: widget.softTilt ? .17 : .115,
              relief: widget.softTilt ? 4 : 3,
            );
          }
        }

        // Один Transform на всё: вдавливание и наклон в одной матрице.
        // Отдельные вложенные Transform-слои давали «двойную» структуру —
        // наклон снаружи перекрывал масштаб нажатия, и кнопка визуально
        // переставала сжиматься. Общая матрица решает оба движения разом:
        // сначала масштаб, затем перспектива и поворот.
        final matrix = Matrix4.identity();
        // Sink the touched corner further into the surface, retaining a
        // rigid face and the same text sampling throughout the press.
        final corner = tiltActive && !widget.tiltDepthOnly && !widget.artworkPerspective
            ? (currentTilt.dx * currentTilt.dy).abs() * tiltFade
            : 0.0;
        final depth = (1 - s).clamp(0.0, .085) * corner * .32;
        if (depth > 0) {
          matrix.setTranslationRaw(-currentTilt.dx * depth * 65, -currentTilt.dy * depth * 48, 0);
        }
        if (s != 1 || depth != 0) {
          matrix.scaleByDouble(s - depth, s - depth, 1.0, 1.0);
        }
        if (tiltActive && widget.liquidCard && widget.elasticEdges && !fixed && !widget.tiltDepthOnly &&
            !widget.artworkPerspective && s < 1) {
          // Give straight edges a smaller pull than the corners. The
          // spring-filtered contact point keeps the stretch continuous.
          final swell = 1 + .20 * math.sin(math.pi * v);
          final edge = ((1 - s) * .38 + .043 * v).clamp(0.0, .067);
          // Let displacement carry most of the pull. A large anisotropic
          // scale squeezed paragraphs and strokes along the opposite axis.
          final pull = (edge + depth * .35) * swell * tiltFade;
          matrix.translateByDouble(currentTilt.dx * pull * 96,
              currentTilt.dy * pull * 72, 0, 1);
          // A centre press sinks first. Pull increases progressively as
          // the finger approaches the rim, leaving a clear centre depression.
          final reach = currentTilt.distance.clamp(0.0, 1.0);
          final edgeWeight = reach * reach * (3 - 2 * reach);
          if (surface == null) {
            applyPressStretch(matrix, currentTilt, pull * (.10 + .62 * edgeWeight));
          }
        }
        if (tiltActive) {
          matrix.multiply(tiltMatrix);
        }
        if (widget.keyStretch && widget.trackOverlappingPointers && !widget.followLabel && !MotionPrefs.shouldReduceMotion && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
          final shift = widget.surfaceStretch < .2 ? 1.65 : .85;
          matrix.translateByDouble(currentTilt.dx * shift * v, currentTilt.dy * shift * v, 0, 1);
        }
        final surfaceTransform = TiltSurface(
          key: const ValueKey('press_scale_transform'),
          sharedPress: !widget.artworkPerspective,
          liquid: widget.liquidCard,
          samplingQuality: widget.samplingQuality,
          transform: matrix,
          alignment: widget.pressAlignment,
          transformHitTests: false,
          child: content,
        );
        // A constant full-opacity wrapper still adds a compositing layer.
        // Branch on configuration only, never on a frame of the press.
        if (fixed) {
          return Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: IgnorePointer(child: surfaceTransform)),
              if (widget.followLabel)
                Transform.translate(
                  offset: currentTilt * (2.9 * v),
                  child: child,
                )
              else
                child,
            ],
          );
        }
        if (widget.pressedOpacity == 1) return surfaceTransform;
        return Opacity(
          opacity: 1.0 - (1.0 - widget.pressedOpacity) * v,
          child: surfaceTransform,
        );
      },
      child: PressScaleScope(
        progress: _tintAnim,
        origin: widget.liquidCard ? () => _touchOrigin : null,
        onChildDown: widget.deferToChildPress ? _claimed.add : null,
        fade: _swipeAnim,
        child: widget.child is Text || widget.child is RichText
            ? TiltLabel(child: widget.child)
            : widget.child,
      ),
    );

    // Keep repaint isolation outside the moving surface.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _cancel,
      // SwipeToDelete already isolates the entire row outside its transform.
      // Reuse it for the card and each nested button.
      child: swipe == null ? RepaintBoundary(child: pressed) : pressed,
    );
  }
}

/// Готовая подложка отдачи для [PressScale.pressOverlay] на карточках со
/// СВОЕЙ непрозрачной заливкой (Card, Material с цветом).
///
/// [PressScale.pressTint] рисуется ПОД содержимым, поэтому на сплошной
/// заливке его не видно — владелец читал это как «кнопка глотает отдачу
/// фона»: карточка сжималась, а фон под пальцем не темнел. Здесь тот же
/// тон, но слоем ПОВЕРХ содержимого (внутри вдавливания и наклона), со
/// скруглением самой карточки.
Widget Function(BuildContext context, double progress) pressTintOverlay(
  BorderRadius radius, {
  Color? color,
  double strength = 0.08,
}) {
  return (context, progress) {
    final tint = color ?? Theme.of(context).colorScheme.primary;
    // easeInOutCubic распределяет тон по всему нажатию: старт и финиш
    // мягкие, без «полки» в середине. Прежний smoothstep в квадрате
    // разгонялся почти незаметно, а затем наливал фон рывком.
    final t = Curves.easeInOutCubic.transform(progress.clamp(0.0, 1.0));
    // Структура слоя не меняется при progress == 0: раньше здесь
    // возвращался SizedBox, и в первом кадре нажатия дерево подменялось —
    // фон на миг «мигал». Теперь слой живёт всегда, меняется только альфа.
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tint.withValues(alpha: (strength * t).clamp(0.0, 1.0)),
          borderRadius: radius,
        ),
      ),
    );
  };
}

/// Готовый блик для [PressScale.pressOverlay]: узкая световая полоска у
/// ВЕРХНЕГО края, гаснущая книзу, — «мокрое стекло» под пальцем.
///
/// Раньше градиент заливал всю плашку от края до края, и на сплошной заливке
/// это читалось не бликом, а лишним светлым ФОНОМ позади содержимого
/// (владелец: «фоны добавились сзади»). Теперь блик живёт только в верхней
/// половине, отступает от краёв и повторяет скругление кнопки — глянец, а не
/// прямоугольник.
Widget Function(BuildContext context, double progress) pressGloss(
  BorderRadius radius, {
  double strength = 0.20,
}) {
  return (context, progress) {
    final a =
        (strength * Curves.easeInOutCubic.transform(progress.clamp(0.0, 1.0)))
            .clamp(0.0, 1.0);
    // Как и у [pressTintOverlay], слой остаётся в дереве при нуле: подмена
    // на SizedBox в первом/последнем кадре давала короткое мигание блика.
    return IgnorePointer(
      child: Padding(
        // Отступ от краёв: полоска не касается рамки, поэтому не выглядит
        // второй плашкой внутри кнопки.
        padding: const EdgeInsets.all(1.0),
        child: Align(
          alignment: Alignment.topCenter,
          child: FractionallySizedBox(
            heightFactor: 0.45,
            child: DecoratedBox(
              // Скругление задаёт сама заливка, а не клип: `ClipRRect` — это
              // маска на область карточки в каждом кадре, а градиент блика и
              // так сходит в ноль к нижней кромке.
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Colors.white.withValues(alpha: a * 0.55),
                    Colors.white.withValues(alpha: 0.0),
                  ],
                  stops: const <double>[0.0, 1.0],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  };
}

/// Прогресс нажатия текущего [PressScale] для вложенных слоёв.
///
/// Нужен там, где отдача фона должна жить ПОД содержимым карточки, а не над
/// ним: у [Card] своя непрозрачная заливка, поэтому `pressTint` её не
/// пробивает, а слой поверх содержимого подкрашивал значки и текст.
/// Через этот скоуп вложенный [PressTintBehind] узнаёт тот же самый прогресс
/// и рисует подложку между заливкой карточки и её содержимым.
class PressScaleScope extends InheritedWidget {
  final Alignment Function()? origin;
  final ValueChanged<int>? onChildDown;
  final Animation<double> progress;

  /// Гашение отдачи на время свайпа-удаления (1 — обычный вид, 0 — снята).
  /// Подложка фона обязана гаснуть ВМЕСТЕ с карточкой: без этого множителя
  /// она пропадала кадром, как только палец уводил строку вбок.
  final Animation<double>? fade;

  const PressScaleScope({
    super.key,
    required this.progress,
    this.onChildDown,
    this.origin,
    this.fade,
    required super.child,
  });

  static PressScaleScope? scopeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PressScaleScope>();

  static Animation<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PressScaleScope>()?.progress;

  @override
  bool updateShouldNotify(PressScaleScope oldWidget) =>
      oldWidget.progress != progress || oldWidget.fade != fade;
}

/// Подложка отдачи ПОД содержимым карточки.
///
/// Кладётся первым слоем [Stack] внутри карточки: тон набегает под пальцем,
/// но значки, текст и полоски остаются чистыми — подложка их не перекрывает.
/// Вне [PressScale] (скоупа нет) виджет прозрачен и ничего не рисует.
class PressTintBehind extends StatelessWidget {
  final BorderRadius radius;
  final double strength;
  final Color? color;
  final Widget child;

  /// Дополнительная площадь подложки (её собственный отступ), чтобы скругление
  /// совпадало с контуром карточки, а не с её внутренним содержимым.
  final EdgeInsetsGeometry? padding;

  const PressTintBehind({
    super.key,
    required this.radius,
    required this.child,
    this.strength = 0.10,
    this.color,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final scope = PressScaleScope.scopeOf(context);
    final tint = color ?? Theme.of(context).colorScheme.primary;
    final fade = scope?.fade;
    final layer = scope == null
        ? const SizedBox.shrink()
        : AnimatedBuilder(
            // Слушаем и прогресс нажатия, и гашение свайпа: подложка тает
            // тем же движением, что и остальная отдача карточки.
            animation: fade == null
                ? scope.progress
                : Listenable.merge([scope.progress, fade]),
            builder: (context, _) {
              // Кривая уже внутри `scope.progress` (easeInOutSine, 420/760):
              // повторно её не применяем, иначе тон набирается вдвойне
              // медленно. Здесь только гашение при свайпе-удалении.
              final pressed = scope.progress.value.clamp(0.0, 1.0);
              final smooth = pressed * (fade?.value ?? 1.0);
              final origin = scope.origin;
              if (origin != null) {
                if (smooth == 0) return const SizedBox.shrink();
                return DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: RadialGradient(
                      center: origin(),
                      radius: .45 + 3.7 * Curves.easeOutSine.transform(pressed),
                      colors: [
                        tint.withValues(alpha: strength * smooth),
                        tint.withValues(alpha: strength * smooth * .54),
                        tint.withValues(alpha: strength * smooth * .21),
                      ],
                    ),
                  ),
                );
              }
              // Скругление — свойством заливки, а не маской: `ClipRRect`
              // вокруг тона добавлял ещё один offscreen на каждую нажимаемую
              // карточку.
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  color: tint.withValues(
                    alpha: (strength * smooth).clamp(0.0, 1.0),
                  ),
                ),
              );
            },
          );
    Widget body = Stack(
      children: [
        Positioned.fill(child: IgnorePointer(child: layer)),
        child,
      ],
    );
    if (padding != null) {
      body = Padding(padding: padding!, child: body);
    }
    return body;
  }
}

/// Press feedback for an entire information panel, not its action buttons.
Widget liquidPanel(Widget child) => PressScale(
  liquidCard: true,
  deferToChildPress: true,
  scrollAxis: Axis.vertical,
  softTilt: true,
  pressedScale: .967,
  maxTiltAngle: .13,
  curve: Curves.easeInOutSine,
  duration: const Duration(milliseconds: 310),
  releaseDuration: const Duration(milliseconds: 520),
  child: child,
);
