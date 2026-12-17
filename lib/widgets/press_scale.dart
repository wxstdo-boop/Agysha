import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import '../utils/motion_prefs.dart';
import '../utils/spring_math.dart';
import 'swipe_to_delete.dart' show SwipeToDeleteScope;

/// Tilt a flat UI surface without giving its glyphs a different scale or
/// sampling footprint at each position. The rotation still foreshortens the
/// plane, and a small directional shear preserves the tactile cue even on
/// nearly flat angles. The matrix's last row stays affine.
void applyLabelSafeTilt(Matrix4 matrix, double pitch, double yaw) {
  matrix
    ..rotateX(pitch)
    ..rotateY(yaw);
  matrix
    ..setEntry(0, 1, matrix.entry(0, 1) + 0.14 * math.sin(yaw))
    ..setEntry(1, 0, matrix.entry(1, 0) - 0.14 * math.sin(pitch));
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

  /// Keep the label on the same pixel grid throughout the press.
  /// Use for labels that cannot tolerate transform sampling on Android.
  final bool stableLabel;

  /// Optional untransformed interactive foreground. It defines the size and
  /// hit targets; [child] becomes chrome painted behind it.
  final Widget? stationaryForeground;

  /// Carry the foreground along the rotating surface at native glyph size.
  /// Only whole-device-pixel translation reaches text; the shell owns the
  /// perspective matrix. Pointer and semantic layout remain unchanged.
  final bool foregroundFollowsTilt;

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
    this.stableLabel = false,
    this.stationaryForeground,
    this.foregroundFollowsTilt = false,
    this.tiltDepthOnly = false,
    this.maxTiltAngle = 0.15,
    this.pressTint,
    this.pressTintStrength = 0.12,
    this.pressTintRadius,
    this.pressOverlay,
    this.smoothPressOverlay = false,
    this.maxPressDuration,
    this.repeatGuard = const Duration(milliseconds: 150),
    this.minTapProgress = 0,
    this.trackOverlappingPointers = false,
  }) : assert(minTapProgress >= 0 && minTapProgress <= 1);

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> with TickerProviderStateMixin {
  late final AnimationController _ctrl;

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

  /// Минимальная сила наклона при зажатии. Палец почти всегда лежит
  /// серединой небольшой кнопки, и наклон там выходил почти нулевым: у
  /// «Сохранить» 3D «не ощущался». Направление по-прежнему задаёт палец,
  /// а амплитуда не проваливается ниже этого значения. 0.42, а не 0.72:
  /// при большом пороге любое касание давало почти полный угол, и карточка
  /// «щёлкала» в наклон вместо того, чтобы мягко ехать за пальцем.
  static const double _minTilt = 0.42;

  /// Общий множитель амплитуды. Владелец просил «приятнее и плавнее», а не
  /// сильнее: углы сжимаются здесь одним коэффициентом, поэтому карточки,
  /// кнопки и таблетки наклоняются на одну и ту же долю мягче.
  ///
  /// 1.0 вместо 1.24: предыдущий раунд усиливал наклон, и владелец ответил,
  /// что от него «аж фон заезжает за фон». Объём теперь даёт только
  /// перспектива, одинаковая в долях размера, — без раздувания угла.
  static const double _globalTilt = 1.0;

  /// Наклон для нажатия ровно по центру, где направления от пальца нет
  /// (сдвиг от точки касания нулевой): верх элемента уходит от пальца, низ
  /// поднимается — «вдавливание» читается и без смещения руки.
  static const Offset _centerTilt = Offset(0.0, -1.0);

  /// Мягкое асимптотическое сглаживание к границе наклона:
  /// в пределах карточки (abs <= 0.90) угол передаётся 1:1 без срезания,
  /// а у границы и за её пределами плавно и упруго амортизирует (soft rubber-band cushion).
  static double _softClamp(double u) {
    final abs = u.abs();
    if (abs <= 0.90) return u;
    final sign = u.isNegative ? -1.0 : 1.0;
    final excess = abs - 0.90;
    final damped = 0.90 + 0.25 * (1.0 - math.exp(-excess / 0.50));
    return sign * damped;
  }

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
    _tintCtrl = AnimationController(
      vsync: this,
      // Вход 420 мс, выход 760 мс: фон набегает ещё медленнее и дольше
      // растворяется. 300/560 всё ещё читались как «вспышка под пальцем»,
      // особенно на длинном зажатии карточки.
      duration: widget.smoothPressOverlay
          ? widget.duration
          : const Duration(milliseconds: 420),
      reverseDuration: widget.smoothPressOverlay
          ? (widget.releaseDuration ?? widget.duration)
          : const Duration(milliseconds: 760),
    );
    _tintAnim = CurvedAnimation(
      parent: _tintCtrl,
      curve: Curves.easeInOutSine,
      reverseCurve: Curves.easeInOutSine,
    );
    _swipeCtrl = AnimationController(
      vsync: this,
      value: 1.0,
      duration: const Duration(milliseconds: 280),
    );
    _swipeAnim = CurvedAnimation(
      parent: _swipeCtrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    _tiltTicker = createTicker(_onTiltTick);
    _tiltFade =
        AnimationController(
          vsync: this,
          // В покое наклон полностью погашен. Раньше здесь стояла 1.0, и
          // ПЕРВОЕ касание элемента включало угол кадром — владелец видел
          // рывок. Теперь вход всегда идёт кривой, как и все следующие.
          value: 0.0,
          // Вход — 150 мс по easeInOutCubic: наклон «проявляется», а не
          // выскакивает. Выход — 300 мс: карточка заметно «выдыхается»
          // в плоскость, а не щёлкает.
          duration: const Duration(milliseconds: 150),
          reverseDuration: const Duration(milliseconds: 300),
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
      curve: Curves.easeInOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
  }

  @override
  void didUpdateWidget(covariant PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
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
      _ctrl.duration = widget.releaseDuration ?? widget.duration;
      _ctrl.reverse();
    }
    if (_tintCtrl.value > 0 || _tintCtrl.isAnimating) _tintCtrl.reverse();
  }

  @override
  void dispose() {
    _tiltTicker.dispose();
    _stuckGuard?.cancel();
    _tiltNotifier.dispose();
    _tiltFade.dispose();
    _swipeCtrl.dispose();
    _tintCtrl.dispose();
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
    final floorTilt = _minTilt;
    final rawNx = (pos.dx / size.width - 0.5) * 2.0;
    final rawNy = (pos.dy / size.height - 0.5) * 2.0;
    // Плюс «потяг» за пальцем от точки нажатия: кнопка отзывается наклоном
    // и когда палец лежит ровно по центру, а не только по краям.
    final start = _downPos;
    final dragNx = start == null ? 0.0 : (pos.dx - start.dx) / size.width * 2.0;
    final dragNy = start == null
        ? 0.0
        : (pos.dy - start.dy) / size.height * 2.0;
    final target = Offset(
      _softClamp(rawNx * 0.92 + dragNx * 0.45),
      _softClamp(rawNy * 0.92 + dragNy * 0.45),
    );
    // Держим наклон заметным и в центре элемента (см. [_minTilt]).
    final len = target.distance;
    final Offset floored;
    if (len >= floorTilt) {
      floored = target;
    } else {
      // У самого центра направления от пальца нет: подмешиваем «вдавливание»
      // тем сильнее, чем ближе касание к середине, — иначе случайные 1–2 px
      // раздувались бы до полной амплитуды в случайную сторону.
      final t = (len / floorTilt).clamp(0.0, 1.0);
      final dir = (target / math.max(len, 1e-6)) * t + _centerTilt * (1.0 - t);
      final dl = dir.distance;
      floored = dl > 1e-6 ? dir * (floorTilt / dl) : _centerTilt * floorTilt;
    }
    // Мёртвая зона: дрожание руки в 1–2 px больше не дёргает карточку —
    // от этого «плясали» тексты под пальцем.
    // Зона 0.003, а не 0.006: крупный шаг цели потом читался ступеньками —
    // наклон шёл к пальцу рывками по 0.006 нормы.
    if (smooth && (floored - _tiltTarget).distance < 0.003) return;
    _tiltTarget = floored;
    if (!smooth) {
      _tiltTicker.stop();
      _tiltVelocity = Offset.zero;
      _tilt = floored;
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
    const omega = 18.0; // 1/с; 2 / 18 ≈ 110 мс до цели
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
  void _down(PointerDownEvent e) {
    if (!mounted || !widget.enabled) return;
    if (SwipeToDeleteScope.of(context)) return;
    if (widget.trackOverlappingPointers) _keyPointers.add(e.pointer);
    final released = _lastReleaseAt;
    if (released != null &&
        widget.repeatGuard > Duration.zero &&
        DateTime.now().difference(released) < widget.repeatGuard) {
      return;
    }
    if (_swipeCtrl.value < 1.0) _swipeCtrl.forward();
    _downPos = e.localPosition;
    _dragged = false;
    _pointerDown = true;
    // Наклон включается своим каналом — и гаснет он тоже плавно.
    if (widget.enableTilt) _tiltFade.forward();
    // Первое касание: угол можно поставить сразу — вход всё равно ведёт
    // кривая _tiltFade (0 → 1 за 150 мс), поэтому рывка нет. Если же
    // элемент ещё гасит прошлый наклон, ведём новую цель тикером: иначе
    // направление перескочило бы кадром на уже видимом угле.
    _updateTilt(e.localPosition, smooth: _tiltFade.value > 0.01);
    // Длительность переключаем ДО старта: контроллер живёт один, и без этого
    // после первого же нажатия он запомнил бы длину отпускания.
    _ctrl.duration = widget.duration;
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
    if (!mounted || !widget.enabled) return;
    // Палец поехал — это прокрутка или перетаскивание, а не нажатие:
    // гасим наклон и больше не ведём его, иначе карточка «заедает»
    // в кривом положении до конца движения и дёргает ленту.
    final start = _downPos;
    if (!_dragged && start != null) {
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
    _tiltFade.reverse();
    // Give a same-frame key tap a small pulse instead of reversing at
    // zero. The ticker future is cancelled by a newer press or cancellation.
    if (completePulse) {
      final progress = widget.minTapProgress;
      final duration = Duration(
        microseconds:
            (widget.duration.inMicroseconds * (progress - _ctrl.value)).round(),
      );
      unawaited(
        _ctrl.animateTo(progress, duration: duration).then((_) {
          if (mounted && !_pointerDown) _releaseFeedback();
        }),
      );
    } else {
      _releaseFeedback();
    }
  }

  void _cancel(PointerCancelEvent e) {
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
    final isSwiping = SwipeToDeleteScope.of(context);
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
        // Свайп закончился. Если палец уже не на карточке, отдача не
        // нужна: обнуляем её, пока `_swipeAnim` в нуле (сброс невидим), и
        // возвращаем только наклон — иначе при отпускании карточка
        // «подпрыгивала» бы нажатой. Держим палец — возвращаем обе кривые.
        if (!_pointerDown && _ctrl.value > 0) {
          _ctrl.stop();
          _ctrl.value = 0;
          _tintCtrl.stop();
          _tintCtrl.value = 0;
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
        _swipeCtrl.forward();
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
        _ctrl.duration = widget.releaseDuration ?? widget.duration;
        _ctrl.reverse();
        _tintCtrl.reverse();
      });
    }

    // Содержимое (вдавливание, подложка, свечение) и наклон живут в одном
    // слое: наклон — внутренний Transform, вдавливание — внешний. Порядок
    // важен: внешним должен остаться масштаб нажатия, иначе матрица наклона
    // перекрывает его и кнопка «не сжимается» для тестов и для глаз.
    final pressed = AnimatedBuilder(
      animation: Listenable.merge([
        _ctrl,
        _tintAnim,
        _swipeAnim,
        _tiltNotifier,
        _tiltFade,
      ]),
      builder: (context, child) {
        // В покое и нажатии — плавная кривая, при возврате — своя,
        // если задана: отдача читается «пружинкой», а не вялым спадом.
        final curve = (_ctrl.status == AnimationStatus.reverse
            ? (widget.releaseCurve ?? widget.curve)
            : widget.curve);
        final v = curve.transform(_ctrl.value) * _swipeAnim.value;
        final s = 1.0 + (widget.pressedScale - 1.0) * v;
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

        if (widget.pressOverlay != null) {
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
        // «Оптимизация» наклон больше не выключает: это отклик на палец,
        // а не декоративный цикл. Дорогой перспективный слой поднимается
        // только пока палец на элементе (150 мс вход / 300 мс выход).
        final tiltActive =
            widget.enableTilt &&
            !MotionPrefs.shouldReduceMotion &&
            tiltFade > 0.001 &&
            currentTilt != Offset.zero;
        if (widget.stableLabel) {
          // Animate the light, not glyphs. Even a fractional uniform scale
          // can resample thin strokes while the control moves.
          final intensity = (0.055 * v + (tiltActive ? 0.075 * tiltFade : 0))
              .clamp(0.0, 0.14);
          final direction = currentTilt == Offset.zero
              ? Alignment.topCenter
              : Alignment(currentTilt.dx, currentTilt.dy);
          return Stack(
            fit: StackFit.passthrough,
            children: [
              content,
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('press_scale_label_light'),
                    decoration: BoxDecoration(
                      borderRadius:
                          widget.pressTintRadius ?? BorderRadius.circular(20),
                      gradient: LinearGradient(
                        begin: direction,
                        end: Alignment(-direction.x, -direction.y),
                        colors: [
                          Theme.of(
                            context,
                          ).colorScheme.onSurface.withValues(alpha: intensity),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        final tiltMatrix = Matrix4.identity();
        if (tiltActive) {
          // Угол зависит ТОЛЬКО от силы наклона (tiltFade), а не от прогресса
          // нажатия: свайп гасит нажатие мгновенно, но наклон уходит плавно.
          final angle = widget.maxTiltAngle * _globalTilt * tiltFade;
          final tiltX = -currentTilt.dy * angle;
          final tiltY = widget.tiltDepthOnly ? 0.0 : currentTilt.dx * angle;
          if (widget.artworkPerspective) {
            tiltMatrix
              ..setEntry(3, 2, _perspectiveEntry)
              ..rotateX(tiltX)
              ..rotateY(tiltY);
          } else {
            applyLabelSafeTilt(tiltMatrix, tiltX, tiltY);
          }
        }

        // Один Transform на всё: вдавливание и наклон в одной матрице.
        // Отдельные вложенные Transform-слои давали «двойную» структуру —
        // наклон снаружи перекрывал масштаб нажатия, и кнопка визуально
        // переставала сжиматься. Общая матрица решает оба движения разом:
        // сначала масштаб, затем перспектива и поворот.
        final matrix = Matrix4.identity()..scaleByDouble(s, s, 1.0, 1.0);
        if (tiltActive) {
          matrix.multiply(tiltMatrix);
        }
        return Opacity(
          opacity: 1.0 - (1.0 - widget.pressedOpacity) * v,
          child: Transform(
            key: const ValueKey('press_scale_transform'),
            transform: matrix,
            alignment: Alignment.center,
            transformHitTests: false,
            child: content,
          ),
        );
      },
      child: PressScaleScope(
        progress: _tintAnim,
        fade: _swipeAnim,
        child: widget.child,
      ),
    );

    final foreground = widget.stationaryForeground;
    final carriedForeground =
        foreground == null || !widget.foregroundFollowsTilt
        ? foreground
        : AnimatedBuilder(
            animation: Listenable.merge([_tiltFade, _tiltNotifier, _swipeAnim]),
            child: foreground,
            builder: (context, child) {
              final reduce =
                  MotionPrefs.shouldReduceMotion ||
                  (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
              final tilt = _tiltNotifier.value;
              final depth = reduce || !widget.enableTilt
                  ? 0.0
                  : _tiltFadeAnim.value *
                        _swipeAnim.value *
                        widget.maxTiltAngle *
                        _globalTilt *
                        16;
              final dpr = MediaQuery.devicePixelRatioOf(context);
              double snap(double value) => (value * dpr).roundToDouble() / dpr;
              return Transform.translate(
                key: const ValueKey('press_scale_carried_foreground'),
                offset: Offset(
                  widget.tiltDepthOnly ? 0 : snap(-tilt.dx * depth),
                  snap(-tilt.dy * depth),
                ),
                transformHitTests: false,
                child: child,
              );
            },
          );

    // Граница растра — СНАРУЖИ Transform, а не вокруг содержимого.
    // Внутри она превращала карточку в готовую текстуру, и перспективная
    // матрица каждый кадр СЭМПЛИРОВАЛА её: текст под наклоном мылился и
    // распадался на полосы. Снаружи наклон перерисовывает только свою
    // карточку (соседи в списке не страдают), а глифы рисуются заново с
    // чётким контуром.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _cancel,
      child: RepaintBoundary(
        child: widget.stationaryForeground == null
            ? pressed
            : Stack(
                fit: StackFit.passthrough,
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(child: IgnorePointer(child: pressed)),
                  carriedForeground!,
                ],
              ),
      ),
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
  final Animation<double> progress;

  /// Гашение отдачи на время свайпа-удаления (1 — обычный вид, 0 — снята).
  /// Подложка фона обязана гаснуть ВМЕСТЕ с карточкой: без этого множителя
  /// она пропадала кадром, как только палец уводил строку вбок.
  final Animation<double>? fade;

  const PressScaleScope({
    super.key,
    required this.progress,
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
