import '../utils/motion_prefs.dart';

import 'package:flutter/gestures.dart'
    show
        DelayedMultiDragGestureRecognizer,
        Drag,
        DragEndDetails,
        DragUpdateDetails,
        GestureMultiDragStartCallback,
        MultiDragGestureRecognizer;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:async';

import '../services/haptics.dart';
import '../services/sounds.dart';
import '../models/task.dart';
import '../services/task_service.dart';
import '../services/ai_guide_service.dart';
import '../services/settings_service.dart';
import '../l10n/translations.dart';
import '../l10n/locale_provider.dart';
import '../utils/context_menu.dart';
import '../utils/markdown_text.dart' show sanitizeTextForWrap;
import '../widgets/card_title_actions.dart';
import '../widgets/swipe_to_delete.dart';
import '../utils/page_transitions.dart';
import '../utils/snackbar.dart';
import '../utils/wide_dash_formatter.dart';
import '../utils/wide_dash_controller.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../widgets/animated_strike_text.dart';
import '../widgets/strike_style.dart';
import '../widgets/animated_fab_row.dart';
import '../widgets/sliding_picker.dart';
import '../widgets/smooth_char_counter.dart';
import '../widgets/smooth_typing.dart';
import '../widgets/premium_empty_state.dart';
import '../utils/section_tints.dart';
import '../widgets/section_pill.dart'
    show
        kSectionTopInset,
        sectionBottomInset,
        kSectionRefreshEdgeOffset,
        sectionCurrentIndex,
        sectionDragPage;
import 'add_task_screen.dart';
import '../widgets/agysha_confirm_dialog.dart';
import '../widgets/smooth_caret.dart';

class TasksScreen extends StatefulWidget {
  /// Персональный notifier скролла раздела (см. AlarmsScreen).
  final ValueNotifier<double>? scrollOffset;

  /// Индекс этого раздела в PageView — ключ в sectionOffsetByPage.
  final int pillIndex;
  const TasksScreen({super.key, this.scrollOffset, this.pillIndex = 0});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen>
    with
        WidgetsBindingObserver,
        AutomaticKeepAliveClientMixin,
        TickerProviderStateMixin {
  @override
  bool get wantKeepAlive => true;
  final _service = TaskService();
  bool _skipNativeTaskEdgeScroll = false;

  void _updateTaskDrag(VoidCallback update) {
    // Limit this to the synchronous Flutter drag callback. Layout still
    // sees scrollable physics while the custom edge motion changes extents.
    _skipNativeTaskEdgeScroll = true;
    try {
      update();
    } finally {
      _skipNativeTaskEdgeScroll = false;
    }
  }

  String _filter = '';
  String _selectedCategory = '';

  // Данные ещё не загружены: показываем пустоту вместо кадра пустого
  // состояния, который при старте сменялся списком — читалось как мигание.
  bool _loaded = false;

  // Fade the slivers as a group rather than translating each row by a
  // percentage of its height. Tall rows and short rows share one motion.
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 270),
    reverseDuration: const Duration(milliseconds: 145),
    value: 1,
  );
  late final Animation<double> _categoryFade = Tween<double>(
    begin: 0,
    end: 1,
  ).animate(CurveTween(curve: Curves.easeInOutSine).animate(_reveal));

  /// Плавное «рождение» архивной полки: пока выполнена хотя бы одна задача,
  /// внизу появляется заголовок «Архивные» и воздух. Без анимации это был бы
  /// резкий «щелчок» раскладки (список мгновенно разъезжается). Анимируем
  /// появление полки: заголовок и её список мягко проявляются, а сдвиг
  /// компенсирует [SizeTransition] в шапке — соседние карточки не прыгают.
  late final AnimationController _splitReveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    value: 1,
  );
  // easeInOutCubic: нулевая скорость на обоих концах — полка и раскрывается,
  // и сворачивается без «толчка» в первом/последнем кадре.
  late final Animation<double> _splitFade = CurvedAnimation(
    parent: _splitReveal,
    curve: Curves.easeInOutCubic,
  );

  /// «Опускание» только что выполненной задачи: карточка мягко съезжает
  /// вниз (в архивную полку) и проявляется. Так переезд ОДНОЙ карточки
  /// читается как движение, а не как «исчезла там — возникла здесь».
  /// Запускается на каждую отметку.
  late final AnimationController _cardDrop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    value: 1,
  );
  // easeInOutCubic: мягкий старт и мягкое торможение. С easeOutCubic карточка
  // в первые кадры «выстреливала» вверх и потом ползла — на глаз это и было
  // «неплавно переползает». Одинаковая длительность с [_cardExit] держит
  // уход и приезд в одном ритме, без рывка в конце.
  late final Animation<double> _cardDropT = CurvedAnimation(
    parent: _cardDrop,
    curve: Curves.easeInOutCubic,
  );

  /// Настоящий путь карточки в пикселях: от того места, где она стояла в
  /// активных, до места в архивной полке. Раньше приезд всегда был сдвигом
  /// на 16 % собственной высоты — на глаз это «проявилась», а не «переехала»;
  /// с реальным смещением карточка едет через весь список, как её и тащат.
  double _cardDropFromPx = 0;

  /// Ключи карточек для замера их места на экране. Составной ключ
  /// «полка:id»: во время переезда одна и та же задача живёт в ДВУХ полках
  /// (схлопывается в старой, приезжает в новой), а два одинаковых GlobalKey
  /// в дереве — это исключение.
  final Map<String, GlobalKey> _cardGeoKeys = {};

  /// Готовые виджеты карточек по «полка:id». SliverReorderableList на каждом
  /// сдвиге пальца вызывает setState и заново зовёт itemBuilder для всех
  /// видимых строк; та же самая ссылка на виджет заставляет Flutter
  /// пропустить пересборку карточки, и драг не дёргается от лишней работы.
  /// Подпись включает всё, что карточка читает при сборке: при любом
  /// изменении задачи, темы, языка или фильтра виджет строится заново.
  final Map<String, (ThemeData, Object, Widget)> _taskItemCache = {};

  /// Собранный drag-прокси для последнего перетаскивания. SDK заново
  /// вызывает proxyDecorator на каждом сдвиге пальца; та же ссылка на
  /// виджет не даёт дереву прокси (и Theme с глубоким сравнением ThemeData)
  /// пересобираться в каждом кадре драга.
  Widget? _taskDragProxyChild;
  Widget? _taskDragProxyWidget;
  List<String>? _taskDragOrder;
  String? _taskDragShelf;
  GlobalKey _cardGeoKey(String shelf, String id) => _cardGeoKeys.putIfAbsent(
    '$shelf:$id',
    () => GlobalKey(debugLabel: 'task_${shelf}_$id'),
  );

  Rect? _cardRect(String shelf, String id) {
    final box = _cardGeoKeys['$shelf:$id']?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// id только что переключённой задачи — её карточка «приезжает» в новую
  /// полку анимированно; остальные рисуются сразу.
  String? _justCompletedId;

  /// id задачи, вернувшейся из архива. Карточка одна (второй копии нет):
  /// она растёт по высоте в активной полке и ЛЕТИТ к своему новому месту от
  /// того места, где стояла в архивной. Без полёта карточка «выныривала»
  /// сверху на месте, пока внизу её старая копия пропадала кадром, — это и
  /// читалось как скачок.
  String? _returningId;

  /// Стартовое смещение полёта (px, вниз от нового места). Меряется после
  /// мутации: до неё у активной полки этой карточки ещё нет.
  double _cardReturnFromPx = 0;
  late final AnimationController _cardReturn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: 1,
  );
  late final Animation<double> _cardReturnT = CurvedAnimation(
    parent: _cardReturn,
    curve: Curves.easeInOutCubic,
  );

  /// Карточка, которая прямо сейчас «уезжает» из СВОЕЙ полки в соседнюю.
  /// Пока идёт [_cardExit], она остаётся отрисованной в исходном списке и
  /// схлопывается по высоте. Без этого карточка исчезала из активных кадром,
  /// а в архиве появлялась с нуля — переезд читался как «пропала/возникла»,
  /// а не как движение (владелец просил плавный переезд в обе стороны).
  Task? _leavingTask;
  bool _leavingWasDone = false;
  int _leavingIndex = 0;

  /// Высота уезжающей карточки в момент отметки: по ней схлопывается её
  /// слот, а сама карточка рисуется целиком (см. ветку `_leavingTask`).
  double _leavingCardHeight = 0;

  /// Схлопывание уезжающей карточки: высота вниз, лёгкий уход вниз и фейд.
  late final AnimationController _cardExit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  // Та же кривая, что у приезда: easeInCubic «проваливал» конец схлопывания
  // (карточка висела почти на месте и в последний миг исчезала) — отсюда
  // ощущение рывка при переезде в архив.
  late final Animation<double> _cardExitSize = Tween<double>(
    begin: 1,
    end: 0,
  ).animate(CurvedAnimation(parent: _cardExit, curve: Curves.easeInOutCubic));
  late final Animation<double> _cardExitFade = CurvedAnimation(
    parent: _cardExit,
    curve: Curves.easeInOutCubic,
  );
  late final Animation<Offset> _cardExitSlide = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(0, 0.10),
  ).animate(CurvedAnimation(parent: _cardExit, curve: Curves.easeInOutCubic));

  /// Показывать ли архивную полку. Держим флагом, а не «done не пуст»: когда
  /// последняя архивная задача уходит (снята галка или удалена), полку надо
  /// ещё успеть плавно свернуть, прежде чем убрать из дерева.
  bool _archiveVisible = false;

  /// Была ли хоть одна выполненная задача на прошлой синхронизации — по
  /// этому ловим «полка появилась»/«полка опустела».
  bool _hadDone = false;
  // Hide FAB row on scroll: smoothly slides down + fades when scrolled past
  // 8px; comes back when scrolled to top. Используем NotificationListener
  // (как на экране будильников), а НЕ ScrollController на внутреннем
  // SingleChildScrollView — при переключении фильтра категории
  // AnimatedSwitcher держит два скролл-вью одновременно, и один
  // контроллер на двух позициях ломал прокрутку.
  final ValueNotifier<bool> _fabVisible = ValueNotifier<bool>(true);
  // Контроллер ОСНОВНОГО списка задач — источник правды для офсета таблетки
  // разделов (см. _syncPillOffset в AlarmsScreen). При смене категории
  // AnimatedSwitcher пересоздаёт список на 0 — контроллер пере-привязывается
  // и пишет 0, таблетка не «застревает» скрытой.
  final ScrollController _pillCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pillCtrl.addListener(_syncPillOffset);
    // Свежий контроллер стоит на 0 — карта офсетов могла держать высоту
    // ПРЕДЫДУЩЕЙ жизни вкладки. Без сброса таблетка разделов оставалась
    // спрятанной, пока пользователь не начнёт крутить.
    sectionOffsetByPage[widget.pillIndex] = 0.0;
    // Общий ряд «плюс + Ада» на Home берёт действие именно этого раздела.
    sectionAddActions[widget.pillIndex] = _addTask;
    sectionCurrentIndex.addListener(_onCurrentSectionChanged);
    // Данные уже прочитаны в main() до первого кадра — показываем их сразу,
    // без кадра пустого состояния. Повторный load() в фоне дешёвый и
    // подхватит правки, если кто-то писал в файл извне.
    if (_service.isLoaded) _loaded = true;
    _hadDone = _service.tasks.any((t) => t.done);
    _archiveVisible = _hadDone;
    // Полка реагирует на ЛЮБОЕ изменение списка (отметка, снятие галки,
    // удаление свайпом), а не только на тап по галке — иначе снятие последней
    // архивной задачи оставляло бы полку висеть.
    _service.addListener(_syncArchive);
    _service.load().then((_) {
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _hadDone = _service.tasks.any((t) => t.done);
        _archiveVisible = _hadDone;
      });
    });
  }

  /// Плавно показать/свернуть архивную полку по факту наличия выполненных.
  void _syncArchive() {
    final hasDone = _service.tasks.any((t) => t.done);
    if (hasDone == _hadDone) return;
    _hadDone = hasDone;
    if (hasDone) {
      setState(() => _archiveVisible = true);
      _splitReveal.forward(from: 0);
    } else {
      _splitReveal.reverse().whenComplete(() {
        if (!mounted) return;
        if (_service.tasks.any((t) => t.done)) return;
        setState(() => _archiveVisible = false);
      });
    }
  }

  /// Раздел стал активным — форсируем ресинк офсета таблетки (keep-alive
  /// вкладка не присылает событий скролла, а общий notifier мог остаться с
  /// устаревшей высотой: таблетка разделов исчезала до первого скролла).
  void _onCurrentSectionChanged() {
    if (sectionDragPage.value != null) return;
    if (sectionCurrentIndex.value != widget.pillIndex) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncPillOffset();
    });
  }

  /// Пишет РЕАЛЬНУЮ позицию основного скроллера в персональный notifier
  /// раздела (см. _syncPillOffset в AlarmsScreen).
  void _syncPillOffset() {
    final target = widget.scrollOffset;
    if (target == null) return;
    if (_pillCtrl.positions.length != 1) return;
    final v = _pillCtrl.offset;
    // В общий офсет пишет [reportSectionPillOffset] и только когда раздел
    // активен и карусель стоит ровно на нём: во время переезда высоту
    // таблетки ведёт Home интерполяцией между соседними разделами.
    reportSectionPillOffset(widget.pillIndex, v < 0 ? 0.0 : v);
  }

  @override
  void dispose() {
    _service.removeListener(_syncArchive);
    _pillCtrl.removeListener(_syncPillOffset);
    sectionAddActions.remove(widget.pillIndex);
    sectionCurrentIndex.removeListener(_onCurrentSectionChanged);
    _pillCtrl.dispose();
    _fabVisible.dispose();
    _reveal.dispose();
    _splitReveal.dispose();
    for (final fade in _completionFades.values) {
      fade.dispose();
    }
    _completionFades.clear();
    _cardDrop.dispose();
    _cardReturn.dispose();
    _cardExit.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Keep the picker and viewport mounted. Swap slivers only while hidden.
  // A second selection redirects the same fade without flashing old rows.
  void _setFilter(String value) {
    if (value == _selectedCategory) return;
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _reveal.value = 1;
      setState(() => _selectedCategory = _filter = value);
      return;
    }
    setState(() => _selectedCategory = value);
    if (_filter == value) {
      _reveal.forward();
      return;
    }
    if (_reveal.status == AnimationStatus.reverse) return;
    _reveal.reverse().then((_) {
      if (!mounted) return;
      setState(() => _filter = _selectedCategory);
      _reveal.forward();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Возврат из фона: keep-alive восстановил позицию скролла, а общий
    // sectionScrollOffset мог остаться stale. Форсируем ресинк с реального
    // контроллера, чтобы таблетка встала по месту сразу, без пролистывания.
    if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPillOffset();
      });
    }
  }

  void _addTask() async {
    Haptics.light();
    if (_service.tasks.length >= 150) {
      showBeautifulSnackBar(
        context,
        message: Translations.t('maxTasks', context),
        icon: Icons.warning_amber_outlined,
        iconColor: Colors.orange,
      );
      return;
    }
    final result = await Navigator.of(
      context,
    ).push<Task>(slideUpRoute(const AddTaskScreen()));
    if (result != null) {
      await _service.add(result);
    }
  }

  void _editTask(Task task) async {
    final result = await Navigator.of(
      context,
    ).push<Task>(slideUpRoute(AddTaskScreen(existing: task)));
    if (result != null) {
      await _service.update(result);
    }
  }

  /// Переключить задачу. Галка СНИМАЕТСЯ: выполненная задача возвращается из
  /// архива в активный список. При отметке Ада «реально» выдаёт награду —
  /// снекбаром, когда достигнута новая веха (все сделано / N всего / стрик).
  /// Защита от двойного срабатывания: палец на слабом экране может «дрогнуть»
  /// и GestureDetector выдаст второй tap — значок мигал бы туда-обратно.
  /// Повторный toggle в течение 500 мс игнорируется.
  DateTime? _lastTaskTap;

  // The active and archived shelves use different widget trees. A
  // row-owned ticker would reset its text by jumping to its endpoint on
  // arrival. Keep this brief transition keyed by task, not by shelf.
  final Map<String, AnimationController> _completionFades = {};

  void _startCompletionFade(String id, {required bool wasDone}) {
    if (MotionPrefs.shouldReduceMotion ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return;
    }
    final fade = _completionFades.putIfAbsent(
      id,
      () => AnimationController(
        vsync: this,
        duration: AnimatedStrikeText.completionDuration,
        value: wasDone ? 1 : 0,
      ),
    );
    fade.animateTo(wasDone ? 0 : 1).whenComplete(() {
      if (!mounted || !identical(_completionFades[id], fade)) return;
      setState(() => _completionFades.remove(id));
      fade.dispose();
    });
  }

  Future<void> _toggleTask(Task task) async {
    final now = DateTime.now();
    if (_lastTaskTap != null &&
        now.difference(_lastTaskTap!) < const Duration(milliseconds: 500)) {
      return;
    }
    _lastTaskTap = now;
    final wasDone = task.done;
    if (_filter.isEmpty) _startCompletionFade(task.id, wasDone: wasDone);
    // Приятный тактильный отклик: лёгкий «клик» при отметке задачи.
    Haptics.select();
    // Парный мягкий звук — если человек включил звуки в настройках.
    Sounds.success();
    // Показываем переезд ДО мутации: карточка в новой полке должна приехать
    // анимированно (иначе полка уже стоит на экране, и вставка читается как
    // рывок). Когда архивная полка включена (категория «Все»), карточка
    // сначала схлопывается на СВОЁМ месте — тогда переезд читается как
    // движение из полки в полку, а не как «пропала и появилась».
    // Снятие галки в архиве — это ВОЗВРАТ в активные. Второй копии быть не
    // должно (две карточки на экране читались как «скачет туда-сюда»), так
    // что возврат ведёт ОДНА карточка: она вырастает в активной полке и
    // летит туда от своего места в архивной — см. [_cardReturn]. Архивная
    // копия уходит кадром, но её подхватывает летящая.
    final splitVisible = _filter == '' && _archiveVisible;
    final archiveMove = splitVisible && !wasDone;
    // Где карточка стоит сейчас и куда она приедет — меряем ДО мутации:
    // после неё старой карточки уже нет.
    final fromRect = archiveMove ? _cardRect('active', task.id) : null;
    // Возврат из архива: стартовая точка полёта — место карточки в архивной
    // полке. Меряем ДО мутации, после неё её там уже нет.
    final returnRect = (wasDone && splitVisible)
        ? _cardRect('done', task.id)
        : null;
    if (archiveMove) {
      final source = _service.tasks
          .where((t) => wasDone ? t.done : !t.done)
          .toList();
      final idx = source.indexWhere((t) => t.id == task.id);
      setState(() {
        _leavingTask = task;
        _leavingWasDone = wasDone;
        _leavingIndex = idx < 0 ? 0 : idx;
        _leavingCardHeight = fromRect?.height ?? 0;
        // Карточка в архивной полке рождается уже сплющенной (t = 0).
        // Раньше метка ставилась ПОСЛЕ первого кадра: карточка появлялась
        // в полную высоту и на следующем кадре схлопывалась — переезд
        // читался как прыжок. Теперь она просто вырастает на новом месте.
        // Стартовое смещение считаем после первого кадра новой раскладки
        // (см. запуск ниже): до мутации карточки в архивной полке нет, а
        // «низ последней архивной карточки» — это НЕ то место, куда её
        // ставит порядок списка (она встаёт по своему индексу, часто выше) —
        // отсюда и было лишнее смещение на целую карточку, читавшееся
        // рывком.
        _cardDrop.value = 0;
        _cardDropFromPx = 0;
        _justCompletedId = task.id;
      });
    } else if (wasDone && splitVisible) {
      // Возврат из архива: метку ставим ДО мутации, чтобы активная полка
      // получила карточку сразу в «растущем» виде.
      _cardReturn.value = 0;
      _cardReturnFromPx = 0;
      setState(() => _returningId = task.id);
    }
    // Мутация и notifyListeners внутри toggle() происходят СИНХРОННО, до
    // первого await: к моменту старта анимаций обе полки уже знают новый
    // порядок. Иначе «уезжающая» копия стартовала в одном кадре, а
    // «приезжающая» появлялась парой кадров позже — отсюда прыжок через фоны.
    final toggling = _service.toggle(task.id);
    if (archiveMove) {
      // Схлопывание и приезд идут ПАРАЛЛЕЛЬНО и стартуют в одном кадре:
      // две копии за одинаковое время читаются как один переезд.
      _cardExit.forward(from: 0).whenComplete(() {
        if (mounted && _leavingTask?.id == task.id) {
          setState(() => _leavingTask = null);
        }
      });
      // «Приезд» — только для отметки (активная полка → архив). При снятии
      // галки карточка возвращается из архива ВВЕРХ: если гнать её тем же
      // спуском сверху, она прыгает над списком — см. [_cardReturn].
      // Начало пути меряем по ПЕРВОМУ кадру новой раскладки: до мутации
      // этой карточки в архивной полке ещё нет, а гадать по соседям нельзя —
      // она встаёт на своё место по порядку списка, не обязательно в конец.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _justCompletedId != task.id) return;
        final dst = _cardRect('done', task.id);
        if (fromRect != null && dst != null) {
          _cardDropFromPx = (fromRect.top - dst.top).clamp(-2400.0, 2400.0);
        }
        _cardDrop.forward(from: 0).whenComplete(() {
          // Снимаем «анимируемую» метку: карточка больше не оборачивается
          // переходом (иначе один лишний набор слоёв висел бы на ней всегда).
          if (mounted && _justCompletedId == task.id) {
            setState(() => _justCompletedId = null);
          }
        });
      });
    } else if (wasDone && splitVisible) {
      // Возврат из архива: карточка одна — она растёт в активной полке и
      // одновременно едет от места, где стояла в архивной. Стартовое
      // смещение считается по первому кадру новой раскладки (высота 0, так
      // что кадра со старой позицией не видно), и только потом стартует
      // анимация: иначе полёт начинался бы «с середины».
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _returningId != task.id) return;
        final dst = _cardRect('active', task.id);
        if (returnRect != null && dst != null) {
          _cardReturnFromPx = (returnRect.top - dst.top).clamp(0.0, 2400.0);
        }
        _cardReturn.forward(from: 0).whenComplete(() {
          if (mounted && _returningId == task.id) {
            setState(() {
              _returningId = null;
              _cardReturnFromPx = 0;
            });
          }
        });
      });
    }
    await toggling;
    if (!mounted) return;
    // Похвалу выдаём только за ОТМЕТКУ, не за снятие галки.
    if (wasDone) return;
    try {
      final lang = await SettingsService.loadLanguageCode();
      // Награды за вехи (все задачи выполнены / всего N) Ада забирает в чат —
      // отдельный слой, короткой похвале он не мешает.
      await AiGuideService.collectRewards(lang);
      // Короткая похвала — ОДНА строка и разная на каждую отметку (см.
      // [AiGuideService.taskDoneLine]). Раньше на обычной задаче не
      // показывалось ничего, а на вехе всплывало длинное поздравление.
      final line = await AiGuideService.taskDoneLine(lang);
      if (mounted) {
        showBeautifulSnackBar(
          context,
          message: line,
          icon: Icons.emoji_events,
          iconColor: Colors.amber,
          duration: const Duration(seconds: 3),
          groupKey: 'task_done',
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // После перестроения синхронизируем офсет с реальной позицией скроллера:
    // свежий список стоит на 0 — таблетка должна «вернуться», а не держать
    // старую позицию.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncPillOffset();
    });
    final theme = Theme.of(context);

    return RefreshIndicator(
      edgeOffset: kSectionRefreshEdgeOffset,
      onRefresh: () async {
        await _service.load();
        return;
      },
      child: ListenableBuilder(
        listenable: _service,
        builder: (context, _) {
          final all = _service.tasks;
          final tasks = all.where((t) {
            if (_filter == '') return true;
            if (_filter == '__uncat__') return t.category.isEmpty;
            return t.category == _filter;
          }).toList();
          return Scaffold(
            // Без своего AppBar: белая полоса под таблеткой убрана.
            // Карусель категорий лежит в header'е списка — листается вместе
            // с содержимым, а не стоит фиксированной полосой.
            // Прозрачный фон: общая «skin»-подложка Home уже стоит ПОД
            // PageView — разделы показывают ОДНУ ту же поверхность, которая
            // «задвигается» при прокрутке (а не дорисовывает свой белый блок
            // под сворачивающейся таблеткой).
            backgroundColor: Colors.transparent,
            body: FabScrollListener(
              visible: sectionPillVisible,
              child: FabScrollListener(
                visible: _fabVisible,
                // Пустое состояние — отдельный скролл с той же обёрткой, что
                // в привычках и будильниках (SectionEmptyState): карточка
                // стоит в одном и том же месте трёх разделов.
                child: RepaintBoundary(
                  key: const ValueKey('tasks_scroll_view'),
                  // До загрузки данных — пустота: кадр пустого состояния,
                  // сменявшийся списком, читался как мигание после сплэша.
                  // Список и пустое состояние меняются тем же фейдом, что в
                  // привычках: удалил последнюю задачу — карточка-совет
                  // проявляется, а не прыгает кадром.
                  child: !_loaded
                      ? const SizedBox.shrink(key: ValueKey('tasks_loading'))
                      : SectionEmptySwitcher(
                          child: KeyedSubtree(
                            key: ValueKey(
                              all.isEmpty && _filter.isEmpty
                                  ? 'tasks_empty'
                                  : 'tasks_list',
                            ),
                            child: _buildScrollList(context, theme, tasks, all),
                          ),
                        ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Header списка: карусель категорий, а под ней — зазор 12 до первой
  /// карточки. Пустой экран карусель не показывает (выбирать не из чего):
  /// он идёт отдельной веткой в [_buildScrollList].
  Widget _buildHeader(BuildContext context, ThemeData theme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCategoryHeader(context, theme),
        // Тот же зазор до первой карточки списка, что даёт
        // kEmptyStatePadding пустому состоянию — 12.
        const SizedBox(height: 12),
      ],
    );
  }

  /// Выбор категорий + кнопка управления (создание, удаление). Живёт в
  /// header скролла задач — листается вместе с ними.
  Widget _buildCategoryHeader(BuildContext context, ThemeData theme) {
    final chips = <String>['', ..._service.categories];
    // Центрированная карусель категорий + корзина (удаление выбранной).
    // Без кнопки «управление» — добавление только в форме задачи.
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.only(top: kSectionTopInset),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(
                  flex: 3,
                  child: _service.categories.isEmpty
                      ? const SizedBox.shrink()
                      : SlidingPicker<String>(
                          key: const ValueKey('cat_carousel'),
                          items: chips,
                          selected: _selectedCategory,
                          height: 34,
                          viewportFraction: 0.50,
                          onChanged: _setFilter,
                          itemBuilder: (context, c, selected) {
                            final label = c == ''
                                ? Translations.allOf(context)
                                : c;
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(end: selected ? 1 : 0),
                                  duration: const Duration(milliseconds: 250),
                                  curve: Curves.easeInOutSine,
                                  builder: (context, amount, _) {
                                    final colors = theme.colorScheme;
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        color: colors.primary.withValues(
                                          alpha: amount,
                                        ),
                                        border: Border.all(
                                          color: colors.primary.withValues(
                                            alpha: amount,
                                          ),
                                          width: 2,
                                        ),
                                      ),
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Color.lerp(
                                            colors.onSurfaceVariant,
                                            colors.onPrimary,
                                            amount,
                                          ),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Скролл раздела задач: пустое состояние отдельной веткой, иначе список.
  /// Сам список — [SliverReorderableList] внутри [CustomScrollView]: элементы
  /// строятся лениво, только видимые, поэтому прокрутка остаётся плавной и с
  /// десятками задач.
  ///
  /// Пока выполненных задач нет — один список без заголовков. Как только
  /// появляется хотя бы одна выполненная — внизу вырастает архивная полка
  /// «Архивные» (по образцу Полезные/Вредные в привычках); активные идут
  /// одним списком БЕЗ заголовка.
  /// Полки — РАЗНЫЕ sliver-списки, поэтому выполненную задачу нельзя
  /// перетащить обратно в активные.
  Widget _buildScrollList(
    BuildContext context,
    ThemeData theme,
    List<Task> tasks,
    List<Task> all,
  ) {
    final empty = tasks.isEmpty;
    Widget emptyBody() => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PremiumEmptyState(
          icon: Icons.task_alt_outlined,
          title: Translations.noTasksOf(context),
          hint: Translations.t('emptyTaskHint', context),
          advice: Translations.t('emptyTaskAdvice', context),
          actionLabel: Translations.t('newTask', context),
          accent: const Color(0xFF5E8FB5),
          onPressed: () {
            Haptics.light();
            _addTask();
          },
        ),
        if (_filter != '')
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: PressScale(
              minTapProgress: .42,
              pressedScale: .92,
              maxTiltAngle: .15,
              curve: Curves.easeInOutSine,
              child: TextButton(
                onPressed: () => _setFilter(''),
                child: TiltLabel(
                  child: Text(
                    Translations.t(
                      'showAllTasks',
                      context,
                      'Показать все задачи',
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    if (all.isEmpty && _filter.isEmpty) {
      return SectionEmptyState(child: emptyBody());
    }
    // Архивная полка живёт ТОЛЬКО в «Все»: в пользовательской категории
    // список не делится, выполненные остаются в общем порядке. Иначе в
    // отдельной категории появлялась полка «Архивные», которой там быть не
    // должно (пользователь просил «архивные только в категории Все»).
    final archiveEnabled = _filter == '';
    final active = archiveEnabled
        ? tasks.where((t) => !t.done).toList()
        : tasks;
    final done = archiveEnabled
        ? tasks.where((t) => t.done).toList()
        : const <Task>[];
    // Уезжающая карточка ещё живёт в СВОЁМ списке, пока схлопывается:
    // иначе она исчезала бы кадром до того, как начнётся переезд.
    final leaving = _leavingTask;
    if (leaving != null && archiveEnabled) {
      final shelf = _leavingWasDone ? done : active;
      final at = _leavingIndex.clamp(0, shelf.length);
      shelf.insert(at, leaving);
    }

    // Архивная полка (заголовок + её список) появляется ПЛАВНО: фейд
    // целиком, а верхний зазор растёт через SizeTransition — список ниже не
    // «прыгает» вниз, а мягко разъезжается.
    final completedGroup = SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: SizeTransition(
            sizeFactor: _splitFade,
            alignment: Alignment.topCenter,
            // Тот же 12-высотный зазор между секциями, что в привычках.
            child: const SizedBox(height: 12),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          sliver: SliverToBoxAdapter(
            // Заголовок тоже растёт/опадает по высоте вместе с зазором: без
            // этого при уходе последней архивной задачи он пропадал бы
            // скачком раскладки, хотя зазор уже сомкнулся.
            child: SizeTransition(
              sizeFactor: _splitFade,
              alignment: Alignment.topCenter,
              child: _shelfHeader(
                context,
                theme,
                'tasksSectionDone',
                SectionTints.completed(theme),
              ),
            ),
          ),
        ),
        if (archiveEnabled)
          _taskSliver(
            context,
            theme,
            done,
            all,
            shelf: 'done',
            reveal: _splitFade,
          ),
      ],
    );

    return CustomScrollView(
      key: const ValueKey('list'),
      controller: _pillCtrl,
      // AlwaysScrollable: иначе на пустом списке не работает pull-to-refresh.
      physics: _TaskListScrollPhysics(() => _skipNativeTaskEdgeScroll),
      scrollCacheExtent: const ScrollCacheExtent.viewport(0.65),
      slivers: [
        // Карусель категорий — первый (непереставляемый) элемент списка:
        // листается вместе с задачами, как обычный контент.
        // Своего горизонтального отступа у слота нет: карусель держит 16 сама.
        SliverToBoxAdapter(child: _buildHeader(context, theme)),
        // Активные задачи идут БЕЗ заголовка: они и есть основной список —
        // подписывать их «Активные» значит подписывать очевидное. Заголовок
        // несёт только архивная полка, чтобы отличаться от остального.
        SliverFadeTransition(
          opacity: _categoryFade,
          sliver: SliverMainAxisGroup(
            slivers: [
              if (empty)
                SliverToBoxAdapter(child: emptyBody())
              else
                _taskSliver(context, theme, active, all, shelf: 'active'),
              if (archiveEnabled && _archiveVisible)
                SliverFadeTransition(
                  opacity: _splitFade,
                  sliver: completedGroup,
                ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(height: sectionBottomInset(context)),
        ),
      ],
    );
  }

  /// Один переставляемый список задач (полка). Отдельный sliver на каждую
  /// полку — так сохраняется ленивая сборка и перетаскивание не пересекает
  /// границу между «Активными» и «Выполненными».
  Widget _taskSliver(
    BuildContext context,
    ThemeData theme,
    List<Task> list,
    List<Task> all, {
    required String shelf,
    Animation<double>? reveal,
  }) {
    if (list.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    RenderBox? dragViewport;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverReorderableList(
        key: ValueKey('task_reorder_${_filter}_$shelf'),
        itemCount: list.length,
        findChildIndexCallback: (key) {
          final index = list.indexWhere(
            (task) => key == ValueKey('item_task_${task.id}'),
          );
          return index < 0 ? null : index;
        },
        onReorderStart: (_) {
          _taskDragShelf = shelf;
          _taskDragOrder = list.map((task) => task.id).toList();
        },
        autoScrollerVelocityScalar: 18,
        // Capture the viewport only for paint. The handle drives edge scroll
        // independently of the card size; the sliver keeps its true geometry.
        dragBoundaryProvider: (context) {
          final viewport = Scrollable.of(context).context.findRenderObject();
          dragViewport = viewport is RenderBox ? viewport : null;
          return null;
        },
        proxyDecorator: (child, index, animation) {
          if (identical(child, _taskDragProxyChild)) {
            return _taskDragProxyWidget!;
          }
          _taskDragProxyChild = child;
          return _taskDragProxyWidget = _TaskDragViewport(
            key: const ValueKey('task_drag_proxy'),
            viewport: dragViewport,
            child: RepaintBoundary(
              child: _taskDragFace(theme, child, animation),
            ),
          );
        },
        onReorderItem: (oldLocal, newLocal) {
          // Пока карточка уезжает, её место в полке занято анимацией —
          // перетаскивание в этот момент сдвигало бы индексы не туда.
          if (_leavingTask != null ||
              oldLocal < 0 ||
              oldLocal >= list.length ||
              newLocal < 0 ||
              newLocal > list.length) {
            return;
          }
          // Do not move a different row when data or the filter changes
          // while the drag overlay is still alive.
          final live = _service.tasks;
          if (live.length != all.length ||
              Iterable<int>.generate(all.length)
                  .any((i) => live[i].id != all[i].id)) {
            return;
          }
          final started = _taskDragOrder;
          if (started != null &&
              (_taskDragShelf != shelf ||
                  started.length != list.length ||
                  Iterable<int>.generate(list.length)
                      .any((i) => list[i].id != started[i]))) {
            return;
          }
          // Локальный индекс (в полке) → глобальный (в полном списке),
          // чтобы reorder сохранял порядок и при активном фильтре категории.
          final oldGlobal = all.indexOf(list[oldLocal]);
          if (oldGlobal < 0) return;
          int newGlobal;
          if (newLocal >= list.length) {
            newGlobal = all.indexOf(list.last);
          } else {
            newGlobal = all.indexOf(list[newLocal]);
            if (newGlobal < 0) newGlobal = oldGlobal;
          }
          if (newGlobal == oldGlobal) return;
          _service.reorder(oldGlobal, newGlobal);
        },
        itemBuilder: (context, i) {
          final task = list[i];
          // Уезжающая карточка схлопывается на своём месте: высота вниз,
          // лёгкий уход и фейд. Вместе с «приездом» в соседней полке это
          // читается как один переезд, а не как исчезновение.
          // Полку проверяем явно: при возврате из архива та же задача живёт
          // и в архивной полке (схлопывается), и в активной (вырастает).
          if (task.id == _leavingTask?.id &&
              shelf == (_leavingWasDone ? 'done' : 'active')) {
            // Слот ужимается по высоте, а САМА карточка рисуется в полную
            // высоту и мягко уменьшается с фейдом: SizeTransition резал её
            // по нижней кромке, и переезд в архив читался как «карточка
            // сжалась и пропала». Без замера (первый кадр, тесты) — прежний
            // срез по высоте.
            final exitCard = IgnorePointer(
              child: _buildTaskCard(context, theme, task, i),
            );
            return KeyedSubtree(
              key: ValueKey('item_task_${task.id}'),
              child: KeyedSubtree(
                key: _cardGeoKey(shelf, task.id),
                child: _leavingCardHeight <= 0
                    ? SizeTransition(
                        sizeFactor: _cardExitSize,
                        alignment: Alignment.topCenter,
                        child: FadeTransition(
                          opacity: _cardExitFade,
                          child: SlideTransition(
                            position: _cardExitSlide,
                            child: exitCard,
                          ),
                        ),
                      )
                    : AnimatedBuilder(
                        animation: _cardExitFade,
                        builder: (context, child) {
                          final t = _cardExitFade.value;
                          // Фейд обгоняет ужатие слота: к середине анимации
                          // карточки на экране уже нет, и нижние задачи
                          // поднимаются в освободившееся место, не наползая
                          // на полупрозрачную карточку. Уменьшение убрано —
                          // именно оно читалось как «карточка скукожилась».
                          return SizedBox(
                            height: _leavingCardHeight * (1 - t),
                            child: OverflowBox(
                              alignment: Alignment.topCenter,
                              minHeight: _leavingCardHeight,
                              maxHeight: _leavingCardHeight,
                              child: Opacity(
                                opacity: (1 - t * 1.9).clamp(0.0, 1.0),
                                child: child,
                              ),
                            ),
                          );
                        },
                        child: exitCard,
                      ),
              ),
            );
          }
          // Только что выполненная задача «приезжает» на полку выполненных:
          // мягко съезжает сверху и проявляется. Остальные карточки рисуются
          // сразу — анимируется ровно одна, переезд читается как движение.
          if (task.id == _justCompletedId) {
            return KeyedSubtree(
              key: ValueKey('item_task_${task.id}'),
              child: KeyedSubtree(
                key: _cardGeoKey(shelf, task.id),
                child: FadeTransition(
                  opacity: _cardDropT,
                  child: SizeTransition(
                    sizeFactor: _cardDropT,
                    alignment: Alignment.topCenter,
                    child: AnimatedBuilder(
                      animation: _cardDropT,
                      // Реальное расстояние переезда: карточка едет от
                      // своего прежнего места в активных до места в архиве,
                      // а не «проявляется» сдвигом на 16 % высоты.
                      builder: (context, child) => Transform.translate(
                        offset: Offset(
                          0,
                          _cardDropFromPx * (1 - _cardDropT.value),
                        ),
                        child: child,
                      ),
                      child: _buildTaskCard(context, theme, task, i),
                    ),
                  ),
                ),
              ),
            );
          }
          // Вернувшаяся из архива карточка растёт на новом месте снизу:
          // высота 0 → 1, мягкий фейд и подъём. Отдельная ветка, потому что
          // в этот момент она уже не «уезжающая» в активной полке.
          if (task.id == _returningId) {
            return KeyedSubtree(
              key: ValueKey('item_task_${task.id}'),
              child: KeyedSubtree(
                key: _cardGeoKey(shelf, task.id),
                child: SizeTransition(
                  sizeFactor: _cardReturnT,
                  alignment: Alignment.topCenter,
                  child: FadeTransition(
                    opacity: _cardReturnT,
                    child: AnimatedBuilder(
                      animation: _cardReturnT,
                      builder: (context, child) => Transform.translate(
                        // Полёт от архивной полки к своему месту: смещение
                        // тает вместе с ростом высоты, поэтому карточка не
                        // «выныривает» на месте, а поднимается наверх.
                        offset: Offset(
                          0,
                          _cardReturnFromPx * (1 - _cardReturnT.value),
                        ),
                        child: child,
                      ),
                      child: _buildTaskCard(context, theme, task, i),
                    ),
                  ),
                ),
              ),
            );
          }
          final cacheKey = '$shelf:${task.id}';
          final signature = (
            LocaleProvider.of(context),
            _filter,
            i,
            shelf,
            reveal,
            task.title,
            task.done,
            task.iconCodePoint,
            task.category,
            task.priority,
            task.note,
            task.dueAt,
            task.estimateMinutes,
            task.createdAt,
            task.isOverdue,
            _leavingTask?.id,
            _leavingWasDone,
            _justCompletedId,
            _returningId,
          );
          final cached = _taskItemCache[cacheKey];
          if (cached != null &&
              identical(cached.$1, theme) &&
              cached.$2 == signature) {
            return cached.$3;
          }
          Widget card = Builder(
            builder: (rowContext) => _TaskDragHandle(
              index: i,
              scrollable: Scrollable.maybeOf(rowContext),
              isOversized: () {
                final height = rowContext.size?.height;
                final scrollable = Scrollable.maybeOf(rowContext);
                return height != null &&
                    scrollable != null &&
                    height > scrollable.position.viewportDimension * .72;
              },
              updateWithoutNativeEdgeScroll: _updateTaskDrag,
              child: _buildTaskCard(rowContext, theme, task, i),
            ),
          );
          // Элементы архивной полки растут/опадают по высоте ВМЕСТЕ с полкой:
          // высота полки набирается плавно, а не появляется кадром (иначе
          // список под полкой и вся прокрутка «дёргались»).
          if (reveal != null) {
            card = SizeTransition(
              sizeFactor: reveal,
              alignment: Alignment.topCenter,
              child: card,
            );
          }
          // Ключ — на самом внешнем узле: SliverReorderableList требует ключ у
          // элемента, и обёртка SizeTransition его не должна «съедать».
          final item = KeyedSubtree(
            key: ValueKey('item_task_${task.id}'),
            child: KeyedSubtree(key: _cardGeoKey(shelf, task.id), child: card),
          );
          _taskItemCache[cacheKey] = (theme, signature, item);
          return item;
        },
      ),
    );
  }

  /// Заголовок полки: цветное название + растворяющаяся линия до края —
  /// тот же приём, что у «Полезные/Вредные» в привычках. Появляется мягко
  /// (фейд + подъём), чтобы деление списка на две полки не «щёлкало».
  Widget _shelfHeader(
    BuildContext context,
    ThemeData theme,
    String keyName,
    Color tint,
  ) {
    final row = Padding(
      // 12 снизу — тот же зазор до карточки, что в привычках; 16 по бокам
      // даёт SliverPadding полки.
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
      child: Row(
        children: [
          Text(
            Translations.t(keyName, context),
            style: theme.textTheme.titleSmall?.copyWith(
              color: tint,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 8),
          child: child,
        ),
      ),
      child: row,
    );
  }

  Widget _buildTaskCard(
    BuildContext context,
    ThemeData theme,
    Task task,
    int index,
  ) {
    // Ключ карточки привязан к фильтру: при переключении категории
    // карточка ПЕРЕСОЗДАЁТСЯ мгновенно (без чаcтичного слипания
    // состояний SwipeToDelete/AnimatedSize между категориями).
    // Сам список при этом переключается атомарно — без анимации.
    final cardKey = ValueKey('card_${_filter}_${task.id}');
    return SwipeToDelete(
      key: cardKey,
      dismissKey: ValueKey('dismiss_${task.id}'),
      // Фон удаления = границы карточки: у карточки теперь только нижний
      // отступ 8 (как у привычек и будильников), по бокам она стоит в общей
      // сетке 16 — фон не должен вылезать за неё.
      inset: const EdgeInsets.only(bottom: 8),
      confirmDismiss: (_) async => await showAgyshaDeleteConfirm(context),
      onDismissed: (_) => _service.remove(task.id),
      child: PressScale(
        pressedScale: 0.963,
        softTilt: true,
        curve: Curves.easeInOutSine,
        // Та же плавная отдача фона, что у карточек будильников: мягкий
        // мягкий тинт под пальцем, а не «вспышка» карточки.
        // Наклон у карточек задач и привычек включается тем же флагом, что
        // у будильников: без него 3D-отдача была видна «через раздел» —
        // на будильниках есть, а здесь карточка читалась плоской.
        enableTilt: true,
        duration: const Duration(milliseconds: 240),
        releaseDuration: const Duration(milliseconds: 340),
        child: Builder(
          builder: (context) => Card(
            key: ValueKey(task.id),
            elevation: 0,
            shape: RoundedRectangleBorder(
              side: BorderSide(
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: .065),
                width: .8,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            // Только нижний отступ 8 — вертикальный ритм списка, общий с
            // привычками и будильниками. Стандартный margin 4 по бокам
            // сдвигал карточки на 20 вместо 16 (сетка страницы).
            margin: const EdgeInsets.only(bottom: 8),
            // Подложка отдачи — ПОД содержимым: тон набегает под пальцем,
            // а значки, текст и полоски остаются чистыми (раньше слой лежал
            // поверх карточки и «накрывал» значки полупрозрачной плёнкой).
            child: PressTintBehind(
              radius: BorderRadius.circular(20),
              strength: 0.06,
              child: Row(
                children: [
                  // Значок подсказывает, что всю карточку можно удержать
                  // и перенести, как будильник.
                  SizedBox(
                    width: 36,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Галка СВЕРХУ драг-хэндла (одна колонка 36 dp).
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Значок отзывается как физическая кнопка:
                            // вдавливается и слегка наклоняется к пальцу.
                            // Вспышка InkWell убрана — полупрозрачный круг
                            // ложился ПОВЕРХ иконки и «накрывал» её. Тон
                            // отдачи теперь лежит ПОД значком (pressTint).
                            PressScale(
                              pressedScale: 0.86,
                              enableTilt: true,
                              maxTiltAngle: 0.30,
                              pressTint: theme.colorScheme.primary,
                              pressTintStrength: 0.16,
                              pressTintRadius: BorderRadius.circular(16),
                              duration: const Duration(milliseconds: 180),
                              releaseDuration: const Duration(
                                milliseconds: 260,
                              ),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  key: ValueKey('task_toggle_${task.id}'),
                                  onTap: () => _toggleTask(task),
                                  splashColor: Colors.transparent,
                                  highlightColor: Colors.transparent,
                                  borderRadius: BorderRadius.circular(16),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 260),
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: task.done
                                          ? theme.colorScheme.primary
                                          : Colors.transparent,
                                      border: Border.all(
                                        color: task.done
                                            ? theme.colorScheme.primary
                                            : theme.colorScheme.outline,
                                        width: 2,
                                      ),
                                    ),
                                    // Плавная смена значка: иконка задачи → галка с
                                    // лёгким «попом» (fade + scale), как в привычках.
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 280,
                                      ),
                                      switchInCurve: Curves.easeOutBack,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder: (child, animation) =>
                                          ScaleTransition(
                                            scale: animation,
                                            child: FadeTransition(
                                              opacity: animation,
                                              child: child,
                                            ),
                                          ),
                                      child: task.done
                                          ? const Icon(
                                              Icons.check,
                                              key: ValueKey('task_done_check'),
                                              size: 21,
                                              color: Colors.white,
                                            )
                                          : Icon(
                                              task.icon,
                                              key: const ValueKey('task_icon'),
                                              size: 21,
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        // Драг-хэндл — снизу, стартует по зажатию.
                        Builder(
                          builder: (context) => Listener(
                            onPointerDown: (event) =>
                                PressScale.claimContact(context, event.pointer),
                            child: PressScale(
                              pressedScale: 0.84,
                              enableTilt: true,
                              maxTiltAngle: 0.32,
                              duration: const Duration(milliseconds: 160),
                              releaseDuration: const Duration(
                                milliseconds: 240,
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 5),
                                child: Icon(
                                  Icons.drag_indicator,
                                  size: 22,
                                  color: Colors.grey,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Основное содержимое
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 10, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Строка заголовка: текст задачи + компактная кнопка редактирования
                          CardTitleActions(
                            title: AnimatedStrikeText(
                              text: task.title,
                              style: StrikeStyle.textStyle(
                                theme,
                                fontSize: 22.5,
                                height: 1.25,
                              ),
                              // Тот же масштаб шрифта, что рендерит текст:
                              // иначе линии зачёркивания при системном
                              // масштабе ≠ 1.0 не совпадают со строками.
                              textScaler: MediaQuery.textScalerOf(context),
                              struck: task.done,
                              completionProgress: _completionFades[task.id],
                              // Текст в отмеченном состоянии — заметно
                              // полупрозрачный (а не просто другой оттенок):
                              // прозрачность едет вместе с линией.
                              struckColor: StrikeStyle.textColor(theme),
                              strikeColor: StrikeStyle.lineColor(theme),
                              // Полный текст без троеточия: заголовок
                              // задачи всегда виден целиком, а не обрезан.
                              maxLines: null,
                            ),
                            actions: PressScale(
                              pressedScale: 0.85,
                              enableTilt: true,
                              maxTiltAngle: 0.30,
                              duration: const Duration(milliseconds: 160),
                              releaseDuration: const Duration(
                                milliseconds: 240,
                              ),
                              // Short tap edits the task. Long hold on the
                              // pencil keeps the separate quick-note action.
                              child: _TaskHoldNote(
                                onHold: () => _showTaskNote(task),
                                child: IconButton(
                                  onPressed: () => _editTask(task),
                                  icon: Icon(
                                    Icons.edit_outlined,
                                    size: 17,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  style: IconButton.styleFrom(
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Приоритет + срок (если задан) — одной строкой.
                          if (task.priority >= 0 || task.dueAt != null) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (task.priority >= 0)
                                  _priorityPill(task.priority, theme, context),
                                // Срок появляется/исчезает плавно и мягко
                                // раздвигает приоритет (SizeTransition по
                                // горизонтали), а не вставляется рывком.
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 240),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  transitionBuilder: (child, anim) =>
                                      FadeTransition(
                                        opacity: anim,
                                        child: SizeTransition(
                                          sizeFactor: anim,
                                          axis: Axis.horizontal,
                                          child: child,
                                        ),
                                      ),
                                  child: task.dueAt == null
                                      ? const SizedBox.shrink(
                                          key: ValueKey('no_due'),
                                        )
                                      : KeyedSubtree(
                                          key: ValueKey(
                                            task.dueAt!.toIso8601String(),
                                          ),
                                          child: _duePill(task, theme, context),
                                        ),
                                ),
                              ],
                            ),
                          ],
                          // Заметка «Вспомнил, что использую…» — красивая
                          // плашка внизу карточки.
                          if (task.note.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            _noteChip(task.note, theme, context),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Цвет приоритета: ярче и контрастнее.
  Color _priorityColor(int p, ThemeData theme) {
    switch (p) {
      case 2:
        return Colors.red.shade300;
      case 1:
        return Colors.orange.shade400;
      default:
        return Colors.green.shade400;
    }
  }

  /// Иконка приоритета: визуальный маркер.
  IconData _priorityIcon(int p) {
    switch (p) {
      case 2:
        return Icons.warning_amber_rounded;
      case 1:
        return Icons.hourglass_empty_rounded;
      default:
        return Icons.push_pin_rounded;
    }
  }

  /// Таблетка приоритета: градиентный фон, иконка + текст, плавное
  /// появление при добавлении задачи.
  Widget _priorityPill(int p, ThemeData theme, BuildContext context) {
    final color = _priorityColor(p, theme);
    final icon = _priorityIcon(p);
    final label = switch (p) {
      2 => Translations.t('priorityHigh', context),
      1 => Translations.t('priorityMedium', context),
      _ => Translations.t('priorityLow', context),
    };
    // Монотонная плашка: ровная матовая заливка одним тоном, без радиального
    // «отсвета» — в карточках он ловил блик и спорил с текстом задачи.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.22), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  /// Срок задачи: «до какого дня» + «за сколько». Просроченная — красная,
  /// сегодняшняя — оранжевая, остальные — спокойные. Компактно, одной
  /// строкой с приоритетом.
  Widget _duePill(Task task, ThemeData theme, BuildContext context) {
    final cs = theme.colorScheme;
    final overdue = task.isOverdue;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = task.dueAt!;
    final dueDay = DateTime(due.year, due.month, due.day);
    final isToday = dueDay == today;
    final color = overdue
        ? cs.error
        : isToday
        ? const Color(0xFFE08A00)
        : cs.onSurfaceVariant;
    final label = overdue
        ? Translations.t('overdue', context, 'Просрочено')
        : isToday
        ? Translations.t('dueToday', context, 'Сегодня')
        : '${due.day.toString().padLeft(2, '0')}.'
              '${due.month.toString().padLeft(2, '0')}';
    final est = task.estimateMinutes;
    final estLabel = est == null
        ? null
        : est < 60
        ? Translations.t('durMin', context, '{n} мин').replaceAll('{n}', '$est')
        : Translations.t(
            'durHour',
            context,
            '{n} ч',
          ).replaceAll('{n}', '${est ~/ 60}');
    return AnimatedContainer(
      // Срок меняет состояние сам: в полночь «Сегодня» становится
      // «Просрочено», а после выполнения/переноса меняется дата. Раньше
      // плашка перекрашивалась и переобувалась одним кадром — в ленте это
      // читалось как мигание. Теперь цвет, рамка и заливка перетекают.
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: color.withValues(alpha: 0.08),
        border: Border.all(color: color.withValues(alpha: 0.22), width: 1),
      ),
      child: AnimatedSwitcher(
        // Текст и значок меняются перекрёстно: «Просрочено» ↔ «Сегодня» ↔
        // дата. Ключ собран из всего видимого, поэтому смена оценки
        // («45 мин» → «1 ч») тоже идёт фейдом, а не подменой кадра.
        duration: const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1).animate(anim),
            child: child,
          ),
        ),
        child: Row(
          key: ValueKey('due_${overdue}_${label}_${estLabel ?? ''}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              overdue ? Icons.warning_amber_rounded : Icons.schedule,
              size: 13,
              color: color.withValues(alpha: 0.85),
            ),
            const SizedBox(width: 5),
            Text(
              estLabel == null ? label : '$label · $estLabel',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: color.withValues(alpha: 0.88),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Плашка заметки «Вспомнил, что использую…»: лавандовый градиент под
  /// тему, иконка-лампочка и ВЕСЬ текст заметки (до 1000 символов) —
  /// без обрезки: длинная заметка просто растягивает карточку.
  Widget _noteChip(String note, ThemeData theme, BuildContext context) {
    final lavender = Color.lerp(
      theme.colorScheme.primary,
      const Color(0xFF9C6ADE),
      0.45,
    )!;
    final peach = Color.lerp(
      theme.colorScheme.primary,
      const Color(0xFFFFB08A),
      0.4,
    )!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            lavender.withValues(alpha: 0.22),
            peach.withValues(alpha: 0.14),
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: lavender.withValues(alpha: 0.35), width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.lightbulb_outline_rounded,
              size: 14,
              color: lavender,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              sanitizeTextForWrap(note),
              // ВЕСЬ текст заметки всегда виден: без maxLines длинная
              // заметка (до 1000 символов) переносится целиком, а карточка
              // плавно растёт под неё.
              // NBSP/невидимые символы из копипасты вычищаем, иначе
              // слова «слипаются» и длинное слово сползает на новую
              // строку, хотя на текущей полно места.
              maxLines: null,
              softWrap: true,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Меню быстрого списка «Вспомнил, что использую…»: красивое статичное
  /// окно по центру с полем заметки до 1000 символов (весь текст виден).
  /// Открывается долгим зажатием задачи (3 секунды), когда режим включён.
  void _showTaskNote(Task task) {
    Haptics.medium();
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (ctx, _, _) => Center(
        // Окно плавно поднимается ВМЕСТЕ с клавиатурой: нижние кнопки
        // («Сохранить», «Очистить») никогда не оказываются под ней и не
        // дёргаются скачком.
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: _TaskNoteSheet(task: task, service: _service),
        ),
      ),
      transitionBuilder: (ctx, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}

/// The stock edge scroller uses the whole proxy rect as its target. A card
/// taller than the viewport therefore overshoots both edges even while the
/// finger is stationary in the middle (and the framework asserts in debug).
/// Keep the built-in gap/drop animation, but opt out of its edge driver
/// while the task handle is driving the same scroll position by the finger.
class _TaskListScrollPhysics extends AlwaysScrollableScrollPhysics {
  const _TaskListScrollPhysics(this.skipNativeEdgeScroll, {super.parent});

  final bool Function() skipNativeEdgeScroll;

  @override
  _TaskListScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _TaskListScrollPhysics(
        skipNativeEdgeScroll,
        parent: buildParent(ancestor),
      );

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      !skipNativeEdgeScroll();
}

class _TaskDragHandle extends ReorderableDelayedDragStartListener {
  const _TaskDragHandle({
    required super.index,
    required super.child,
    required this.scrollable,
    required this.updateWithoutNativeEdgeScroll,
    required this.isOversized,
  }) : super(enabled: scrollable != null);

  final ScrollableState? scrollable;
  final void Function(VoidCallback) updateWithoutNativeEdgeScroll;
  final bool Function() isOversized;

  @override
  MultiDragGestureRecognizer createRecognizer() => isOversized()
      ? _TaskDragRecognizer(scrollable!, updateWithoutNativeEdgeScroll)
      : super.createRecognizer();
}

class _TaskDragRecognizer extends DelayedMultiDragGestureRecognizer {
  _TaskDragRecognizer(this.scrollable, this.updateWithoutNativeEdgeScroll);

  final ScrollableState scrollable;
  final void Function(VoidCallback) updateWithoutNativeEdgeScroll;
  _TaskFingerDrag? _activeDrag;

  @override
  set onStart(GestureMultiDragStartCallback? callback) {
    super.onStart = callback == null
        ? null
        : (position) {
            final drag = callback(position);
            if (drag == null) return null;
            return _activeDrag = _TaskFingerDrag(
              drag,
              scrollable,
              position,
              updateWithoutNativeEdgeScroll,
            );
          };
  }

  @override
  void dispose() {
    // When the list resets its reorder state (e.g. filter changes), the
    // framework disposes the recognizer without forwarding a drag cancel.
    _activeDrag?._stop();
    _activeDrag = null;
    super.dispose();
  }
}

class _TaskFingerDrag extends Drag {
  _TaskFingerDrag(
    this._delegate,
    this._scrollable,
    this._finger,
    this._updateWithoutNativeEdgeScroll,
  );

  final Drag _delegate;
  final ScrollableState _scrollable;
  final void Function(VoidCallback) _updateWithoutNativeEdgeScroll;
  Offset _finger;
  bool _active = true;
  bool _scrolling = false;
  static const _edge = 82.0;

  @override
  void update(DragUpdateDetails details) {
    if (!_active) return;
    _finger = details.globalPosition;
    _updateWithoutNativeEdgeScroll(() => _delegate.update(details));
    if (!_scrolling) unawaited(_scrollAtFinger());
  }

  Future<void> _scrollAtFinger() async {
    _scrolling = true;
    try {
      while (_active && _scrollable.mounted) {
        final box = _scrollable.context.findRenderObject();
        if (box is! RenderBox || !box.hasSize || box.size.height < 2) break;
        final localY = box.globalToLocal(_finger).dy;
        final edge = _edge.clamp(1.0, box.size.height / 2);
        final pull =
            ((localY - (box.size.height - edge)) / edge).clamp(0.0, 1.0) -
            ((edge - localY) / edge).clamp(0.0, 1.0);
        final position = _scrollable.position;
        // A squared ramp avoids a jump at the edge of the active zone.
        final next = (position.pixels + pull * pull.abs() * 16.2).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
        if ((next - position.pixels).abs() < .3) break;
        await position.animateTo(
          next,
          duration: const Duration(milliseconds: 48),
          curve: Curves.linear,
        );
        if (!_active || !_scrollable.mounted) break;
        // Re-evaluate the drop gap after the viewport moves without nudging
        // the overlay, exactly the same as a stationary finger should behave.
        _updateWithoutNativeEdgeScroll(() {
          _delegate.update(DragUpdateDetails(globalPosition: _finger));
        });
      }
    } finally {
      _scrolling = false;
    }
  }

  void _stop({bool interruptScroll = true}) {
    if (!_active) return;
    _active = false;
    if (interruptScroll && _scrolling && _scrollable.mounted) {
      final position = _scrollable.position;
      if (position is ScrollPositionWithSingleContext) position.goIdle();
    }
  }

  @override
  void end(DragEndDetails details) {
    if (!_active) return;
    _stop();
    _delegate.end(details);
  }

  @override
  void cancel() {
    if (!_active) return;
    _stop();
    _delegate.cancel();
  }
}

/// Retain the exact live card size and paint an opaque face only in the
/// overlay. Neighboring labels must not show through a dragged card.
Widget _taskDragFace(ThemeData theme, Widget child, Animation<double> lift) {
  final colors = theme.colorScheme;
  final face = Color.alphaBlend(
    theme.cardTheme.color ?? colors.surfaceContainerLow,
    colors.surface.withValues(alpha: 1),
  );
  return Theme(
    data: theme.copyWith(
      cardTheme: theme.cardTheme.copyWith(
        color: face,
        clipBehavior: Clip.antiAlias,
      ),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          Positioned.fill(
            bottom: 8, // The task row's margin is not part of its face.
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: lift,
                builder: (context, _) => DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: colors.primary.withValues(
                        alpha: .42 * Curves.easeInOutSine.transform(lift.value),
                      ),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The overlay keeps the full task dimensions for reorder and edge scrolling,
/// even when the moved card is taller than the viewport. Clip its paint to
/// the visible part of the list without changing the drag rectangle.
class _TaskDragViewport extends SingleChildRenderObjectWidget {
  const _TaskDragViewport({
    required super.key,
    required this.viewport,
    required super.child,
  });

  final RenderBox? viewport;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTaskDragViewport(viewport);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderTaskDragViewport renderObject,
  ) {
    if (renderObject.viewport == viewport) return;
    renderObject.viewport = viewport;
    renderObject.markNeedsPaint();
  }
}

class _RenderTaskDragViewport extends RenderProxyBox {
  _RenderTaskDragViewport(this.viewport);

  RenderBox? viewport;

  @override
  void paint(PaintingContext context, Offset offset) {
    final box = viewport;
    if (box == null || !box.attached || !box.hasSize) {
      super.paint(context, offset);
      return;
    }
    final visible = MatrixUtils.transformRect(
      box.getTransformTo(this),
      Offset.zero & box.size,
    ).intersect(Offset.zero & size);
    if (visible.isEmpty) return;
    context.pushClipRect(
      needsCompositing,
      offset,
      visible,
      super.paint,
      clipBehavior: Clip.hardEdge,
    );
  }
}

/// Долгое зажатие карандаша открывает быструю заметку.
class _TaskHoldNote extends StatefulWidget {
  final Widget child;
  final VoidCallback onHold;
  const _TaskHoldNote({required this.child, required this.onHold});

  @override
  State<_TaskHoldNote> createState() => _TaskHoldNoteState();
}

class _TaskHoldNoteState extends State<_TaskHoldNote> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    if (_timer != null) return;
    _timer = Timer(const Duration(seconds: 3), () {
      _timer = null;
      if (mounted) {
        Haptics.medium();
        widget.onHold();
      }
    });
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      onLongPress: widget.onHold,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: (_) => _start(),
        onLongPressEnd: (_) => _cancel(),
        onLongPressCancel: _cancel,
        child: widget.child,
      ),
    );
  }
}

/// Красивое окно заметки «Вспомнил, что использую…» (до 1000 символов).
class _TaskNoteSheet extends StatefulWidget {
  final Task task;
  final TaskService service;
  const _TaskNoteSheet({required this.task, required this.service});

  @override
  State<_TaskNoteSheet> createState() => _TaskNoteSheetState();
}

class _TaskNoteSheetState extends State<_TaskNoteSheet> {
  late final TextEditingController _ctrl = WideDashController(
    text: widget.task.note,
  );
  late final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final note = _ctrl.text.trim();
    if (note == widget.task.note) {
      Navigator.pop(context);
      return;
    }
    widget.task.note = note;
    await widget.service.update(widget.task);
    if (mounted) {
      Navigator.pop(context);
      showBeautifulSnackBar(
        context,
        message: note.isEmpty
            ? Translations.taskNoteClearedOf(context)
            : Translations.taskNoteSavedOf(context),
        icon: note.isEmpty
            ? Icons.delete_outline
            : Icons.lightbulb_outline_rounded,
        iconColor: const Color(0xFF9C6ADE),
      );
    }
  }

  void _clear() {
    _ctrl.clear();
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // Лаванда и персик из темы — плавно «перетекают» в фирменные тона.
    final lavender = Color.lerp(cs.primary, const Color(0xFF9C6ADE), 0.45)!;
    final peach = Color.lerp(cs.primary, const Color(0xFFFFB08A), 0.4)!;
    final base = Color.lerp(
      cs.surfaceContainerLow,
      const Color(0xFF2A2140),
      0.4,
    )!;
    return Container(
      width: MediaQuery.sizeOf(context).width * 0.9,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      margin: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base,
            Color.lerp(base, lavender, 0.22)!,
            Color.lerp(base, peach, 0.12)!,
          ],
        ),
        border: Border.all(
          color: Color.lerp(
            lavender,
            Colors.white,
            0.35,
          )!.withValues(alpha: 0.5),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 40,
            offset: const Offset(0, 16),
          ),
          BoxShadow(
            color: lavender.withValues(alpha: 0.3),
            blurRadius: 30,
            offset: const Offset(0, 0),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Верхняя шапка: градиент + лампочка.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(lavender, const Color(0xFF4A3A7A), 0.35)!,
                  Color.lerp(peach, lavender, 0.6)!,
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.5),
                      width: 1.4,
                    ),
                  ),
                  child: const Icon(
                    Icons.lightbulb_outline_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  Translations.t('taskNoteSheetTitle', context),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                    shadows: [
                      Shadow(
                        color: Colors.black38,
                        blurRadius: 8,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  Translations.t('taskNoteSheetSubtitle', context),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: SmoothTyping(
                controller: _ctrl,
                builder: (style) => SmoothCaret(
                  builder: (context, caret) => TextField(
                    scrollController: caret,
                    style: style,
                    cursorOpacityAnimates: true,
                    controller: _ctrl,
                    focusNode: _focus,
                    // Заметка «вспомнил, что использую»: лимит поднят со 150
                    // до 1000 — в 150 символов не влезала настоящая мысль.
                    maxLength: 1000,
                    inputFormatters: [WideDashFormatter()],
                    enableSuggestions: false,
                    autocorrect: false,
                    // ВСЕ строки заметки всегда видны: поле растёт под весь
                    // текст без ограничения строк, а общее окно скроллится при
                    // нехватке места на экране.
                    maxLines: null,
                    minLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    magnifierConfiguration: TextMagnifierConfiguration.disabled,
                    contextMenuBuilder: minimalContextMenuBuilder,
                    buildCounter: smoothCharCounterBuilder,
                    decoration: InputDecoration(
                      hintText: Translations.t('taskNoteHint', context),
                      filled: true,
                      fillColor: cs.surfaceContainerLowest.withValues(
                        alpha: 0.7,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      counterStyle: TextStyle(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Row(
              children: [
                if (widget.task.note.isNotEmpty)
                  TextButton.icon(
                    onPressed: _clear,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(Translations.clearNoteOf(context)),
                    style: TextButton.styleFrom(foregroundColor: cs.error),
                  ),
                const Spacer(),
                PressScale(
                  pressedScale: 0.95,
                  maxTiltAngle: 0.22,
                  pressOverlay: pressGloss(
                    BorderRadius.circular(14),
                    strength: 0.22,
                  ),
                  child: FilledButton(
                    onPressed: _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: lavender,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: TiltLabel(
                      child: Text(
                        Translations.saveOf(context),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
