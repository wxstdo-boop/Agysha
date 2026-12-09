import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../services/haptics.dart';
import '../services/reality_check_service.dart';
import '../services/sounds.dart';
import '../widgets/animated_fab_row.dart' show sectionPillVisible;
import '../widgets/icons/agysha_icons.dart';
import '../widgets/press_scale.dart';

/// Занимаемая таблеткой высота (отступы 4 + капсула 54 + отступ 6).
/// Таблетка лежит в Stack НАД PageView, поэтому каждый экран-раздел
/// резервирует столько же сверху своего скролла: тогда в покое список
/// начинается под таблеткой, а при прокрутке уходит ПОД стекло.
const double kSectionPillSlotHeight = 64;

/// edgeOffset для RefreshIndicator разделов: кружок (40 px) в покое стоит
/// нижним краем вытягивания под капсулой, а при потягивании ВЫЕЗЖАЕТ ИЗ-ПОД
/// таблетки, а не появляется за ней.
///
/// Позиция круга в Material: низ = edgeOffset + sizeFactor*(displacement+40).
/// При sizeFactor=1 верх круга = edgeOffset + displacement (40) — поэтому
/// edgeOffset = 58 (низ капсулы) - 40 = 18. Увеличили на 6 px, чтобы кружок
/// не налезал на обводку капсулы и не выглядел «слишком высоко».
const double kSectionRefreshEdgeOffset = kSectionPillSlotHeight - 6 - 34;

/// Верхний «запретный пояс» для плавающего окошка Ады: статус-бар + шапка +
/// таблетка разделов.
///
/// Окошко Ады — always-on-top поверхность (на Android системный оверлей, на
/// web слой поверх всех экранов), поэтому оно затирает таблетку и её
/// «Полезные/Вредные»: при перетаскивании вверх Ада «залезала» на категории.
/// Пояс считает её НУЛЕВОЙ верхней границей — выше окошко не пускаем ни
/// драгом, ни дрейфом.
double adaTopKeepout(double statusBarHeight) =>
    statusBarHeight + kToolbarHeight + kSectionPillSlotHeight;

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

/// Обёртка таблетки: плавно убирает её вверх при прокрутке вниз и
/// возвращает при долистывании до верха.
///
/// Слушает [sectionPillVisible] (его пишет [FabScrollListener] каждого
/// раздела). Скрытие — мягкий подъём + затухание, а не резкое исчезновение:
/// таблетка «уезжает» вверх вместе с контентом, поэтому прокрутка читается
/// одним движением. Обратно приезжает тем же путём — «закрывается в скролле»
/// и раскрывается симметрично.
///
/// Сдвиг идёт по Transform, а не по высоте слота: layout не пересобирается,
/// скролл-контент разделов не дёргается. Когда таблетка скрыта, она не
/// ловит касания — жест уходит списку.
class SectionPillHost extends StatefulWidget {
  const SectionPillHost({super.key});

  @override
  State<SectionPillHost> createState() => _SectionPillHostState();
}

class _SectionPillHostState extends State<SectionPillHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    sectionPillVisible.addListener(_sync);
    _sync();
  }

  @override
  void dispose() {
    sectionPillVisible.removeListener(_sync);
    _ctrl.dispose();
    super.dispose();
  }

  void _sync() {
    if (!mounted) return;
    if (sectionPillVisible.value) {
      _ctrl.forward();
    } else {
      _ctrl.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_ctrl.value);
        // Таблетка ОСТАЁТСЯ в дереве и держит высоту слота: контент разделов
        // не перекладывается, а список, живущий под ней, не «прыгает» при
        // возврате. При opacity 0 Flutter не рисует ребёнка вовсе
        // (RenderOpacity выходит до paint), так что скрытая таблетка
        // бесплатна по GPU.
        return IgnorePointer(
          ignoring: t < 0.5,
          child: Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, -(1 - t) * kSectionPillSlotHeight),
              child: child,
            ),
          ),
        );
      },
      child: const RepaintBoundary(child: SectionPill()),
    );
  }
}

/// Единая объемная капсула разделов. Названия доступны только в тултипах
/// (показываются НАД таблеткой — иначе прячутся за пальцем), визуально —
/// только иконки в гео-фигурах.
class SectionPill extends StatefulWidget {
  const SectionPill({super.key});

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

  /// «Расслабление» после отпускания: один контроллер, 220 мс, easeOut.
  /// Никаких Timer'ов и второго setState.
  late final AnimationController _edgeSettle;

  /// Куда палец увёл камень (дробная страница).
  double _dragPage = 0;
  double _dragGrabOffset = 0;

  /// Последняя «принятая» X-координата пальца (px по дорожке). Дедзона:
  /// микросдвиги меньше [_dragDeadzone] игнорируются, поэтому дрожание руки
  /// при удержании не двигает карусель.
  double _dragFingerX = 0;

  /// Дедзона пальца, px по дорожке таблетки (~304 px). На дорожке камень
  /// занимает 1/4, а на экране — целую страницу (~1080 px), поэтому даже
  /// 1 px дрожания пальца даёт ~4 px хода экрана. 3 px глушат дрожание руки,
  /// но осознанный сдвиг проходят почти без задержки.
  static const double _dragDeadzone = 3.0;

  /// Ближайший раздел на прошлом кадре — по нему звучит хаптик, когда палец
  /// пересекает границу раздела.
  int _dragNearest = -1;

  /// Совокупный ход пальца от касания и признак «тяга реально началась».
  ///
  /// `onHorizontalDragStart` у Flutter срабатывает уже после ~18 px touch
  /// slop, но палец при обычном зажатии раздела успевает сместиться на
  /// десятки пикселей по диагонали — карусель вставала под палец и на
  /// отпускании «прыгала» на соседний раздел (владелец: «экран дёргает на
  /// другой раздел»). Теперь до [_dragEngage] px хода карусель не двигается
  /// вовсе, а короткий жест отпускается как зажатие: раздел остаётся тот же.
  double _dragTravel = 0;
  bool _dragEngaged = false;
  static const double _dragEngage = 20.0;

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
    _edgeSettle =
        AnimationController(
          vsync: this,
          // 320 мс: гармоничный возврат растяжки на краях, синхронный с доводкой разделов
          duration: const Duration(milliseconds: 320),
        )..addStatusListener((status) {
          // Сбрасываем захваченную тягу ТОЛЬКО когда «расслабление» реально
          // отыграно (completed) или отменено (dismissed).
          //
          // `_releasePull = 0` ВНЕ условия срабатывал бы на КАЖДОЙ смене
          // статуса, включая `forward`, а `forward` наступает ровно в кадр
          // отпускания (см. _startEdgeSettle): захваченная тяга обнулилась бы
          // мгновенно, и форма камня в тот же кадр схлопнулась бы с полной
          // растяжки до одной волны — резкий возврат формы при отпускании.
          if (status == AnimationStatus.completed ||
              status == AnimationStatus.dismissed) {}
        });
  }

  /// Тап по подписи приходит в момент, когда жестовая арена могла уронить
  /// тягу «на полпути» (быстрые тапы, отпускание над подписью): тогда камень
  /// оставался растянутым, а [sectionDragPage] — висеть ненулевой, и Home
  /// держал карусель «под пальцем». Внешне это и есть «фон заелся навсегда,
  /// таблетки перестали работать». Тап — всегда точка «всё в покое».
  void _settleForTap() {
    if (!_dragging && sectionDragPage.value != null) {
      sectionDragPage.value = null;
    }
    _edgePull = 0;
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
    _edgeSettle.dispose();
    _edgePullNotifier.dispose();
    // Экран мог закрыться прямо во время тяги — не оставляем Home с
    // висящей ненулевой страницей.
    if (_dragging) sectionDragPage.value = null;
    super.dispose();
  }

  void _dragStart(DragStartDetails details, int count) {
    if (count < 2) return;
    _dragging = true;
    // Новый жест отменяет «расслабление» предыдущего: камень, ещё
    // растянутый старой тягой, не должен прыгать в ноль по-своему.
    _edgeSettle.stop();
    _edgeSettle.value = 0;
    _edgePull = 0;
    _edgePullNotifier.value = 0;

    _dragPage = sectionRailPage.value
        .clamp(0.0, (count - 1).toDouble())
        .toDouble();
    // Камень стартует ровно с позиции пальца — без рывка на захват.
    // Камень занимает 1/count дорожки и стоит НЕ по центру слота, а с
    // отступами по краям: его центр при page=0 равен halfStone, при
    // page=last — trackWidth-halfStone. Формула
    // `page/(count-1)*trackWidth` считала бы камень точкой на краю трека,
    // и в момент касания он «прыгал» бы на половину своей ширины. Считаем
    // центр честно и запоминаем смещение пальца относительно него.
    final stoneW = _trackWidth / count;
    final span = _trackWidth - stoneW;
    final stoneCenter = span <= 0
        ? _trackWidth / 2
        : (_dragPage / (count - 1)) * span + stoneW / 2;
    _dragGrabOffset = stoneCenter - details.localPosition.dx;
    // Стартовая точка дедзоны — фактический палец (с учётом захвата).
    _dragFingerX = details.localPosition.dx + _dragGrabOffset;
    _dragNearest = _dragPage.round();
    _dragDownIndex = _trackWidth <= 0
        ? _dragPage.round().clamp(0, count - 1).toInt()
        : (_dragDownX / _trackWidth * count)
              .floor()
              .clamp(0, count - 1)
              .toInt();
    _dragTravel = 0;
    _dragEngaged = false;
    sectionDragPage.value = _dragPage;
    // Отдача ячеек на время тяги выключается (enabled: !_dragging); раньше
    // это приходило из пересборки на каждом тике sectionDragPage.
    if (mounted) setState(() {});
  }

  void _dragUpdate(DragUpdateDetails details, int count) {
    if (!_dragging) return;
    if (count < 2) return;
    // Ход от касания: пока он меньше порога, жест считается зажатием, а не
    // тягой — иначе тап с естественным смещением пальца уводил карусель.
    _dragTravel += details.delta.dx.abs() + details.delta.dy.abs();
    if (!_dragEngaged) {
      if (_dragTravel < _dragEngage) return;
      _dragEngaged = true;
      sectionDragPage.value = _dragPage;
    }
    // ПОЗИЦИОННЫЙ скраббер, как выбор приоритета: палец задаёт ЦЕНТР
    // камня, а не долю «от края до края». Камень едет ровно под пальцем.
    //
    // Почему не «дельта пикселей»: палец делился на ширину слота таблетки
    // (~74 px), а карусель ехала на `доля × ширину СТРАНИЦЫ` (~1080 px) —
    // 74 px движения уносили контент на целый экран, и движение читалось
    // рывком «не в ту сторону». Здесь жест и содержимое живут в одних долях.
    final rawX = details.localPosition.dx + _dragGrabOffset;
    // Дедзона-ПОЛОСА (не «прыжок на весь шаг»): принятая точка идёт за
    // пальцем с постоянным отступом [_dragDeadzone] в сторону движения.
    // Раньше `_dragFingerX = rawX` перезаписывал точку целиком, и цель
    // обновлялась раз в 3 px ДИСКРЕТНЫМИ ступеньками — на медленной тяге
    // камень и экраны шли «лесенкой» (дёргано, неравномерная скорость).
    // Полоса даёт 1:1-следование после первых 3 px, а микродрожание пальца
    // меньше зоны не двигает цель вовсе (удержание не «дёргает» экраны).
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
    final span = _trackWidth - stoneW;
    final frac = span <= 0
        ? 0.0
        : ((x - stoneW / 2) / span).clamp(0.0, 1.0).toDouble();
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
    // Палец задаёт позицию камня (точная доля по дорожке), она пишется в
    // [sectionDragPage] НАПРЯМУЮ: палец уже прошёл дедзону, сглаживать
    // больше нечего. Каждый лишний слой запаздывания только отставал от
    // пальца и в конце «догонял» скачком. Экран, запертый к этому каналу
    // 1:1, едет РОВНО под пальцем без лага.
    _dragPage = (frac * (count - 1)).clamp(0.0, (count - 1).toDouble());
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
    _dragging = false;
    if (!_dragEngaged) {
      // Горизонтальный распознаватель забрал касание, но порог тяги не
      // пройден — это тап с дрожанием пальца: открываем ячейку, по которой
      // коснулись, а не оставляем прежний раздел (отсюда и был уход
      // «с задачи на привычки»).
      if (mounted) setState(() {});
      _startEdgeSettle();
      sectionCurrentIndex.value = _dragDownIndex.clamp(0, count - 1).toInt();
      sectionDragPage.value = null;
      return;
    }
    if (mounted) setState(() {});
    // Волна НЕ фиксируется: она и так считается из живой позиции карусели,
    // поэтому при отпускании камень продолжает форму плавно, без рывка в
    // растянутое положение. Гасим только захваченную тягу за край.
    _startEdgeSettle();
    // Настоящая тяга (даже вернувшаяся к исходному разделу) отпускается
    // по ближайшему разделу под пальцем.
    final target = _dragNearest.clamp(0, count - 1).toInt();
    // Сначала фиксируем целевой раздел, чтобы подписчики sectionDragPage.value = null
    // мягко довели карусель пружиной Home.
    sectionCurrentIndex.value = target;
    sectionDragPage.value = null;
  }

  void _dragCancel() {
    if (!_dragging) return;
    _dragging = false;
    if (mounted) setState(() {});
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
    // Постоянного камня больше нет: тяга за край и её расслабление были
    // нужны только его растяжке. Гасим уведомление, чтобы Home вернул
    // карусель из состояния «под пальцем».
    if (!_dragging && _edgePull == 0) return;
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

    // Таблетка разделов без фонов: полупрозрачные тексты разделов
    // и плавно скользящая яркая красная плашка-индикатор выбранного раздела.
    return Padding(
      // Таблетка в Home чуть выше (под AppBar), компактный отступ.
      // Отступ 16 — тот же, что у карточек разделов: таблетка стоит ровно
      // по краям контента, а не уже него.
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Center(
        // Ширина — вся доступная, без «магических» 336/372 px: при трёх и
        // четырёх разделах ячейки получаются одинаковыми, подписи не жмутся
        // вразнобой, а таблетка совпадает по краям с карточками.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return SizedBox(
              width: width,
              height: 54,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: ClipRRect(
                  clipBehavior: Clip.antiAlias,
                  borderRadius: BorderRadius.circular(21),
                  child: AnimatedBuilder(
                    // ЕДИНЫЙ слушатель на смену выбранного раздела и на
                    // исчезновение «Проверок». Позицию карусели таблетка
                    // больше не читает: каждое слово само следит за
                    // sectionRailPage и перекрашивается кросс-фейдом внутри
                    // себя (см. _PillLabel), поэтому листание не пересобирает
                    // всю строку и не пере-раскладывает все подписи.
                    animation: Listenable.merge([
                      sectionCurrentIndex,
                      sectionRcLeaving,
                      sectionCount,
                    ]),
                    builder: (context, _) =>
                        _buildStoneRow(context: context, dark: dark),
                  ),
                ),
              ),
            );
          },
        ),
      ),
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
    // Выбранный раздел — тот, куда переключились. Дробную позицию карусели
    // строка больше не читает: она приходила каждый кадр листания и гнала
    // полную пересборку Row со всеми подписями (на этом и подтормаживало
    // в конце доводки). Теперь каждое слово само кросс-фейдит свой тон.
    final selectedIndex = sectionCurrentIndex.value.clamp(0, count - 1);
    // Раздел проверок, который уже выключен, но ещё уезжает: он гаснет
    // прозрачностью, а не пропадает кадром.
    final rcFading = !RealityCheckService().enabled && sectionRcLeaving.value;

    // Постоянной подложки-камня здесь БОЛЬШЕ НЕТ: разделы живут обычным
    // полупрозрачным текстом, а плашка вспыхивает только под пальцем
    // (pressTint ниже) и мягко растворяется после отпускания. Выбранный
    // раздел по-прежнему выдаёт красноватая подпись — этого достаточно,
    // а постоянный камень конкурировал с контентом и «пропадал» кадром
    // на Impeller при серии тапов.
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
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
                  final isSelected = selectedIndex == i;
                  final fading = rcFading && i == count - 1;
                  // Обычный текст — заметно полупрозрачный, чтобы читался как
                  // тихий фон, а не как конкурирующие с контентом подписи.
                  // Выделение — мягкий красный той же «тихой» насыщенности:
                  // полный 0xFFFF453A на мелком кегле резал глаза, особенно
                  // вечером, поэтому цвет спокойнее и без свечения-блика.
                  return Expanded(
                    child: Semantics(
                      button: true,
                      selected: isSelected,
                      label: label,
                      // Отдача оборачивает ВСЮ ячейку раздела, а не один текст:
                      // под пальцем мягко сжимается и фоновая подсветка (рябь
                      // InkWell + подложка отдачи), а не только буквы. Раньше
                      // фон оставался на месте и нажатие читалось «наполовину».
                      child: PressScale(
                        enabled: !_dragging && !fading,
                        // Лёгкое уменьшение под пальцем: владелец просил
                        // отдачу-сжатие, а не только красную плашку. 0.955 —
                        // около 1.5 px на ячейке: палец чувствует отклик,
                        // а подпись не читается «съёхавшейся» (прежние 0.965
                        // на четырёх разделах выглядели как смена кегля).
                        pressedScale: 0.955,
                        // Отдача под пальцем: мягкая красная плашка на всю
                        // ячейку раздела. Она живёт ТОЛЬКО пока палец лежит
                        // (PressScale ведёт её кривой 220 мс) и растворяется
                        // следом за отпусканием. Постоянной подложки нет.
                        pressTint: const Color(0xFFFF453A),
                        pressTintStrength: dark ? 0.13 : 0.10,
                        pressTintRadius: BorderRadius.circular(18),
                        enableTilt: true,
                        // Наклон ячейки — только в глубину: боковой поворот
                        // на узкой ячейке читался как «разделы скукоживаются,
                        // съезжают влево и возвращаются». Глубина остаётся,
                        // отдача под пальцем та же.
                        tiltDepthOnly: true,
                        maxTiltAngle: 0.07,
                        // Быстрые повторные тапы должны снова показывать
                        // отдачу: общий для кнопок 150-мс повторный мёртвый
                        // интервал здесь читался как «подложка пропала после
                        // пары нажатий».
                        repeatGuard: Duration.zero,
                        // Если pointer-up потеряется при быстрых тапах и
                        // переключениях, плашка снимется сама: раньше она
                        // иногда «заедала» нажатой навсегда.
                        maxPressDuration: const Duration(milliseconds: 1600),
                        // Вдавливание 240 мс, возврат 320 мс. Возврат был
                        // 760 мс (ради медленного растворения плашки), но с
                        // масштабом это читалось «съёжилась и долго
                        // расползается»: пружина отдачи обязана вернуться
                        // быстрее, чем палец успевает оторваться.
                        duration: const Duration(milliseconds: 240),
                        releaseDuration: const Duration(milliseconds: 320),
                        releaseCurve: Curves.easeOutCubic,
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
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 6,
                                ),
                                child: _PillLabel(
                                  label: label,
                                  index: i,
                                  count: count,
                                  icon: i < icons.length ? icons[i] : null,
                                  fading: fading,
                                  dark: dark,
                                  fontSize: fontSize,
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
  final cell = width / count - 25;
  for (final size in const [
    15.0,
    14.5,
    14.0,
    13.5,
    13.0,
    12.5,
    12.0,
    11.5,
    11.0,
  ]) {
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
  final bool dark;
  final double fontSize;

  const _PillLabel({
    required this.label,
    required this.index,
    required this.count,
    required this.icon,
    required this.fading,
    required this.dark,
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
    final idle = const Color(
      0xFFFF453A,
    ).withValues(alpha: widget.dark ? 0.34 : 0.38);
    final active = const Color(0xFFFF453A).withValues(alpha: 0.72);
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) => builder(
        context,
        // 13.5 вместо 11.5: значки разделов просили «чуть больше» — на
        // прежнем размере они читались как точка рядом с подписью.
        size: 13.5,
        color: Color.lerp(idle, active, _value.clamp(0.0, 1.0)),
        strokeWidth: 1.35,
      ),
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
      color: widget.dark
          ? Colors.white.withValues(alpha: 0.30)
          : Colors.black.withValues(alpha: 0.32),
      letterSpacing: -0.2,
    );
    final activeStyle = baseStyle.copyWith(
      color: const Color(0xFFFF453A).withValues(alpha: 0.66),
    );
    return AnimatedOpacity(
      // Раздел проверок, который только что выключили, гаснет на месте:
      // список при этом ещё прежний, поэтому подпись не выдёргивается
      // кадром и соседи не прыгают.
      opacity: widget.fading ? 0.0 : 1.0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      child: RepaintBoundary(
        // Страховка кегля: если подпись всё-таки на пару пикселей шире ячейки
        // (крупный системный шрифт, узкий экран), она мягко уменьшается ЦЕЛИКОМ,
        // а не превращается в «Будиль…». Оба слоя — одна и та же строка, так
        // что масштаб у них общий и кросс-фейд не «прыгает».
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildIcon(context),
              if (widget.icon != null) const SizedBox(width: 3.5),
              Stack(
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
                  AnimatedBuilder(
                    animation: _ctrl,
                    builder: (context, child) =>
                        Opacity(opacity: _value.clamp(0.0, 1.0), child: child),
                    // Готовый слой: глифы растеризуются ОДИН раз, а кросс-фейд
                    // лишь меняет прозрачность готового растра. Без границы
                    // `Opacity` каждый кадр перерисовывал текст заново — на
                    // слабом GPU это ровно тот подлаг, что читался на финише
                    // перехода между разделами.
                    child: RepaintBoundary(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: activeStyle,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
