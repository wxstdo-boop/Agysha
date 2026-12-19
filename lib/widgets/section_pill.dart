import 'package:flutter/gestures.dart'
    show DeviceGestureSettings, DragStartBehavior;
import 'package:flutter/rendering.dart' show PipelineOwner, RenderTransform;
import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../services/haptics.dart';
import '../services/reality_check_service.dart';
import '../services/sounds.dart';
import '../utils/motion_prefs.dart';
import '../widgets/icons/agysha_icons.dart';
import '../widgets/press_scale.dart';

const double kSectionTopInset = 8;
const double kSectionDockHeight = 56;
const double kSectionRefreshEdgeOffset = 0;

/// Leave the end of each scrollable above the bottom navigation.
double sectionBottomInset(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + kSectionDockHeight + 28;

double adaTopKeepout(double statusBarHeight) =>
    statusBarHeight + kToolbarHeight;

/// Непрерывный знак величины: у нуля проходит через НОЛЬ, а не
/// перескакивает −1→1 кадром.
///
/// `double.sign` разрывен в нуле, поэтому величина, у которой он берётся,
/// «щёлкает» на смене знака. В таблетке разделов это ломало якорь растяжки
/// ровно на порогах раздела (там, где тяга пересекает ноль) — камень
/// дёргался в углах. Здесь переход плавный по smoothstep: нулевая
/// производная на обоих концах, насыщение при |x| ≥ [full].
double smoothSign(double x, {double full = 0.18}) {
  if (x == 0) return 0;
  final t = (x.abs() / full).clamp(0.0, 1.0);
  final s = t * t * (3.0 - 2.0 * t);
  return x.isNegative ? -s : s;
}

// ── Общий стейт таблетки разделов ──────────────────────────────────────
// Таблетка живёт в Home НАД PageView (обычный поток, не поверх контента):
// при переключении разделов она остаётся на месте, а листается только
// содержимое под ней. Её состояние вынесено в общие notifier-ы: Home пишет
// сюда из PageView (текущая страница и её позиция), а тап по разделу Home
// слушает через [sectionTabTap].

/// Текущий выбранный раздел (индекс страницы PageView).
final ValueNotifier<int> sectionCurrentIndex = ValueNotifier<int>(0);

/// Непрерывная позиция страницы — индикатор таблетки следует за ней
/// плавно, без скачков при переходах через 1–2 раздела.
final ValueNotifier<double> sectionRailPage = ValueNotifier<double>(0);

/// Дальний тап по разделам (первый ↔ последний): капсула едет к цели так же,
/// как при обычном переключении на соседний, а содержимое уже стоит на
/// выбранном разделе. Пока значение не null, подсветка меняется РОВНО ОДИН
/// раз — на середине пути, а не перебирает промежуточные разделы, через
/// которые капсула проезжает. `t` — сглаженный прогресс 0…1.
typedef SectionPillJump = ({int from, int to, double t});
final ValueNotifier<SectionPillJump?> sectionPillJump =
    ValueNotifier<SectionPillJump?>(null);

/// Тик тапа по разделу: Home слушает и доезжает до нужной страницы.
final ValueNotifier<int> sectionTabTap = ValueNotifier<int>(0);

/// Тяга по таблетке разделов. Пилюля кладёт сюда ДРОБНУЮ страницу, к которой
/// палец подтянул камень, а Home двигает PageController — разделы едут под
/// пальцем. `null` — тяга закончилась, дальше камень ведёт пружина Home.
///
/// Почему отдельный канал: таблетка не знает ни про PageController, ни про
/// пружину, а Home не должен знать, как устроен жест. Это тот же способ
/// связи, что уже используют [sectionCurrentIndex] и [sectionRailPage].
final ValueNotifier<double?> sectionDragPage = ValueNotifier<double?>(null);

/// Мостик «раздел проверок уезжает».
///
/// Когда проверки выключают, четвёртый раздел не может исчезнуть в том же
/// кадре: PageView тогда клампит 3-ю страницу на 2-ю скачком, подпись
/// «Проверки» пропадает мгновенно, и таблетка «перескакивает» на ширину
/// ячейки. Поэтому сначала Home мягко доводит карусель на «Задачи» и лишь
/// потом снимает этот флаг — только тогда раздел убирается из списка.
final ValueNotifier<bool> sectionRcLeaving = ValueNotifier<bool>(false);

/// Сколько разделов сейчас в карусели. Пишет Home (ровно `screens.length`),
/// читает таблетка — поэтому ячеек в ней ВСЕГДА столько же, сколько страниц.
///
/// Раньше таблетка считала состав сама (`sectionLabels`), а Home — по флагу
/// [sectionRcLeaving]. Флаг статический: если Home пересоздавали (разблокировка
/// ПИН, перезапуск) в момент, когда «Проверки» уезжали, он оставался поднятым
/// навсегда — и получалось 4 страницы при 3 ячейках. Владелец видел «три
/// раздела скукожились под четыре», а тапы уезжали не в тот раздел.
final ValueNotifier<int> sectionCount = ValueNotifier<int>(4);

/// Показывается ли раздел проверок сейчас (включён или ещё уезжает).
bool sectionRcTabShown() =>
    RealityCheckService().enabled || sectionRcLeaving.value;

/// Значки разделов: у каждого своя геометрическая фигура.
typedef SectionIconBuilder =
    Widget Function(
      BuildContext context, {
      double size,
      Color? color,
      double? strokeWidth,
    });

final List<SectionIconBuilder> sectionIconBuilders = [
  (context, {size = 17, color, strokeWidth}) => AgAlarmIcon(
    size: size,
    color: color,
    strokeWidth: strokeWidth ?? kAgStroke,
  ),
  (context, {size = 17, color, strokeWidth}) => AgHabitsIcon(
    size: size,
    color: color,
    strokeWidth: strokeWidth ?? kAgStroke,
  ),
  (context, {size = 17, color, strokeWidth}) => AgTasksIcon(
    size: size,
    color: color,
    strokeWidth: strokeWidth ?? kAgStroke,
  ),
  (context, {size = 17, color, strokeWidth}) => AgRealityCheckIcon(
    size: size,
    color: color,
    strokeWidth: strokeWidth ?? kAgStroke,
  ),
];

/// Названия разделов (для подписей и тултипов) — те же, что строит Home:
/// раздел проверок виден только когда проверки реальности включены.
///
/// Четвёртая подпись — ПОЛНОЕ слово «Проверки», а не аббревиатура «РП»:
/// аббревиатура из двух букв выглядела заметно короче соседей и ломала
/// ровный ритм четырёх разделов.
List<String> sectionLabels(BuildContext context) {
  final rcOn = sectionRcTabShown();
  return [
    Translations.alarmsOf(context),
    Translations.habitsOf(context),
    Translations.tasksOf(context),
    if (rcOn) Translations.rcTabOf(context),
  ];
}

/// Значки разделов с учётом настроек: при выключенных проверках реальности
/// РП-раздел (и его значок) не должен быть виден вообще — но пока раздел
/// «уезжает» ([sectionRcLeaving]), его значок ещё на месте, чтобы набор
/// разделов не сжимался в том же кадре, что и позиция карусели.
List<SectionIconBuilder> sectionIconsFor(BuildContext context) {
  final count = sectionLabels(context).length;
  return sectionIconBuilders.sublist(0, count);
}

/// Adjacent cells overlap briefly. Reversing the shared clock folds them
/// back in the opposite order without restarting any entrance animation.
double _reveal(double t, int index, int count) {
  const overlap = 1.18;
  final local = (t * (count + overlap) - index) / (1 + overlap);
  return Curves.easeInOutSine.transform(local.clamp(0.0, 1.0));
}

class SectionPillHost extends StatelessWidget {
  const SectionPillHost({super.key, required this.progress});

  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progress,
      child: RepaintBoundary(child: SectionPill(progress: progress)),
      builder: (_, child) => IgnorePointer(
        ignoring: progress.value < .88,
        child: Opacity(
          opacity: (progress.value * 3).clamp(0.0, 1.0),
          child: child,
        ),
      ),
    );
  }
}

class SectionPill extends StatefulWidget {
  const SectionPill({
    super.key,
    this.progress = const AlwaysStoppedAnimation(1.0),
  });
  final Animation<double> progress;

  @override
  State<SectionPill> createState() => _SectionPillState();
}

/// Пора ли пересчитывать кегль подписей таблетки.
///
/// Состав подписей, их число или системный масштаб шрифта сменились — да,
/// считаем заново. Сменилась только ширина, и то на пару пикселей — нет:
/// `LayoutBuilder` на первом кадре после перезахода отдаёт промежуточную
/// ширину, и каждый такой пересчёт читался как «разделы на миг скукожились».
/// Допуск 16 px покрывает дробные пиксели и набивку, но пропускает реальную
/// смену ширины (поворот экрана, другой размер окна).
bool sectionPillFitStale({
  required String key,
  required String? cachedKey,
  required double width,
  required double? cachedWidth,
}) {
  if (key != cachedKey || cachedWidth == null) return true;
  return (width - cachedWidth).abs() > 16;
}

class _SectionPillState extends State<SectionPill>
    with TickerProviderStateMixin {
  /// Тумблер проверок реальности в настройках включает/выключает четвёртый
  /// раздел. Раньше таблетка читала `RealityCheckService().enabled` только
  /// при сборке, а пересборки не было: четвёртая подпись появлялась лишь
  /// после перезахода на главный экран (владелец: «а оно ток при перезаходе»).
  void _onRcChanged() {
    if (mounted) setState(() {});
  }

  /// Фактическая ширина жест-дорожки — обновляется в `LayoutBuilder` из
  /// реальной геометрии капсулы. Раньше здесь стояла константа 304−8 = 296
  /// (ширина старой капсулы): на современном экране дорожка шире (~370), и
  /// палец переводился в долю карусели по чужой шкале — тяга требовала
  /// почти вдвое большего хода, а тап с дрожанием пальца возвращал на
  /// прежний раздел (владелец: «на задачах кидает на привычки»).
  double _trackWidth = 304 - 4 * 2;

  /// Ячейка под пальцем в момент касания. Нужна, чтобы отпустить «почти
  /// тап» на ТОЙ ЖЕ ячейке, куда ткнули: от дрожания пальца страница не
  /// успевает дойти до соседней, и прежний код оставлял раздел прежним —
  /// «на задачах кидает на привычки».
  int _dragDownIndex = 0;
  double _dragDownX = 0;

  /// Идёт ли тяга пальцем по таблетке.
  bool _dragging = false;
  bool _held = false;

  // A deliberate hold starts the page preview before the finger moves.
  // Just the fractional page is published. Selection is committed on lift.
  void _onPressure(AnimationStatus status) {
    final index = _previewIndex;
    if (status != AnimationStatus.completed ||
        _pointer == null ||
        index == null ||
        _dragging ||
        index >= sectionCount.value) {
      return;
    }
    _held = true;
    sectionDragPage.value = index.toDouble();
  }

  // A short tap previews just the highlight. A sustained hold also moves the page.
  // On drag or cancellation blend back to the spring-driven page position.
  late final AnimationController _preview = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 370),
    value: 1,
  );
  int? _previewIndex;
  double _previewFrom = 0;
  int? _pointer;
  Offset _aim = Offset.zero;
  late final AnimationController _pressure = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 405),
  );
  late final Listenable _motion = Listenable.merge([
    sectionRailPage,
    _preview,
    _pressure,
    _edgePullNotifier,
    _edgeSettle,
  ]);

  // A held tab can be ahead of the page spring. Transfer the remaining
  // distance to that spring instead of pulling the highlight backwards.
  double _railFrom = 0;
  double? _handoffTarget;

  // A tiny change in page position must never amplify into a large
  // highlight jump when the finger crosses the moving page.
  bool _canTrack(double? destination) {
    final span = (destination ?? _railFrom) - _railFrom;
    final gap = _previewFrom - _railFrom;
    return span * gap > 0 && span.abs() > gap.abs() * .35;
  }

  double _position(int count) {
    final rail = sectionRailPage.value;
    final held = _previewIndex;
    final destination = _handoffTarget;
    double page;
    if (held != null) {
      final t = Curves.easeInOutSine.transform(_preview.value);
      page = _previewFrom + (held - _previewFrom) * t;
    } else if (_preview.isCompleted) {
      page = rail;
    } else {
      final span = (destination ?? _railFrom) - _railFrom;
      final distance = _previewFrom - _railFrom;
      // Use the spring's progress only if the page is catching up. For
      // cancellation or a reversed drag, ease back to the live page.
      final t = _canTrack(destination)
          ? ((rail - _railFrom) / span).clamp(0.0, 1.0)
          : Curves.easeInOutSine.transform(
              (_preview.value * 3).clamp(0.0, 1.0),
            );
      final tail = const Interval(
        .84,
        1,
        curve: Curves.easeInOutSine,
      ).transform(_preview.value);
      page = rail + distance * (1 - t) * (1 - tail);
    }
    return page.clamp(0.0, count - 1.0);
  }

  void _followPage(int count, {int? target}) {
    if (_previewIndex == null && _preview.isCompleted) return;
    _previewFrom = _position(count);
    _railFrom = sectionRailPage.value;
    _previewIndex = null;
    _handoffTarget = target?.toDouble() ?? (_dragging ? _dragPage : null);
    if ((_previewFrom - _railFrom).abs() < .001) {
      _preview.value = 1;
    } else {
      // When the preview is ahead, keep its offset tied to actual page
      // progress through the longest three-page drag. Expiring the offset
      // at 290 ms pulled the highlight back while the page was advancing.
      _preview.duration = const Duration(milliseconds: 980);
      _preview.forward(from: 0);
    }
  }

  void _down(PointerDownEvent event, int index, int count) {
    if (_pointer != null ||
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _pointer = event.pointer;
    final width = _trackWidth / count;
    final pos = event.localPosition;
    if (_pressure.isDismissed) {
      _aim = cushionTilt(Offset(pos.dx * 2 / width - 1, pos.dy / 24 - 1));
    }
    _previewFrom = _position(count);
    _previewIndex = index;
    _preview.duration = const Duration(milliseconds: 370);
    _preview.forward(from: 0);
    _pressure.forward();
  }

  void _lift(PointerEvent event, int count) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    if (_held && !_dragging) {
      if (event is PointerUpEvent && _previewIndex != null) {
        sectionCurrentIndex.value = _previewIndex!.clamp(0, count - 1);
      }
      sectionDragPage.value = null;
    }
    _held = false;
    if (!_dragging && _previewIndex != null) {
      _followPage(
        count,
        target: event is PointerUpEvent ? _previewIndex : null,
      );
    }
    // Complete just enough of a quick tap to be visible. A new press
    // cancels the pending return through AnimationController.forward.
    if (_pressure.value < .46 && event is PointerUpEvent) {
      _pressure.animateTo(.46).then((_) {
        if (mounted && _pointer == null) _pressure.reverse();
      });
    } else {
      _pressure.reverse();
    }
  }

  // Only the two cells touched by the moving highlight can change pose.
  // A swipe on the page itself should never rebuild the four cell transforms.
  final _weights = List.generate(
    sectionIconBuilders.length,
    (_) => ValueNotifier<double>(0),
  );
  void _syncWeights() {
    final count = sectionCount.value.clamp(1, _weights.length);
    final pressure = Curves.easeInOutSine.transform(_pressure.value);
    final page = pressure == 0 ? 0.0 : _position(count);
    for (var i = 0; i < _weights.length; i++) {
      final distance = (page - i).abs();
      _weights[i].value = pressure == 0 || distance >= 1
          ? 0
          : pressure * (1 - Curves.easeInOutSine.transform(distance));
    }
  }

  // The travelling highlight and the content under it share this pose.
  // Interpolate across cell boundaries instead of switching on round().
  Matrix4 _pose(double amount) {
    final scale = 1 - .115 * amount;
    final matrix = Matrix4.identity();
    if (amount > 0) {
      applyBubbleTilt(
        matrix,
        -_aim.dy * .13 * amount,
        _aim.dx * .12 * amount,
        _aim,
        .018 * amount,
        relief: 3,
      );
      matrix.scaleByDouble(scale, scale, 1, 1);
    }
    return matrix;
  }

  /// Кегль подписей, уже подобранный под ширину ячейки, и ключ состава
  /// подписей, под который он подобран.
  ///
  /// Зачем кеш: `LayoutBuilder` на первом кадре после перезахода отдаёт
  /// ширину, которой ещё нет (0 или узкую), `_fittedFontSize` возвращает
  /// крупные 14 px — подписи встают «в полный рост», а следующим кадром
  /// ужимаются до реального кегля. Рядом с выравниванием по центру ячейки
  /// это читалось как «разделы съехали влево и скукожились». Кеш не даёт
  /// кеглю ПОСЛЕ первого подбора вырасти обратно.
  /// Статический кеш: главный экран при перезаходе пересоздаёт State, и
  /// инстанс-кеш обнулялся — первый кадр снова получал 0 ширины и кегль
  /// 11 px, а следующим кадром «расправлялся». Общий кеш живёт между
  /// пересозданиями, поэтому первый же кадр рисуется уже верным кеглем.
  static double? _fittedSize;
  static String? _fittedKey;
  static double? _fittedWidth;

  /// Signed-тяга пальца за край рельса (-0.72..0.72). Под пальцем —
  /// чистая функция кадра, БЕЗ лага: общий ValueNotifier +
  /// TweenAnimationBuilder догонял цель с лагом 180–230 мс и перестартовывал
  /// на каждом кадре у самого края, отчего камень «мигал и скакал».
  double _edgePull = 0;
  double _releasePull = 0;

  /// «Расслабление» после отпускания: один контроллер, 220 мс, easeOut.
  /// Никаких Timer'ов и второго setState.
  late final AnimationController _edgeSettle;

  /// Куда палец увёл камень (дробная страница).
  double _dragPage = 0;

  /// Последняя «принятая» X-координата пальца (px по дорожке). Дедзона:
  /// микросдвиги меньше [_dragDeadzone] игнорируются, поэтому дрожание руки
  /// при удержании не двигает карусель.
  double _dragFingerX = 0;

  // Initial touch slop is handled by the recognizer. During tracking a
  // narrower band avoids a six-pixel stall whenever direction reverses.
  static const double _dragDeadzone = 1.25;

  /// Ближайший раздел на прошлом кадре — по нему звучит хаптик, когда палец
  /// пересекает границу раздела.
  int _dragNearest = -1;

  double _dragStartX = 0;
  double _grabOffset = 0;
  bool _dragEngaged = false;
  static const double _dragEngage = 3.0;

  /// Тяга за край, вынесенная в notifier: у самого края рельса страница уже
  /// упёрлась в предел, [sectionDragPage] перестаёт меняться — и без этого
  /// канала камень НЕ перестраивался бы, хотя [_edgePull] продолжал расти.
  /// Растяжка под пальцем «замирала», а на отпускании камень рывком брал
  /// настоящее значение тяги (та самая жалоба). Пишем сюда на каждом
  /// изменении тяги — ребилд идёт ровно за пальцем.
  final ValueNotifier<double> _edgePullNotifier = ValueNotifier<double>(0.0);

  @override
  void initState() {
    super.initState();
    // Четвёртый раздел «Проверки» появляется/исчезает сразу по тумблеру.
    RealityCheckService().addListener(_onRcChanged);
    _edgeSettle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _pressure.addStatusListener(_onPressure);
    _motion.addListener(_syncWeights);
    sectionCount.addListener(_syncWeights);
  }

  /// Тап по подписи приходит в момент, когда жестовая арена могла уронить
  /// тягу «на полпути» (быстрые тапы, отпускание над подписью): тогда камень
  /// оставался растянутым, а [sectionDragPage] — висеть ненулевой, и Home
  /// держал карусель «под пальцем». Внешне это и есть «фон заелся навсегда,
  /// таблетки перестали работать». Тап — всегда точка «всё в покое».
  void _settleForTap() {
    if (!_dragging && !_held && sectionDragPage.value != null) {
      sectionDragPage.value = null;
    }
    _edgePull = 0;
    _releasePull = 0;
    if (_edgePullNotifier.value != 0) _edgePullNotifier.value = 0;
    if (_edgeSettle.value != 0) {
      _edgeSettle
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    RealityCheckService().removeListener(_onRcChanged);
    _motion.removeListener(_syncWeights);
    sectionCount.removeListener(_syncWeights);
    for (final weight in _weights) {
      weight.dispose();
    }
    _pressure.dispose();
    _preview.dispose();
    _edgeSettle.dispose();
    _edgePullNotifier.dispose();
    // Экран мог закрыться прямо во время тяги — не оставляем Home с
    // висящей ненулевой страницей.
    if (_dragging || _held) sectionDragPage.value = null;
    super.dispose();
  }

  void _dragStart(DragStartDetails details, int count) {
    if (count < 2) return;
    _dragging = true;
    // Новый жест отменяет «расслабление» предыдущего: камень, ещё
    // растянутый старой тягой, не должен прыгать в ноль по-своему.
    _releasePull = 0;
    _edgeSettle.stop();
    _edgeSettle.value = 0;
    _edgePull = 0;
    _edgePullNotifier.value = 0;

    _dragPage =
        (_held
                ? sectionDragPage.value ?? sectionRailPage.value
                : sectionRailPage.value)
            .clamp(0.0, (count - 1).toDouble())
            .toDouble();
    // Absolute position on the dock lets a drag begin on any tab.
    // Home eases the page and its highlight towards this target together.
    _dragFingerX = details.localPosition.dx;
    _dragNearest = _dragPage.round();
    _dragDownIndex = _trackWidth <= 0
        ? _dragPage.round().clamp(0, count - 1).toInt()
        : (_dragDownX / _trackWidth * count)
              .floor()
              .clamp(0, count - 1)
              .toInt();
    _dragStartX = _dragFingerX;
    final slot = _trackWidth / count;
    // Keep the grabbed point under the finger. If the previous transition
    // is still running, take it over at its actual fractional position.
    final inFlight = (_dragPage - _dragPage.round()).abs() > .001;
    final anchor = inFlight ? _dragPage : _dragDownIndex.toDouble();
    _grabOffset = _dragStartX - (anchor + .5) * slot;
    _dragEngaged = false;
    _held = false;
    sectionDragPage.value = _dragPage;
  }

  void _dragUpdate(DragUpdateDetails details, int count) {
    if (!_dragging) return;
    if (count < 2) return;
    final rawX = details.localPosition.dx;
    if (!_dragEngaged) {
      if ((rawX - _dragStartX).abs() < _dragEngage) return;
      _dragEngaged = true;
    }
    final h = _dragDeadzone;
    var x = _dragFingerX;
    if (rawX > x + h) {
      x = rawX - h;
    } else if (rawX < x - h) {
      x = rawX + h;
    }
    if (x == _dragFingerX) return; // палец внутри мёртвой зоны — не двигаем
    _dragFingerX = x;
    final stoneW = _trackWidth / count;
    if (stoneW <= 0) return;
    // Bleed off the grab offset as we move across the next slot. Bound
    // the gain so even an interrupted long jump cannot invert direction.
    final travel = (x - _dragStartX).abs();
    final reach = stoneW + 1.6 * _grabOffset.abs();
    final t = (travel / reach).clamp(0.0, 1.0);
    x -= _grabOffset * (1 - t * t * (3 - 2 * t));
    // Тяга за КРАЙ рельса считается от ПОКОЙНЫХ центров крайних разделов
    // (stoneW/2 и trackWidth-stoneW/2), а не от 0 и trackWidth: раньше
    // растяжка у углов начиналась лишь при выносе камня ЗА пределы дорожки
    // («растягивается, только если сильно натянуть»). Теперь крайний раздел
    // «упирается в стену» и тянется, как только палец идёт дальше его
    // центра — растяжка видна ПОД пальцем, а не только на отпускании.
    final leftRest = stoneW / 2;
    final rightRest = _trackWidth - stoneW / 2;
    final over = x < leftRest
        ? x - leftRest
        : (x > rightRest ? x - rightRest : 0.0);
    // «Объём до конца»: тяга наливается весь ход пальца за край, поэтому
    // камень дышит на всю длину жеста. Нормированная доля (-0.9..0.9).
    _edgePull = (over / 90.0).clamp(-0.9, 0.9);
    // У края страница уже на пределе — sectionDragPage не меняется, и без
    // этого уведомления камень не перестроился бы (растяжка «замирала»).
    _edgePullNotifier.value = _edgePull;
    _dragPage = (x / stoneW - .5).clamp(0.0, count - 1.0);
    // Rebase once. Each subsequent pointer sample updates only the target,
    // without restarting the preview ticker or its easing curve.
    if (_previewIndex != null) _followPage(count);
    sectionDragPage.value = _dragPage;
    // Направление «резинки» НЕПРЕРЫВНОЕ (см. stretchDir в
    // _buildStoneRow): знак _edgePull — под пальцем, знак _releasePull
    // (затухающий по _edgeSettle) — в полёте.
    // Гистерезис переключения ближайшего раздела: удерживание пальца
    // на границе разделов (0.5 ± 0.08) не флудит хаптиками и не дергает экраны.
    int nearest = _dragNearest;
    if (nearest < 0) {
      nearest = _dragPage.round().clamp(0, count - 1);
    } else if (_dragPage > nearest + 0.58) {
      nearest = (_dragPage - 0.08).round().clamp(0, count - 1);
    } else if (_dragPage < nearest - 0.58) {
      nearest = (_dragPage + 0.08).round().clamp(0, count - 1);
    }
    if (nearest != _dragNearest) {
      _dragNearest = nearest;
      Haptics.light();
    }
  }

  void _dragEnd(int count) {
    if (!_dragging) return;
    _followPage(
      count,
      target: _dragEngaged ? _dragPage.round() : _dragDownIndex,
    );
    _dragging = false;
    if (!_dragEngaged) {
      // Горизонтальный распознаватель забрал касание, но порог тяги не
      // пройден — это тап с дрожанием пальца: открываем ячейку, по которой
      // коснулись, а не оставляем прежний раздел (отсюда и был уход
      // «с задачи на привычки»).
      _startEdgeSettle();
      sectionCurrentIndex.value = _dragDownIndex.clamp(0, count - 1).toInt();
      sectionDragPage.value = null;
      return;
    }
    // Волна НЕ фиксируется: она и так считается из живой позиции карусели,
    // поэтому при отпускании камень продолжает форму плавно, без рывка в
    // растянутое положение. Гасим только захваченную тягу за край.
    _startEdgeSettle();
    // Настоящая тяга (даже вернувшаяся к исходному разделу) отпускается
    // по ближайшему разделу под пальцем.
    // Haptic hysteresis is not a snap threshold. Use the same nearest
    // cell as the highlight so a release just past halfway never rebounds.
    final target = _dragPage.round().clamp(0, count - 1);
    // Сначала фиксируем целевой раздел, чтобы подписчики sectionDragPage.value = null
    // мягко довели карусель пружиной Home.
    sectionCurrentIndex.value = target;
    sectionDragPage.value = null;
  }

  void _dragCancel() {
    if (!_dragging) return;
    _followPage(sectionCount.value);
    _dragging = false;
    // Отмена (палец ушёл не по сценарию): то же гашение захваченной тяги.
    _startEdgeSettle();
    final count = sectionIconsFor(context).length;
    if (count > 1) {
      final target = sectionRailPage.value.round().clamp(0, count - 1);
      sectionCurrentIndex.value = target;
    }
    sectionDragPage.value = null;
  }

  /// «Расслабление» камня после отпускания пальца: захватываем текущую
  /// растяжку и плавно уводим её к нулю (220 мс, easeOut) — камень «сам
  /// отпускает» край, а не соскакивает. До этого было Timer + второй
  /// setState: двойная пересборка в один кадр дёргала камень вбок.
  void _startEdgeSettle() {
    if (!_dragging && _edgePull == 0) return;
    _releasePull = _edgePull;
    _edgeSettle
      ..stop()
      ..value = 0
      ..forward();
    _edgePull = 0;
    _edgePullNotifier.value = 0;
  }

  @override
  Widget build(BuildContext context) {
    if (sectionIconsFor(context).isEmpty) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;

    final colors = Theme.of(context).colorScheme;
    const shape = BorderRadius.horizontal(right: Radius.circular(28));
    final background = DecoratedBox(
      key: const ValueKey('section_background'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              colors.primary.withValues(alpha: dark ? .075 : .035),
              colors.surfaceContainerHigh,
            ),
            colors.surfaceContainer,
          ],
        ),
        borderRadius: shape,
        border: Border.all(
          color: colors.onSurface.withValues(alpha: .085),
          width: .8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .24 : .105),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
    );
    return SizedBox(
      height: kSectionDockHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: Listenable.merge([widget.progress, sectionCount]),
            // The moving selection must not repaint the dock shadow.
            child: RepaintBoundary(child: background),
            builder: (_, child) {
              final count = sectionCount.value.clamp(
                1,
                sectionIconBuilders.length,
              );
              var extent = 0.0;
              for (var i = 0; i < count; i++) {
                // Grow the rounded surface just ahead of its label.
                final t = _reveal(widget.progress.value, i, count);
                extent += 1 - (1 - t) * (1 - t) * (1 - t);
              }
              return FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: extent / count,
                child: child,
              );
            },
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              MediaQuery.paddingOf(context).left + 5,
              4,
              5,
              4,
            ),
            child: AnimatedBuilder(
              animation: Listenable.merge([sectionRcLeaving, sectionCount]),
              builder: (context, _) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  gestureSettings: const DeviceGestureSettings(touchSlop: 4),
                ),
                child: _buildStoneRow(context: context, dark: dark),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _enter(
    int index,
    int count,
    Widget content, {
    bool selection = false,
  }) {
    return AnimatedBuilder(
      animation: widget.progress,
      child: content,
      builder: (_, child) {
        final activeIndex = selection ? _position(count).round() : index;
        final t = _reveal(widget.progress.value, activeIndex, count);
        return Opacity(
          key: selection ? null : ValueKey('section_reveal_$index'),
          opacity: t,
          child: FractionalTranslation(
            translation: Offset((activeIndex == 0 ? -.17 : -.32) * (1 - t), 0),
            child: Transform.scale(scale: .68 + .32 * t, child: child),
          ),
        );
      },
    );
  }

  Widget _buildStoneRow({required BuildContext context, required bool dark}) {
    // Состав ячеек берём у Home ([sectionCount]), а не считаем сами: столько
    // же страниц в карусели — столько и ячеек. Своя арифметика расходилась с
    // каруселью, когда флаг «Проверки уезжают» застревал (см. [sectionCount]).
    // Подписи и значки читаем ЗДЕСЬ, а не в `build`: смену состава ловит
    // AnimatedBuilder ниже, и он пересобирает только эту строку — захваченный
    // снаружи список остался бы прежним.
    final icons = sectionIconsFor(context);
    final labels = sectionLabels(context);
    // Ячеек не больше, чем реально есть подписей и значков: застрявший на
    // «4» счётчик при выключенных «Проверках» больше не отжимает три
    // раздела влево, будто под четыре (владелец: «скукоживаются влево»).
    final natural = labels.length < icons.length ? labels.length : icons.length;
    final count = sectionCount.value.clamp(1, natural < 1 ? 1 : natural);
    final rowLabels = labels.length > count ? labels.sublist(0, count) : labels;
    // Раздел проверок, который уже выключен, но ещё уезжает: он гаснет
    // прозрачностью, а не пропадает кадром.
    final rcFading = !RealityCheckService().enabled && sectionRcLeaving.value;

    final colors = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: 1 / count,
            child: _DockPose(
              motion: _motion,
              matrix: (width) {
                final page = _position(count);
                final pull =
                    _edgePullNotifier.value +
                    _releasePull *
                        (1 - Curves.easeOutCubic.transform(_edgeSettle.value));
                final travel = Curves.easeInOutSine.transform(
                  (page - page.round()).abs() * 2,
                );
                final sx = 1 + .055 * travel - .075 * pull.abs();
                return Matrix4.identity()
                  ..translateByDouble(
                    width * (page + pull.sign * (1 - sx) / 2),
                    0,
                    0,
                    1,
                  )
                  ..scaleByDouble(sx, 1 - .04 * travel, 1, 1)
                  ..multiply(
                    _pose(Curves.easeInOutSine.transform(_pressure.value)),
                  );
              },
              child: _enter(
                0,
                count,
                DecoratedBox(
                  key: const ValueKey('section_selection'),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: dark ? .19 : .115),
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                selection: true,
              ),
            ),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.start,
          onHorizontalDragDown: (d) => _dragDownX = d.localPosition.dx,
          onHorizontalDragStart: (d) => _dragStart(d, count),
          onHorizontalDragUpdate: (d) => _dragUpdate(d, count),
          onHorizontalDragEnd: (_) => _dragEnd(count),
          onHorizontalDragCancel: _dragCancel,
          child: LayoutBuilder(
            builder: (context, box) {
              // Жест-дорожка = реальная ширина строки: по ней палец
              // переводится в долю карусели (см. [_trackWidth]).
              if (box.maxWidth > 0) _trackWidth = box.maxWidth;
              // Кегль ОДИН на все разделы и подобран под самый длинный
              // текст: при четырёх разделах («Будильники», «Привычки»,
              // «Задачи», «Проверки») прежние 12.5 не влезали в ячейку,
              // и подписи обрезались многоточием каждая по-своему —
              // выглядело как «тексты не выровнены». Теперь подписи
              // ужимаются целиком и стоят ровно.
              final fontSize = _stableFittedSize(
                rowLabels,
                count,
                box.maxWidth,
              );
              return Row(
                children: List.generate(count, (i) {
                  final label = i < rowLabels.length ? rowLabels[i] : '';
                  final fading = rcFading && i == count - 1;
                  return Expanded(
                    child: ValueListenableBuilder<int>(
                      valueListenable: sectionCurrentIndex,
                      builder: (_, selected, child) => Semantics(
                        button: true,
                        selected: selected.clamp(0, count - 1) == i,
                        label: label,
                        child: child,
                      ),
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: fading
                            ? null
                            : (event) => _down(event, i, count),
                        onPointerUp: (event) => _lift(event, count),
                        onPointerCancel: (event) => _lift(event, count),
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            splashColor: Colors.transparent,
                            highlightColor: Colors.transparent,
                            // Клик играет наша звуковая подложка ([Sounds]),
                            // а не InkWell: штатный Feedback.forTap не знает
                            // про тумблер «Звуки» и при включённых звуках
                            // давал ВТОРОЙ клик поверх нашего — таблетка
                            // щёлкала дважды.
                            enableFeedback: false,
                            overlayColor: const WidgetStatePropertyAll(
                              Colors.transparent,
                            ),
                            onTap: fading
                                ? null
                                : () {
                                    if (!mounted) return;
                                    // Тот же штатный клик, что у остальных
                                    // подтверждений (см. [Sounds]): тап по
                                    // разделу раньше отвечал только вибрацией,
                                    // поэтому при включённых звуках таблетка
                                    // оставалась единственным немым элементом.
                                    Sounds.click();
                                    Haptics.select();
                                    _settleForTap();
                                    sectionCurrentIndex.value = i;
                                    sectionTabTap.value++;
                                  },
                            child: _DockPose(
                              key: ValueKey('section_content_$i'),
                              motion: _weights[i],
                              matrix: (_) => _pose(_weights[i].value),
                              filterText: true,
                              child: _enter(
                                i,
                                count,
                                Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: _PillLabel(
                                      label: label,
                                      index: i,
                                      count: count,
                                      icon: i < icons.length ? icons[i] : null,
                                      fading: fading,
                                      fontSize: fontSize,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Кегль подписей с памятью: см. [_fittedSize].
  ///
  /// Ключ — состав подписей И ширина строки. Раньше ширина в ключ не входила,
  /// а рост кегля был запрещён «чтобы не скукоживалось». Из-за этого первый
  /// же узкий кадр (перезаход, начало layout, поворот) навсегда закреплял
  /// мелкий кегль: строка стояла «скукоженной» в левой половине экрана, даже
  /// когда ширины было вдоволь. Теперь кегль пересчитывается под реальную
  /// ширину, а сама ширина во время листания не анимируется — роста «на
  /// глазах» больше нет.
  double _stableFittedSize(List<String> labels, int count, double width) {
    // Ключ — состав подписей, их число и системный масштаб шрифта. ШИРИНА в
    // ключе не участвует: она приходит из `LayoutBuilder` и на первом кадре
    // после перезахода бывает нулевой или промежуточной, а каждая правка
    // ширины на волосок заново пересчитывала кегль. Именно так подписи
    // «на миг скукоживались» и расправлялись обратно.
    final key =
        '${labels.join('|')}#$count'
        '@${MediaQuery.textScalerOf(context).scale(100).round()}';
    // Ширины ещё нет (первый кадр, нулевой layout): отдаём последний
    // подобранный кегль, а не крупные 14 px.
    if (width <= 0 || count <= 0) return _fittedSize ?? 11.0;
    if (_fittedSize != null &&
        !sectionPillFitStale(
          key: key,
          cachedKey: _fittedKey,
          width: width,
          cachedWidth: _fittedWidth,
        )) {
      return _fittedSize!;
    }
    final next = _fittedFontSize(labels, count, width);
    _fittedKey = key;
    _fittedSize = next;
    _fittedWidth = width;
    return next;
  }

  /// Самый крупный кегль, при котором САМАЯ длинная подпись целиком влезает
  /// в свою ячейку. Один размер на все разделы — поэтому тексты всегда
  /// выровнены между собой.
  double _fittedFontSize(List<String> labels, int count, double width) {
    return sectionPillFittedSize(
      labels: labels,
      count: count,
      width: width,
      // Шрифт берём из темы, а не «по умолчанию»: у эксклюзивных тем
      // (IT-шник — Pixelify, Cyber, Новый год) подписи рисуются своим
      // шрифтом, и замер «голым» TextStyle мерил не тот шрифт. Кегль
      // выходил крупнее, чем влезает, и `FittedBox` поджимал самую длинную
      // подпись — «разделы скукоживаются».
      baseStyle: DefaultTextStyle.of(context).style,
      scaler: MediaQuery.textScalerOf(context),
    );
  }
}

/// Подбор кегля подписей таблетки под ширину ячейки.
///
/// Вынесен из состояния виджета чистой функцией: правило («один кегль на все
/// подписи, самый крупный из влезающих») проверяется тестом без виджетов.
double sectionPillFittedSize({
  required List<String> labels,
  required int count,
  required double width,
  required TextStyle baseStyle,
  required TextScaler scaler,
}) {
  if (labels.isEmpty || count <= 0 || width <= 0) return 15.0;
  // Сколько ширины ячейки реально достаётся содержимому: набивка 4+4,
  // значок 13.5 и зазор 3.5. Запас обязан совпадать с реальной геометрией:
  // если бюджет шире, подпись выбирает кегль, при котором она в ячейку НЕ
  // влезает, и `FittedBox` поджимает её целиком — самая длинная подпись
  // выглядит мельче соседних («разделы скукоживаются»).
  final cell = width / count - 9;
  for (final size in const [12.0, 11.5, 11.0]) {
    final style = baseStyle.copyWith(
      fontSize: size,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
    );
    var fits = true;
    for (final label in labels) {
      final tp = TextPainter(
        text: TextSpan(text: label, style: style),
        maxLines: 1,
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      if (tp.width > cell) {
        fits = false;
        break;
      }
    }
    if (fits) return size;
  }
  // Ниже 11 кегль не опускаем: на 10 подписи разделов заметно мельче
  // времени в карточках и читаются «скукоженными» даже когда влезают.
  // Лучше лёгкое многоточие у самой длинной подписи, чем мелкая строка.
  return 11.0;
}

/// Горит ли подпись [index] при дробной странице карусели [page].
///
/// Ровно ОДИН раздел: ближайший к текущей позиции. Раньше здесь считалась
/// доля близости, и в середине пути (page ≈ 0.5) подсвеченными оказывались
/// сразу два соседа — владелец видел «две красные подписи разом», пока
/// держал палец и листал. Плавность при смене раздела даёт кросс-фейд
/// контроллера подписи, а не одновременное горение.
double sectionPillGlow(double page, int index, int count) {
  if (count <= 1) return 1.0;
  if (!page.isFinite) return index == 0 ? 1.0 : 0.0;
  final nearest = page.clamp(0.0, (count - 1).toDouble()).round();
  return nearest == index ? 1.0 : 0.0;
}

/// Подпись раздела с ПОЗДНИМ выделением и своим значком слева.
///
/// Раньше красноватый тон считался прямо из позиции карусели в родителе и
/// менялся тем же кадром, что и палец, а строка разделов пересобиралась на
/// каждом тике листания. Теперь каждое слово само слушает [sectionRailPage]
/// и тянется к новой яркости кросс-фейдом (см. _ctrl): выделение приходит
/// СЛЕДОМ за выбором, не мигает при серии тапов, и листание не пере-раскладывает
/// остальные подписи.
class _PillLabel extends StatefulWidget {
  final String label;
  final int index;
  final int count;
  final SectionIconBuilder? icon;
  final bool fading;
  final double fontSize;

  const _PillLabel({
    required this.label,
    required this.index,
    required this.count,
    required this.icon,
    required this.fading,
    required this.fontSize,
  });

  @override
  State<_PillLabel> createState() => _PillLabelState();
}

class _PillLabelState extends State<_PillLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    // 300 мс: переключение текста отзывается сразу («чуть быстрее»), но
    // всё ещё кросс-фейдом, а не кадром — 640/1100 мс читались как
    // «текст думает».
    duration: const Duration(milliseconds: 300),
    value: 1,
  );
  // Repaint just the active artwork and caption instead of rebuilding
  // both vector icons and their painters on every cross-fade tick.
  late final _glow = Animation<double>.fromValueListenable(
    _ctrl,
    transformer: (_) => _value.clamp(0.0, 1.0),
  );
  late double _from = _target();
  late double _to = _target();

  /// «Своё» ли слово для текущей позиции карусели: 1 — выбранный раздел,
  /// 0 — любой другой. Раньше здесь считалась ДОЛЯ близости, и в середине
  /// пути (page ≈ 0.5) горели сразу два соседа — при удержании пальца и
  /// листании владелец видел две подсвеченные подписи одновременно.
  /// Теперь горит РОВНО ближайший раздел; переезд подсветки ведёт кросс-фейд
  /// контроллера, поэтому смена читается плавно, а не кадром.
  double _target() {
    // Дальний тап: капсула едет через соседние разделы, но подсветка
    // переключается один раз, на середине пути — как при обычном
    // переключении на следующий раздел, а не перебором всех по дороге.
    final jump = sectionPillJump.value;
    if (jump != null) {
      final active = jump.t < 0.5 ? jump.from : jump.to;
      return active == widget.index ? 1.0 : 0.0;
    }
    final raw = sectionDragPage.value ?? sectionRailPage.value;
    return sectionPillGlow(raw, widget.index, widget.count);
  }

  @override
  void initState() {
    super.initState();
    sectionRailPage.addListener(_syncGlow);
    sectionDragPage.addListener(_syncGlow);
    sectionPillJump.addListener(_syncGlow);
  }

  @override
  void didUpdateWidget(covariant _PillLabel old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index || old.count != widget.count) _syncGlow();
  }

  /// Порог 0.02: при драге цель приходит каждый кадр, и раньше каждая
  /// такая мелочь перезапускала анимацию — цвет «дрожал» и догонял рывками.
  /// Цель обновляем ВСЕГДА, иначе при серии быстрых переключений _to
  /// «застревал» и выбранная подпись оставалась красной навсегда.
  void _syncGlow() {
    if (!mounted) return;
    final target = _target();
    if ((target - _to).abs() < 0.02) {
      if (!_ctrl.isAnimating) {
        _from = target;
        _to = target;
      }
      return;
    }
    _from = _value;
    _to = target;
    // Длительность НЕ трогаем: смена её на каждом кадре постоянно
    // перезапускала контроллер, и цвет подписи шёл рваными шагами.
    _ctrl.forward(from: 0);
  }

  double get _value {
    final t = Curves.easeOutCubic.transform(_ctrl.value);
    return _from + (_to - _from) * t;
  }

  @override
  void dispose() {
    sectionRailPage.removeListener(_syncGlow);
    sectionDragPage.removeListener(_syncGlow);
    sectionPillJump.removeListener(_syncGlow);
    _ctrl.dispose();
    super.dispose();
  }

  /// Значок слева от подписи: маленький, полупрозрачно-красный, у каждого
  /// раздела свой (см. [sectionIconBuilders]). У выбранного раздела он
  /// краснеет вместе с текстом — тем же кросс-фейдом, поэтому значок и
  /// подпись всегда «одного цвета».
  Widget _buildIcon(BuildContext context) {
    final builder = widget.icon;
    if (builder == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final idle = colors.onSurfaceVariant;
    final active = colors.primary;
    Widget icon(Color color) =>
        builder(context, size: 21, color: color, strokeWidth: 1.8);
    return Stack(
      children: [
        icon(idle),
        FadeTransition(opacity: _glow, child: icon(active)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // ДВА статичных Text друг над другом и кросс-фейд прозрачностью.
    // Раньше цвет и начертание интерполировались в кадре, и каждый кадр
    // создавал новый TextStyle — Flutter пере-раскладывал текст всех пяти
    // подписей, из-за чего переключение «лагало», а цвет шёл рывками.
    // Здесь раскладка постоянна: анимируется только альфа верхнего слоя.
    final baseStyle = TextStyle(
      fontSize: widget.fontSize,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      height: 1.08,
      letterSpacing: -0.2,
    );
    final activeStyle = baseStyle.copyWith(
      color: Theme.of(context).colorScheme.primary,
    );
    return AnimatedOpacity(
      // Раздел проверок, который только что выключили, гаснет на месте:
      // список при этом ещё прежний, поэтому подпись не выдёргивается
      // кадром и соседи не прыгают.
      opacity: widget.fading ? 0.0 : 1.0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      // Fit the caption independently so long translations don't shrink
      // their icons or move the other tabs.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            key: ValueKey('section_icon_${widget.index}'),
            height: 22,
            child: Center(widthFactor: 1, child: _buildIcon(context)),
          ),
          const SizedBox(height: 2),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: baseStyle,
                  ),
                  // Текст верхнего слоя собран ОДИН раз и приходит в
                  // `child`: иначе каждый кадр кросс-фейда создавал новый
                  // Text/TextSpan, и Flutter заново раскладывал подпись —
                  // ровно то, чего этот файл старается избегать.
                  FadeTransition(
                    opacity: _glow,
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: activeStyle,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Listen at the render layer. Moving the highlight or tilting the two
/// adjacent cells needs a transform change, not a widget build or layout.
class _DockPose extends SingleChildRenderObjectWidget {
  const _DockPose({
    super.key,
    required this.motion,
    required this.matrix,
    required super.child,
    this.filterText = false,
  });
  final Listenable motion;
  final Matrix4 Function(double width) matrix;
  final bool filterText;

  @override
  _RenderDockPose createRenderObject(BuildContext context) =>
      _RenderDockPose(this);

  @override
  void updateRenderObject(BuildContext context, _RenderDockPose renderObject) {
    renderObject.configure(this);
  }
}

class _RenderDockPose extends RenderTransform {
  _RenderDockPose(this._config)
    : super(
        transform: Matrix4.identity(),
        alignment: Alignment.center,
        transformHitTests: false,
      );
  _DockPose _config;

  void configure(_DockPose next) {
    if (attached && next.motion != _config.motion) {
      _config.motion.removeListener(_sync);
      next.motion.addListener(_sync);
    }
    _config = next;
    _sync();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _config.motion.addListener(_sync);
    _sync();
  }

  @override
  void detach() {
    _config.motion.removeListener(_sync);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _sync();
  }

  void _sync() {
    if (!hasSize) return;
    final pose = _config.matrix(size.width);
    transform = pose;
    filterQuality = _config.filterText && !pose.isIdentity()
        ? FilterQuality.low
        : null;
  }
}
