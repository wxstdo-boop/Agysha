import 'dart:async';
import 'dart:math';

import '../services/haptics.dart';
import '../services/sounds.dart';

import 'package:material_ui/material_ui.dart';
import '../utils/design_tokens.dart' show GlassTextColors;

import '../widgets/card_title_actions.dart';
import '../widgets/smooth_tooltip.dart' show BackButtonTooltip;

import '../models/habit.dart';
import '../services/habit_service.dart';
import '../services/settings_service.dart';
import '../l10n/locale_provider.dart';
import '../l10n/translations.dart';
import '../widgets/swipe_to_delete.dart';
import '../widgets/blood_speck.dart' show BloodSpeck, BloodSpeckPainter;
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../utils/page_transitions.dart';
import '../utils/motion_prefs.dart';
import '../utils/snackbar.dart';
import '../widgets/smooth_hover.dart';
import '../widgets/drag_proxy.dart';
import '../widgets/animated_strike_text.dart';
import '../widgets/strike_style.dart';
import '../widgets/animated_fab_row.dart';
import '../widgets/premium_empty_state.dart';
import '../utils/section_tints.dart';
import '../widgets/section_pill.dart'
    show
        kSectionTopInset,
        sectionBottomInset,
        kSectionRefreshEdgeOffset,
        sectionCurrentIndex,
        sectionDragPage;
import 'add_habit_screen.dart';
import '../widgets/agysha_confirm_dialog.dart';

class _PerfPlaque {
  final String titleKey;
  final String bodyKey;
  final String shortKey;
  final IconData icon;
  final Color color;
  const _PerfPlaque({
    required this.titleKey,
    required this.bodyKey,
    required this.shortKey,
    required this.icon,
    required this.color,
  });
}

const _perfPlaques = [
  _PerfPlaque(
    titleKey: 'perfTitle1',
    bodyKey: 'perf1Full',
    shortKey: 'perf1Short',
    icon: Icons.psychology_outlined,
    color: Color(0xFFB39DDB),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle2',
    bodyKey: 'perf2Full',
    shortKey: 'perf2Short',
    icon: Icons.gradient_outlined,
    color: Color(0xFF7B61FF),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle3',
    bodyKey: 'perf3Full',
    shortKey: 'perf3Short',
    icon: Icons.ac_unit_outlined,
    color: Color(0xFF80D8FF),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle4',
    bodyKey: 'perf4Full',
    shortKey: 'perf4Short',
    icon: Icons.aspect_ratio_outlined,
    color: Color(0xFFFFAB91),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle5',
    bodyKey: 'perf5Full',
    shortKey: 'perf5Short',
    icon: Icons.hourglass_empty_outlined,
    color: Color(0xFFFFD54F),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle6',
    bodyKey: 'perf6Full',
    shortKey: 'perf6Short',
    icon: Icons.favorite_border_outlined,
    color: Color(0xFFFF8A80),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle7',
    bodyKey: 'perf7Full',
    shortKey: 'perf7Short',
    icon: Icons.loop_outlined,
    color: Color(0xFF80CBC4),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle8',
    bodyKey: 'perf8Full',
    shortKey: 'perf8Short',
    icon: Icons.help_outline_outlined,
    color: Color(0xFFFFB74D),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle9',
    bodyKey: 'perf9Full',
    shortKey: 'perf9Short',
    icon: Icons.tune_outlined,
    color: Color(0xFF90A4AE),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle10',
    bodyKey: 'perf10Full',
    shortKey: 'perf10Short',
    icon: Icons.spa_outlined,
    color: Color(0xFFAED9E0),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle11',
    bodyKey: 'perf11Full',
    shortKey: 'perf11Short',
    icon: Icons.self_improvement,
    color: Color(0xFFCE93D8),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle12',
    bodyKey: 'perf12Full',
    shortKey: 'perf12Short',
    icon: Icons.track_changes,
    color: Color(0xFF80DEEA),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle13',
    bodyKey: 'perf13Full',
    shortKey: 'perf13Short',
    icon: Icons.visibility_outlined,
    color: Color(0xFFF06292),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle14',
    bodyKey: 'perf14Full',
    shortKey: 'perf14Short',
    icon: Icons.sensors,
    color: Color(0xFF4DD0E1),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle15',
    bodyKey: 'perf15Full',
    shortKey: 'perf15Short',
    icon: Icons.lightbulb_outline,
    color: Color(0xFFFFCA28),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle16',
    bodyKey: 'perf16Full',
    shortKey: 'perf16Short',
    icon: Icons.self_improvement_outlined,
    color: Color(0xFF9FA8DA),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle17',
    bodyKey: 'perf17Full',
    shortKey: 'perf17Short',
    icon: Icons.balance_outlined,
    color: Color(0xFF81C784),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle18',
    bodyKey: 'perf18Full',
    shortKey: 'perf18Short',
    icon: Icons.explore,
    color: Color(0xFFFF8A65),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle19',
    bodyKey: 'perf19Full',
    shortKey: 'perf19Short',
    icon: Icons.auto_awesome,
    color: Color(0xFFBA68C8),
  ),
  _PerfPlaque(
    titleKey: 'perfTitle20',
    bodyKey: 'perf20Full',
    shortKey: 'perf20Short',
    icon: Icons.emoji_objects,
    color: Color(0xFF4DB6AC),
  ),
];

class HabitsScreen extends StatefulWidget {
  /// Персональный notifier скролла раздела (см. AlarmsScreen).
  final ValueNotifier<double>? scrollOffset;

  /// Индекс этого раздела в PageView — ключ в sectionOffsetByPage.
  final int pillIndex;
  const HabitsScreen({super.key, this.scrollOffset, this.pillIndex = 0});

  @override
  State<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends State<HabitsScreen>
    with
        WidgetsBindingObserver,
        AutomaticKeepAliveClientMixin,
        TickerProviderStateMixin {
  @override
  bool get wantKeepAlive => true;
  final _service = HabitService();
  List<String>? _habitDragOrder;
  String? _habitDragZone;
  Widget? _habitDragProxyChild;
  Widget? _habitDragProxyWidget;
  Animation<double>? _habitDragProxyAnimation;
  int _habitDragEpoch = 0;
  bool _skipNativeHabitEdgeScroll = false;

  void _updateHabitDrag(VoidCallback update) {
    _skipNativeHabitEdgeScroll = true;
    try {
      update();
    } finally {
      _skipNativeHabitEdgeScroll = false;
    }
  }

  // FAB-ряд прячется при прокрутке вниз и плавно возвращается у верха.
  final ValueNotifier<bool> _fabVisible = ValueNotifier<bool>(true);
  final Map<String, bool> _expandedNotes = {};
  Timer? _dayTimer;

  /// Сутки, для которых сейчас нарисован экран. Нужны, чтобы точки серии
  /// гасли в полночь, даже если ни одна привычка при этом не изменилась.
  DateTime _dayStamp = DateTime(2000);
  bool _perfectionismMode = false;
  bool _perfScreenOpened = false;

  // Long-press on the habit body toggles the pinned state.

  /// Плавная смена раскладки при закрепе/открепе: список мягко гаснет,
  /// применяется новый порядок и список так же мягко проявляется —
  /// БЕЗ одновременного показа двух раскладок (из-за него привычка
  /// «двоилась» и казалось, что она чуть-чуть смещается).
  late final AnimationController _pinFade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );

  /// Направление сдвига при появлении: +1 — список «поднимается» (закреп),
  /// -1 — «опускается» (откреп).
  double _pinDir = 1;

  /// Идёт анимация закрепа/открепа — второй тап не принимаем.
  bool _pinBusy = false;

  // Triple tap on habit card = smooth streak reset.
  // 3 taps within 600ms window on the same habit trigger update().
  // _lastResetAt provides a 1500ms cooldown so spam-tapping doesn't
  // fire multiple resets in a row.
  int _tapCount = 0;
  DateTime? _lastTapTime;
  String? _tappedHabitId;
  // Per-habit cooldown: 1500ms after reset, only blocks the SAME habit.
  final Map<String, DateTime> _lastResetByHabit = <String, DateTime>{};

  // Данные ещё не загружены: показываем пустоту вместо кросс-фейда
  // «пусто → список», который при старте выглядел как мигание после
  // сплэша.
  bool _loaded = false;

  // Контроллер основного скроллера раздела — источник правды для офсета
  // таблетки разделов (см. _syncPillOffset в AlarmsScreen).
  final ScrollController _pillCtrl = ScrollController();

  /// Идёт ли сейчас прокрутка списка привычек. Нужен, чтобы приостановить
  /// декор (полноэкранную стаю птиц) — см. _PerfBirdFlock(active: ...).
  final ValueNotifier<bool> _listScrolling = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pillCtrl.addListener(_syncPillOffset);
    // Свежий контроллер стоит на 0 — карта офсетов могла держать высоту
    // ПРЕДЫДУЩЕЙ жизни вкладки (её State пересоздан). Без сброса таблетка
    // разделов оставалась спрятанной, пока пользователь не начнёт крутить.
    sectionOffsetByPage[widget.pillIndex] = 0.0;
    // Общий ряд «плюс + Ада» на Home берёт действие именно этого раздела.
    sectionAddActions[widget.pillIndex] = _addHabit;
    sectionCurrentIndex.addListener(_onCurrentSectionChanged);
    // Данные уже загружены в main() до первого кадра — показываем их
    // СРАЗУ, без ожидания повторного load() (иначе после Splash раздел
    // привычек мигает: кадр пустоты → резкое появление списка).

    if (_service.isLoaded) {
      _loaded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _service.normalizeIfDayChanged();
      });
    } else {
      _service.load().then((_) {
        if (mounted) setState(() => _loaded = true);
      });
    }
    // Значение уже синхронно загружено в main() до первого кадра — берём
    // его СРАЗУ, а не после асинхронной загрузки. Иначе полоса «борьба с
    // неидеальным» на первом кадре отсутствует и потом резко впрыгивает
    // поверх списка (мигание/рывок после сплэша).
    _perfectionismMode = SettingsService.perfectionismEnabled.value;
    _loadPerfectionismMode();
    SettingsService.perfectionismEnabled.addListener(_onPerfectionismChanged);
    // Проверка смены дня: приложение может жить в фореграунде через полночь —
    // нормализуем doneToday/стрик прямо здесь, чтобы карточка никогда не
    // показывала ВЧЕРАШНЮЮ галочку как сегодняшнюю. Иначе первый тап сегодня
    // «съедается» как отмена вчерашней отметки, и стрик выглядит сбитым
    // (пользователь видит «считает как два»).
    _watchDay();
  }

  void _watchDay() {
    _dayTimer?.cancel();
    _dayStamp = HabitService.mskToday();
    final now = HabitService.mskNow();
    final midnight = DateTime.utc(now.year, now.month, now.day + 1);
    _dayTimer = Timer(midnight.difference(now), () {
      if (!mounted) return;
      _service.normalizeIfDayChanged();
      if (_dayStamp != HabitService.mskToday()) setState(() {});
      _watchDay();
    });
  }

  void _addHabit() async {
    Haptics.light();
    if (_service.habits.length >= 100) {
      showBeautifulSnackBar(
        context,
        message: Translations.t('maxHabits', context),
        icon: Icons.warning_amber_outlined,
        iconColor: Colors.orange,
      );
      return;
    }
    final result = await Navigator.of(
      context,
    ).push<Habit>(slideUpRoute(const AddHabitScreen()));
    if (result != null) {
      SwipeToDelete.reveal(ValueKey('dismiss_${result.id}'));
      await _persist(() => _service.add(result));
    }
  }

  /// Запись с показом ошибки: раньше результат сохранения нигде не ждался,
  /// и сбой записи (например, конфликт слияния файла) пропадал молча —
  /// человек видел, что «сохранено», а правки не было.
  Future<void> _persist(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (!mounted) return;
      showBeautifulSnackBar(
        context,
        message: Translations.t(
          'dataStorageError',
          context,
          'Local data could not be read or saved. Existing files were not changed.',
        ),
        icon: Icons.warning_amber_rounded,
        iconColor: Colors.redAccent,
        duration: const Duration(seconds: 6),
      );
    }
  }

  void _editHabit(Habit habit) async {
    final result = await Navigator.of(
      context,
    ).push<Habit>(slideUpRoute(AddHabitScreen(existing: habit)));
    if (result != null) await _persist(() => _service.update(result));
  }

  Future<void> _deleteHabit(Habit habit) async {
    final index = _service.habits.indexWhere((item) => item.id == habit.id);
    if (index < 0) return;
    await _persist(() => _service.remove(habit.id));
    if (!mounted) return;
    showBeautifulUndoSnackBar(
      context,
      message: Translations.t('habitDeleted', context, 'Habit deleted'),
      groupKey: 'habit_delete',
      actionLabel: Translations.t('undo', context, 'Undo'),
      onAction: () async {
        if (_service.habits.any((item) => item.id == habit.id)) return;
        SwipeToDelete.restore(ValueKey('dismiss_${habit.id}'));
        await _persist(() => _service.add(habit, index: index));
      },
    );
  }

  void _loadPerfectionismMode() {
    SettingsService.loadPerfectionism().then((v) {
      if (mounted) setState(() => _perfectionismMode = v);
    });
  }

  void _onPerfectionismChanged() {
    if (mounted) {
      setState(
        () => _perfectionismMode = SettingsService.perfectionismEnabled.value,
      );
    }
  }

  /// Triple tap on habit card = smooth streak reset with streak-dots fade
  /// (AnimatedContainer 320ms easeOut). On 3rd tap within 600ms we
  /// reset streak/doneToday/lastDoneDate via _service.update().
  /// 1500ms cooldown prevents repeated resets when user keeps tapping.
  void _handleHabitTap(Habit habit) {
    // Triple-tap streak reset only works for good habits.
    if (habit.type != 'good') return;
    final now = DateTime.now();
    final lastReset = _lastResetByHabit[habit.id];
    if (lastReset != null &&
        now.difference(lastReset) < const Duration(milliseconds: 1500)) {
      return;
    }
    final sameHabit = _tappedHabitId == habit.id;
    final withinWindow =
        _lastTapTime != null &&
        now.difference(_lastTapTime!) <= const Duration(milliseconds: 500);
    if (!sameHabit || !withinWindow) {
      _tapCount = 1;
      _tappedHabitId = habit.id;
    } else {
      _tapCount++;
    }
    _lastTapTime = now;

    // Сброс — только после 4 быстрых тапов (раньше 3: случайные',
    // «топтания» по карточке стирали стрик — «то исчезает, то ещё что»).',
    if (_tapCount >= 4) {
      _tapCount = 0;
      _tappedHabitId = null;
      _lastResetByHabit[habit.id] = now;
      // copyWith умеет очищать lastDoneDate (null через сентинел) —
      // сброс стрика делает state честным: streak=0, дата пуста.
      _service.update(
        habit.copyWith(streak: 0, doneToday: false, lastDoneDate: null),
      );
      Haptics.select();
      if (mounted) {
        showBeautifulSnackBar(
          context,
          message: Translations.t('streakResetDone', context, 'Streak reset'),
          icon: Icons.restart_alt,
          iconColor: Theme.of(context).colorScheme.primary,
        );
      }
    }
  }

  void _togglePin(Habit habit) async {
    // Вредная привычка не закрепляется: при зажатии ничего не происходит.
    if (habit.type == 'bad') return;
    // Пока идёт анимация перестановки — второй тап игнорируем: иначе
    // быстрые тапы складывали очередь обновлений и привычка «дёргалась».
    if (_pinBusy) return;
    _pinBusy = true;
    Haptics.medium();
    final willPin = !habit.pinned;
    // Направление «подъезда»: закреп — список идёт вверх, откреп — вниз.
    _pinDir = willPin ? 1 : -1;
    // 1) Мягко гасим текущую раскладку.
    await _pinFade.reverse();
    if (!mounted) {
      _pinBusy = false;
      return;
    }
    // 2) Применяем новый порядок …
    await _service.update(habit.copyWith(pinned: willPin));
    if (!mounted) {
      _pinBusy = false;
      return;
    }
    // 3) … и проявляем его в новом порядке.
    _pinFade.forward();
    _pinBusy = false;
    showBeautifulSnackBar(
      context,
      // Одна группа: закреп↔откреп при частых тапах плавно меняет ТЕКСТ
      // висящей плашки, а не плодит дублирующиеся снекбары.
      groupKey: 'habit_pin',
      message: willPin
          ? Translations.t('habitPinned', context, 'Habit pinned')
          : Translations.t('habitUnpinned', context, 'Habit unpinned'),
      icon: Icons.push_pin,
    );
  }

  /// Раздел стал активным — форсируем ресинк офсета таблетки.
  ///
  /// Keep-alive вкладка не присылает событий скролла, пока на ней ничего не
  /// двигают, а общий [sectionScrollOffset] мог остаться с устаревшей высотой
  /// другого раздела. Из-за этого таблетка разделов иногда исчезала при
  /// перезаходе и возвращалась только после первого ручного скролла.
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
    // Позиция на миг отваливается при пересборке страницы — не зная реальной
    // позиции, держим последнюю (настоящая приедет своим событием скролла).
    if (_pillCtrl.positions.length != 1) return;
    final v = _pillCtrl.offset;
    // В общий офсет пишет [reportSectionPillOffset] и только когда раздел
    // активен и карусель стоит ровно на нём: во время переезда высоту
    // таблетки ведёт Home интерполяцией между соседними разделами.
    reportSectionPillOffset(widget.pillIndex, v < 0 ? 0.0 : v);
  }

  void _setListScrolling(bool v) {
    if (_listScrolling.value != v) _listScrolling.value = v;
  }

  @override
  void dispose() {
    _dayTimer?.cancel();
    sectionAddActions.remove(widget.pillIndex);
    sectionCurrentIndex.removeListener(_onCurrentSectionChanged);
    _pillCtrl.removeListener(_syncPillOffset);
    _pillCtrl.dispose();
    _listScrolling.dispose();
    _fabVisible.dispose();
    _pinFade.dispose();
    SettingsService.perfectionismEnabled.removeListener(
      _onPerfectionismChanged,
    );
    WidgetsBinding.instance.removeObserver(this);
    _dragProxyY.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Возврат из фона: keep-alive восстановил позицию скролла, а общий
    // sectionScrollOffset мог остаться stale. Форсируем ресинк с реального
    // контроллера, чтобы таблетка встала по месту сразу, без пролистывания.
    if (state == AppLifecycleState.resumed) {
      // Телефон мог проспать полночь в фоне: таймер не всегда срабатывает,
      // и карточка возвращалась с ВЧЕРАШНИМИ точками серии — «скипнул день,
      // а стрик не исчез». Поэтому на возврате сразу нормализуем день и
      // перерисовываем: точки считаются из displayStreak и гаснут тем же
      // кадром, без ожидания таймера.
      _service.normalizeIfDayChanged();
      _watchDay();
      if (mounted) setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPillOffset();
      });
    }
  }

  void _showPerfFullScreen(String body, String title, Color color) {
    if (_perfScreenOpened) return;
    _perfScreenOpened = true;
    final theme = Theme.of(context);
    Navigator.of(context)
        .push(
          PageRouteBuilder(
            fullscreenDialog: true,
            transitionDuration: const Duration(milliseconds: 280),
            reverseTransitionDuration: const Duration(milliseconds: 220),
            pageBuilder: (context, animation, secondaryAnimation) => Scaffold(
              backgroundColor: theme.colorScheme.surface,
              body: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          color.withValues(alpha: 0.3),
                          color.withValues(alpha: 0.05),
                        ],
                      ),
                    ),
                  ),
                  // Летящая стая за плашкой — «как в уголке разработчика»:
                  // птицы спокойно скользят слева направо, машут вразнобой
                  // и мягко подпрыгивают на восходящих потоках. Клик не
                  // перехватывают, на производительность не давят: один
                  // репейт-контроллер под своим RepaintBoundary.
                  const Positioned.fill(
                    child: IgnorePointer(child: _PerfBirdFlock()),
                  ),
                  Column(
                    children: [
                      // Верхняя панель — во ВСЮ ширину (бока «допилены»):
                      // раньше карточка с отступами 12 слева и справа не
                      // доставала до краёв, и по бокам оставались щели, через
                      // которые проглядывали птицы — шапка выглядела
                      // обрубленной. Теперь она перекрывает всё, скруглены
                      // только нижние углы, а фон — ПОЛУПРОЗРАЧНОЕ стекло:
                      // стая мягко проходит под шапкой, а не за ней.
                      Container(
                        key: const ValueKey('perf_top_bar'),
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(24),
                          ),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color.lerp(
                                color,
                                Colors.black,
                                0.12,
                              )!.withValues(alpha: 0.88),
                              color.withValues(alpha: 0.80),
                              Color.lerp(
                                color,
                                Colors.white,
                                0.10,
                              )!.withValues(alpha: 0.74),
                            ],
                          ),
                          border: Border(
                            bottom: BorderSide(
                              color: Colors.white.withValues(alpha: 0.22),
                            ),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: color.withValues(alpha: 0.30),
                              blurRadius: 20,
                              spreadRadius: -4,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        padding: const EdgeInsets.fromLTRB(2, 4, 6, 12),
                        child: SafeArea(
                          bottom: false,
                          child: SizedBox(
                            height: 44,
                            child: Row(
                              children: [
                                // Белый «Назад» на цветной шапке: стрелка
                                // перекрашена через IconTheme, тултип —
                                // штатный SmoothTooltip.
                                IconTheme.merge(
                                  data: const IconThemeData(
                                    color: Colors.white,
                                    size: 22,
                                  ),
                                  child: const BackButtonTooltip(),
                                ),
                                Expanded(
                                  child: Text(
                                    title,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                                // Симметрия к кнопке «Назад» — заголовок
                                // остаётся ровно по центру шапки.
                                const SizedBox(width: 48),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Center(
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                18,
                                20,
                                24,
                              ),
                              decoration: BoxDecoration(
                                // Цитата на своей плашке «округлённый квадрат»:
                                // стеклянный вкладыш цвета темы + рама цвета
                                // плашки + мягкая тень в тон акцента.
                                borderRadius: BorderRadius.circular(18),
                                color: theme.colorScheme.surface.withValues(
                                  alpha: 0.66,
                                ),
                                border: Border.all(
                                  color: color.withValues(alpha: 0.5),
                                  width: 1.3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: color.withValues(alpha: 0.28),
                                    blurRadius: 26,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Верхняя панель плашки: мини-«квадратик» с
                                  // иконкой цитаты — задаёт ритм и перекликается
                                  // с обводкой карточки.
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      color: color.withValues(alpha: 0.16),
                                      border: Border.all(
                                        color: color.withValues(alpha: 0.45),
                                        width: 1.1,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.format_quote,
                                      size: 18,
                                      color: color,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    body,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(
                                          height: 1.6,
                                          color: theme.colorScheme.glassText,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
                  final curved = CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeInOut,
                  );
                  return FadeTransition(
                    opacity: curved,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.96, end: 1.0).animate(curved),
                      child: child,
                    ),
                  );
                },
          ),
        )
        .then((_) => _perfScreenOpened = false);
  }

  List<_PerfPlaque> _todaysPlaques() {
    // Подборка меняется раз в час (по _perfSeed), а build вызывается на
    // каждый скролл/пересборку — перемешивать список заново каждый кадр
    // бессмысленно. Кэшируем результат до смены «часа».
    final seed = _perfSeed();
    if (_perfCacheSeed == seed && _perfCache != null) return _perfCache!;
    final rng = Random(seed);
    final shuffled = List<_PerfPlaque>.from(_perfPlaques);
    for (int i = shuffled.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final tmp = shuffled[i];
      shuffled[i] = shuffled[j];
      shuffled[j] = tmp;
    }
    // Каждый день 4-6 карточек вместо 3 — более глубокий рандом.
    final count = min(shuffled.length, rng.nextInt(3) + 4);
    _perfCacheSeed = seed;
    return _perfCache = shuffled.sublist(0, count);
  }

  int? _perfCacheSeed;
  List<_PerfPlaque>? _perfCache;

  /// «Час» подборки перфекционизма: день + час. Меняется раз в час — по этому
  /// же числу анимируется смена карточек (кросс-фейд), поэтому подборка не
  /// «прыгает», а мягко перетекает в новую.
  int _perfSeed() {
    final now = DateTime.now();
    return now.year * 1000000 + now.month * 10000 + now.day * 100 + now.hour;
  }

  /// Глобальная сортировка привычек: pinned сверху, затем полезные перед
  /// вредными, внутри группы — по createdAt. Используется одновременно
  /// для отображения одной секции (если есть только один тип) и для
  /// маппинга локальных↔глобальных индексов при reorder в секциях.
  List<Habit> _orderForDisplay(List<Habit> habits) {
    // HabitService keeps the backing list with pinned items first.
    // Do not re-sort here, otherwise manual drag order is lost.
    return List<Habit>.from(habits);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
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
          final habits = _orderForDisplay(_service.habits);
          return Scaffold(
            // Без своего AppBar: белая полоса под таблеткой разделов убрана,
            // контент начинается сразу под ней.
            // Прозрачный фон: единая «skin»-подложка уже стоит в Home ПОД
            // PageView — она и есть тот единственный непрерывный фон, который
            // «задвигается» при прокрутке. Свой непрозрачный белый каждый
            // раздел дорисовывал СВОЙ блок под сворачивающейся таблеткой.
            backgroundColor: Colors.transparent,
            body: FabScrollListener(
              visible: sectionPillVisible,
              child: FabScrollListener(
                visible: _fabVisible,
                child: Column(
                  children: [
                    Expanded(
                      // Пока данные не загрузились — ничего не показываем
                      // (без кросс-фейда «пусто → список» на старте). Как
                      // только загрузились — список появляется сразу.
                      child: !_loaded
                          ? const SizedBox.shrink(
                              key: ValueKey('habits_loading'),
                            )
                          // Список и пустое состояние перетекают друг в друга
                          // кросс-фейдом: удалил последнюю привычку — карточка-
                          // совет проявляется, а не прыгает кадром (в будильниках
                          // и задачах это уже было, привычки выбивались).
                          : SectionEmptySwitcher(
                              child: habits.isNotEmpty
                                  ? SizedBox.expand(
                                      key: const ValueKey('list'),
                                      child: _buildBody(context, theme, habits),
                                    )
                                  // Пустое состояние — в своём скролле, как в
                                  // задачах и будильниках: верхний слот под
                                  // таблетку разделов, затем 12 до карточки
                                  // (их даёт kEmptyStatePadding внутри
                                  // PremiumEmptyState). Скролл нужен и для
                                  // pull-to-refresh на пустом экране, и чтобы
                                  // карточка не обрезалась на низком экране.
                                  : SectionEmptyState(
                                      key: const ValueKey('habits_empty'),
                                      child: _buildEmpty(context, theme),
                                    ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmpty(BuildContext context, ThemeData theme) {
    return PremiumEmptyState(
      key: const ValueKey('empty'),
      icon: Icons.spa_outlined,
      title: Translations.noHabitsOf(context),
      hint: Translations.t('emptyHabitHint', context),
      advice: Translations.t('emptyHabitAdvice', context),
      actionLabel: Translations.t('newHabit', context),
      accent: const Color(0xFF8E6DB8),
      onPressed: _addHabit,
    );
  }

  /// Тело списка привычек: либо один список, либо две секции Полезные/Вредные.
  ///
  /// Список — [CustomScrollView] из ЛЕНИВЫХ sliver'ов (как в задачах):
  /// строятся и раскладываются только видимые карточки. Раньше здесь был
  /// `SingleChildScrollView` + `Column`, который раскладывал СРАЗУ все
  /// карточки на каждом кадре прокрутки — на длинном списке медленный скролл
  /// читался как «экраны дёргаются».
  Widget _buildBody(BuildContext context, ThemeData theme, List<Habit> sorted) {
    final goodHabits = sorted.where((h) => h.type == 'good').toList();
    final badHabits = sorted.where((h) => h.type != 'good').toList();
    final splitSections = goodHabits.isNotEmpty && badHabits.isNotEmpty;

    final slivers = <Widget>[
      // Полоса «борьбы с неидеальным» раскрывается плавно (и на старте
      // синхронно уже присутствует — без резкого впрыгивания и мигания
      // после сплэша).
      SliverPadding(
        padding: const EdgeInsets.only(top: kSectionTopInset),
        sliver: SliverToBoxAdapter(
          child: AnimatedSize(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _perfectionismMode
                ? _buildPerfectionismStrip(context, theme)
                : const SizedBox.shrink(),
          ),
        ),
      ),
      // Одинаковый зазор до первой карточки (или до заголовка секции) — 12.
      // Полоса перфекционизма своего нижнего отступа больше не держит.
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
      if (splitSections) ...[
        _sectionHeaderSliver(
          context,
          theme,
          'habitsSectionGood',
          SectionTints.active(theme),
        ),
        ..._zoneSlivers(context, theme, goodHabits, sorted),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        _sectionHeaderSliver(
          context,
          theme,
          'habitsSectionBad',
          SectionTints.harmful(theme),
          headerKey: _badHeaderKey,
        ),
        ..._zoneSlivers(context, theme, badHabits, sorted),
      ] else ...[
        if (badHabits.isNotEmpty)
          SliverToBoxAdapter(child: SizedBox(key: _badHeaderKey, height: 0)),
        ..._zoneSlivers(context, theme, sorted, sorted),
      ],
      SliverToBoxAdapter(child: SizedBox(height: sectionBottomInset(context))),
    ];

    final scroll = CustomScrollView(
      key: const ValueKey('list'),
      controller: _pillCtrl,
      // AlwaysScrollable: потягивание для RefreshIndicator работает даже
      // при коротком списке — иначе жест «хватается» только у самого
      // края и при отпускании список дёргается.
      physics: FingerReorderScrollPhysics(() => _skipNativeHabitEdgeScroll),
      scrollCacheExtent: const ScrollCacheExtent.pixels(1500),
      // Внешний отступ 16 по бокам — общая сетка страницы, как у задач и
      // будильников: карточки, заголовки секций и полоса перфекционизма
      // стоят на одной вертикали (своего отступа у карточек больше нет).
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ],
    );

    // Прокрутка самого списка (depth 0) — сигнал для декора: пока листают,
    // полноэкранная стая птиц стоит. Вложенные горизонтальные ряды внутри
    // карточек (depth > 0) сюда не относятся.
    final withScrollSignal = NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth != 0) return false;
        if (n is ScrollStartNotification) {
          _setListScrolling(true);
        } else if (n is ScrollEndNotification) {
          _setListScrolling(false);
        }
        return false;
      },
      child: scroll,
    );

    // Плавная смена раскладки при закрепе/открепе: список мягко гаснет
    // (фейд + лёгкий «подъезд») и так же мягко проявляется уже в новом
    // порядке. Обёртка вокруг скролла, а не вокруг списка карточек: со
    // sliver'ами промежуточный box-слой не нужен.
    return AnimatedBuilder(
      animation: _pinFade,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_pinFade.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 12 * _pinDir),
            child: child,
          ),
        );
      },
      child: withScrollSignal,
    );
  }

  /// Бейдж победы над вредной привычкой — «Сегодня очищено».
  ///
  /// На светлой теме это прежняя «кровавая» таблетка (винный градиент +
  /// подтёки). На тёмной она читалась как мутное пятно — «убого»: почти
  /// прозрачный градиент гасил и подложку, и пятна. Поэтому на тёмной теме
  /// бейдж оформлен как капсула типа «Вредная» из формы привычки: плотный
  /// [ColorScheme.errorContainer], читаемый [ColorScheme.onErrorContainer]
  /// и мягкая error-тень. Тот же визуальный язык, без «грязной» подложки.
  Widget _cleanRun(BuildContext context, ThemeData theme, Habit habit) {
    final days = habit.record;
    final lang = LocaleProvider.of(context).languageCode;
    final unit = switch (lang) {
      'en' => days == 1 ? 'day' : 'days',
      'fr' => days == 1 ? 'jour' : 'jours',
      _ => days % 100 >= 11 && days % 100 <= 14 ? 'дней'
          : days % 10 == 1 ? 'день'
          : days % 10 >= 2 && days % 10 <= 4 ? 'дня' : 'дней',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Flexible(
            flex: 12,
            child: Align(
              widthFactor: 1,
              alignment: Alignment.centerLeft,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 460),
                curve: Curves.easeInOutSine,
                opacity: habit.doneToday ? 1 : .45,
                child: Semantics(
                  checked: habit.doneToday,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _erasedBadge(context, theme),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            flex: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(15),
                color: theme.colorScheme.primary.withValues(alpha: .045),
                border: Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: .32), width: 1.25,
                ),
              ),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TiltLabel(stable: true, child: Text(
                  Translations.t('bestCleanRun', context, 'Лучшая серия'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface.withValues(alpha: .64),
                  ),
                )),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  switchInCurve: Curves.easeInOutSine,
                  switchOutCurve: Curves.easeInOutSine,
                  layoutBuilder: (current, old) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [...old, ?current],
                  ),
                  child: TiltLabel(key: ValueKey(days), stable: true, child: Text(
                    '$days $unit',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface.withValues(alpha: .73),
                    ),
                  )),
                ),
              ],
            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _erasedBadge(BuildContext context, ThemeData theme) {
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size.square(16),
          painter: _ClearDayMark(
            isDark ? const Color(0xECFFACB2) : const Color(0xFFFFE1E3),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          Translations.t('todayErased', context, 'Сегодня очищено'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: isDark
                ? cs.onSurface.withValues(alpha: 0.74)
                : const Color(0xFFFFEEF0),
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            letterSpacing: .05,
          ),
        ),
      ],
    );
    return Padding(
      key: const ValueKey('erased_badge'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Align(
        widthFactor: 1,
        alignment: Alignment.centerLeft,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: isDark
              ? BloodSpeck.quiet(theme)
              : BloodSpeck.decoration(theme),
          child: isDark
              ? content
              : CustomPaint(painter: const BloodSpeckPainter(), child: content),
        ),
      ),
    );
  }

  /// Sliver-заголовок секции (Полезные/Вредные).
  Widget _sectionHeaderSliver(
    BuildContext context,
    ThemeData theme,
    String keyName,
    Color tint, {
    Key? headerKey,
  }) => SliverToBoxAdapter(
    child: KeyedSubtree(
      key: headerKey,
      child: _sectionHeader(context, theme, keyName, tint),
    ),
  );

  /// Зоны одной секции: закреплённые и незакреплённые — ФИЗИЧЕСКИ РАЗНЫЕ
  /// списки. Незакреплённую из нижней зоны в верхнюю перетащить нельзя
  /// в принципе — это разные sliver'ы, drag-прокси не пересекает границу.
  /// Внутри зоны порядок меняется.
  List<Widget> _zoneSlivers(
    BuildContext context,
    ThemeData theme,
    List<Habit> habits,
    List<Habit> sorted,
  ) {
    final pinned = habits.where((h) => h.pinned).toList();
    final unpinned = habits.where((h) => !h.pinned).toList();
    final out = <Widget>[];
    if (pinned.isNotEmpty) {
      out.add(_zoneSliver(context, theme, pinned, sorted));
    }
    if (pinned.isNotEmpty && unpinned.isNotEmpty) {
      out.add(const SliverToBoxAdapter(child: SizedBox(height: 8)));
    }
    if (unpinned.isNotEmpty) {
      out.add(_zoneSliver(context, theme, unpinned, sorted));
    }
    return out;
  }

  /// Одна переставляемая зона: ленивый [SliverReorderableList]. Локальный
  /// индекс зоны переводится в глобальный через [sorted] — так reorder
  /// сохраняет порядок и в секциях, и при закрепе.
  Widget _zoneSliver(
    BuildContext context,
    ThemeData theme,
    List<Habit> list,
    List<Habit> sorted,
  ) {
    final zone = '${list.first.type}:${list.first.pinned}';
    final indices = {for (var i = 0; i < list.length; i++) list[i].id: i};
    return SliverReorderableList(
      key: ValueKey('habit_reorder_$zone'),
      itemCount: list.length,
      findChildIndexCallback: (key) => dragChildIndex(key, indices, 'habit_'),
      onReorderStart: (_) {
        _habitDragEpoch++;
        _habitDragProxyChild = null;
        _habitDragProxyWidget = null;
        _habitDragProxyAnimation = null;
        _habitDragZone = zone;
        _habitDragOrder = list.map((habit) => habit.id).toList();
      },
      // Медленнее штатного автоскролла (по умолчанию 50): при подтаскивании
      // карточки к кромке список едет спокойно, а не «улетает» рывком.
      autoScrollerVelocityScalar: 12,
      proxyDecorator: (child, index, animation) {
        if (identical(child, _habitDragProxyChild) &&
            identical(animation, _habitDragProxyAnimation)) {
          return _habitDragProxyWidget!;
        }
        final epoch = _habitDragEpoch;
        _habitDragProxyChild = child;
        _habitDragProxyAnimation = animation;
        return _habitDragProxyWidget = DragProxyLifetime(
          onUnmounted: () {
            if (!mounted || epoch != _habitDragEpoch) return;
            _habitDragProxyChild = null;
            _habitDragProxyWidget = null;
            _habitDragProxyAnimation = null;
            _habitDragOrder = null;
            _habitDragZone = null;
            _dragProxyY.value = null;
          },
          child: buildDragProxy(
            child,
            theme,
            animation,
            onPosition: (y) {
              if (mounted && epoch == _habitDragEpoch) _dragProxyY.value = y;
            },
            softLift: true,
            clampY: _habitDragClamp,
          ),
        );
      },
      onReorderItem: (oldLocal, newLocal) {
        if (oldLocal < 0 ||
            oldLocal >= list.length ||
            newLocal < 0 ||
            newLocal > list.length) {
          return;
        }
        final live = _service.habits;
        if (live.length != sorted.length ||
            Iterable<int>.generate(
              sorted.length,
            ).any((i) => live[i].id != sorted[i].id)) {
          return;
        }
        final started = _habitDragOrder;
        if (started != null &&
            (_habitDragZone != zone ||
                started.length != list.length ||
                Iterable<int>.generate(
                  list.length,
                ).any((i) => list[i].id != started[i]))) {
          return;
        }
        // Локальный индекс (в зоне) → глобальный (в полном списке), чтобы
        // reorder сохранял порядок и внутри секции, и при закрепе.
        final oldGlobal = sorted.indexOf(list[oldLocal]);
        if (oldGlobal < 0) return;
        int newGlobal;
        if (newLocal >= list.length) {
          newGlobal = sorted.indexOf(list.last);
        } else {
          newGlobal = sorted.indexOf(list[newLocal]);
          if (newGlobal < 0) newGlobal = oldGlobal;
        }
        if (newGlobal == oldGlobal) return;
        _service.reorder(oldGlobal, newGlobal);
      },
      itemBuilder: (context, i) => KeyedSubtree(
        key: ValueKey('habit_${list[i].id}'),
        child: _buildHabitCard(context, theme, list, i),
      ),
    );
  }

  Widget _sectionHeader(
    BuildContext context,
    ThemeData theme,
    String keyName,
    Color tint,
  ) {
    final row = Padding(
      padding: EdgeInsets.fromLTRB(0, 4, 0, keyName == 'habitsSectionBad' ? 21 : 12),
      child: Row(
        children: [
          // Точка-маркер в тон секции: заголовок читается как «начало списка»
          // и не сливается с карточками ниже.
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tint,
              boxShadow: [
                BoxShadow(
                  color: tint.withValues(alpha: 0.45),
                  blurRadius: 6,
                  spreadRadius: 0.5,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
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
    // Плавное «расступание»: пока перетаскиваемая карточка проходит сквозь
    // заголовок, текст мягко уходит в прозрачность — карточка проходит
    // «сквозь» него, а не резко вытесняет. Вне драга (proxyY == null)
    // заголовок полностью непрозрачен.
    return ValueListenableBuilder<double?>(
      valueListenable: _dragProxyY,
      child: row,
      builder: (headerContext, proxyY, child) {
        double opacity = 1.0;
        if (proxyY != null) {
          final box = headerContext.findRenderObject() as RenderBox?;
          if (box != null && box.attached && box.hasSize) {
            final top = box.localToGlobal(Offset.zero).dy;
            // Центр карточки-прокси: её верх плюс ~60 (высота карточки).
            final proxyCenter = proxyY + 60;
            final dist = ((top + box.size.height / 2) - proxyCenter).abs();
            // Вплотную — почти прозрачно; дальше ~150 px — нормально.
            final proximity = (1 - (dist - 30) / 120)
                .clamp(0.0, 1.0)
                .toDouble();
            opacity = 1.0 - 0.82 * proximity;
          }
        }
        return AnimatedOpacity(
          opacity: opacity,
          curve: Curves.easeInOutSine,
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 280,
          ),
          child: child,
        );
      },
    );
  }

  /// Глобальная Y-позиция drag-прокси (null — драга нет): заголовки секций
  /// мягко «расступаются», пока карточка проходит сквозь них.
  final ValueNotifier<double?> _dragProxyY = ValueNotifier<double?>(null);

  /// Заголовок «Вредные». По нему карточка останавливается и не едет
  /// в чужую секцию, даже если палец уже там.
  final GlobalKey _badHeaderKey = GlobalKey();

  Rect? _habitDragClamp() {
    final zone = _habitDragZone;
    if (zone == null) return null;
    final box = _badHeaderKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    final top = box.localToGlobal(Offset.zero).dy;
    if (zone.startsWith('good:')) {
      return Rect.fromLTRB(0, double.negativeInfinity, 0, top + habitLowerTravel);
    }
    // The title fades under the overlay. Keep the list layout unchanged.
    return Rect.fromLTRB(0, top + box.size.height - habitEdgeTravel, 0, double.infinity);
  }

  DateTime? _lastHabitTap;

  Future<void> _tapHabitOnce(Habit habit) async {
    final now = DateTime.now();
    if (_lastHabitTap != null &&
        now.difference(_lastHabitTap!) < const Duration(milliseconds: 500)) {
      return;
    }
    _lastHabitTap = now;
    Sounds.success();
    // HabitService notifies the list synchronously, before persisting.
    await _persist(() => _service.toggle(habit.id));
  }

  /// Карточка привычки в зоне списка. [index] — позиция в ЭТОЙ зоне
  /// (локальная), её же использует drag-ручка: зона — отдельный
  /// [SliverReorderableList], поэтому локальный индекс и есть drag-индекс.
  Widget _buildHabitCard(
    BuildContext context,
    ThemeData theme,
    List<Habit> habits,
    int index,
  ) {
    final habit = habits[index];
    final effectiveStreak = _service.displayStreak(habit);
    final dragIndex = index;
    // SwipeToDelete already isolates this card from the rest of the list.
    final inner = SwipeToDelete(
      // Ключ теперь на внешнем StaggerIn (см. itemBuilder).
      // Ключ обязан быть уникальным в пределах всего поддерева,
      // поэтому используем сам id привычки — он одинаков для Flat и Section.
      dismissKey: ValueKey('dismiss_${habit.id}'),
      // Фон удаления = границы карточки (у неё margin снизу 8, см. Card ниже).
      inset: const EdgeInsets.only(bottom: 8),
      confirmDismiss: (_) async =>
          await showAgyshaDeleteConfirm(context, undoAvailable: true) ?? false,
      onDismissed: (_) => _deleteHabit(habit),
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
        liquidCard: true,
        smoothPressOverlay: true,
        deferToChildPress: true,
        matchTiltTiming: true,
        duration: const Duration(milliseconds: 550),
        releaseDuration: const Duration(milliseconds: 765),
        child: Card(
          key: ValueKey('card_${habit.id}'),
          elevation: 0,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: .065),
              width: .8,
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          // Горизонтальный отступ перенесён в padding списка — карточка
          // вплотную к item'у, обводка при драге её не перекрывает.
          margin: const EdgeInsets.only(bottom: 8),
          // Подложка отдачи — ПОД содержимым: тон набегает под пальцем,
          // а значки, текст и полоски остаются чистыми (раньше слой лежал
          // поверх карточки и «накрывал» значки полупрозрачной плёнкой).
          child: PressTintBehind(
            radius: BorderRadius.circular(20),
            strength: 0.10,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Фиксированная ширина слота: при смене пин↔драг-хэндл текст
                // не сдвигается, а сам значок меняется кросс-фейдом + scale.
                SizedBox(
                  width: 36,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Галка СВЕРХУ драг-хэндла (одна колонка 36 dp): текст
                        // получает всю оставшуюся ширину и умещается целиком.
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Padding(
                              padding: EdgeInsets.zero,
                              // Защита от двойного срабатывания — в _tapHabitOnce.
                              child: Builder(
                                builder: (insideCard) => Listener(
                                  onPointerDown: (event) =>
                                      PressScale.claimContact(
                                        insideCard,
                                        event.pointer,
                                      ),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    key: ValueKey('habit_toggle_${habit.id}'),
                                    onTap: () => _tapHabitOnce(habit),
                                    // Чистая тематическая обводка большого значка
                                    // (без IconRing — он сдвигал layout). Кольцо на
                                    // самом кружке, без внешнего зазора.
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 365,
                                      ),
                                      curve: Curves.easeInOutSine,
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: habit.doneToday
                                            ? theme.colorScheme.primary
                                            : Colors.transparent,
                                        // Красивая обводка: выбранная — primary (яркая),
                                        // не выбранная — тематический outline (мягкий).
                                        border: Border.all(
                                          color: habit.doneToday
                                              ? theme.colorScheme.primary
                                              : theme.colorScheme.outline,
                                          width: 2,
                                        ),
                                      ),
                                      // Плавная смена значка: привычка → галка с лёгким
                                      // «попом» (fade + scale), а не резкий щелчок.
                                      child: AnimatedSwitcher(
                                        duration: const Duration(
                                          milliseconds: 365,
                                        ),
                                        switchInCurve: Curves.easeInOutSine,
                                        switchOutCurve: Curves.easeInOutSine,
                                        transitionBuilder: (child, animation) =>
                                            ScaleTransition(
                                              scale: animation.drive(
                                                Tween(begin: .975, end: 1.0),
                                              ),
                                              child: FadeTransition(
                                                opacity: animation,
                                                child: child,
                                              ),
                                            ),
                                        child: habit.doneToday
                                            ? Icon(
                                                Icons.check,
                                                key: const ValueKey(
                                                  'habit_done_check',
                                                ),
                                                size: 21,
                                                color:
                                                    theme.colorScheme.onPrimary,
                                              )
                                            : Icon(
                                                habit.icon,
                                                key: const ValueKey(
                                                  'habit_icon',
                                                ),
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
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        // Драг-хэндл / пин — снизу.
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 280),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  scale: animation,
                                  child: child,
                                ),
                              ),
                          child: habit.pinned
                              ? const Padding(
                                  key: ValueKey('pin'),
                                  padding: EdgeInsets.symmetric(horizontal: 5),
                                  child: Icon(
                                    Icons.push_pin,
                                    size: 22,
                                    color: Colors.grey,
                                  ),
                                )
                              : _HabitDragHandle(
                                  index: dragIndex,
                                  updateWithoutNativeEdgeScroll:
                                      _updateHabitDrag,
                                  sectionBounds: _habitDragClamp,
                                  child: PressScale(
                                    pressedScale: 0.92,
                                    enableTilt: true,
                                    maxTiltAngle: 0.12,
                                    duration: const Duration(milliseconds: 220),
                                    releaseDuration: const Duration(
                                      milliseconds: 380,
                                    ),
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 5,
                                      ),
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
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // onTap: triple tap = reset streak (_handleHabitTap).
                    // onLongPress: hold 6s = pin/unpin habit.
                    // Drag-handle uses ReorderableDelayedDragStartListener
                    // (long-press first) so Dismissible horizontal
                    // swipe-to-delete on the Card stays unambiguous.
                    onTap: () => _handleHabitTap(habit),
                    onLongPress: () => _togglePin(habit),
                    child: Padding(
                      // Тот же ритм отступов, что в задачах (4,12,10,8):
                      // карточка привычек не «скукожена» относительно задач.
                      padding: const EdgeInsets.fromLTRB(4, 12, 10, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Занимаем справа только ширину видимых действий.
                          CardTitleActions(
                            actionHeight:
                                habit.notes.isNotEmpty ||
                                    (habit.type == 'good' &&
                                        habit.status.isNotEmpty)
                                ? 50
                                : 26,
                            title: AnimatedStrikeText(
                              text: habit.name,
                              style: StrikeStyle.textStyle(
                                theme,
                                fontSize: 22.5,
                                height: 1.3,
                              ),
                              // Тот же масштаб шрифта, что рендерит текст:
                              // иначе линии зачёркивания при системном
                              // масштабе ≠ 1.0 не совпадают со строками.
                              textScaler: MediaQuery.textScalerOf(context),
                              struck: habit.doneToday,
                              // Текст в отмеченном состоянии — заметно
                              // полупрозрачный (а не просто другой оттенок):
                              // прозрачность едет вместе с линией.
                              struckColor: StrikeStyle.textColor(theme),
                              strikeColor: StrikeStyle.lineColor(theme),
                              maxLines: null,
                            ),
                            actions: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Текст напоминания в списке НЕ показываем —
                                // только колокольчик. Кружок в тон соседних
                                // кнопок (карандаш/раскрытие): та же
                                // полупрозрачная подложка primaryContainer.
                                if (habit.reminderTime != null)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      end: 4,
                                    ),
                                    child: Container(
                                      key: const ValueKey('remind_all_chip'),
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: theme
                                            .colorScheme
                                            .primaryContainer
                                            .withValues(alpha: 0.18),
                                      ),
                                      child: Icon(
                                        Icons.notifications_active_outlined,
                                        size: 15,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    // Кнопка раскрытия есть только если
                                    // реально есть что показывать: заметки
                                    // — всегда; статус — только у полезной
                                    // привычки (у вредной статус не
                                    // отображается, поэтому и кнопки нет).
                                    if (habit.notes.isNotEmpty ||
                                        (habit.type == 'good' &&
                                            habit.status.isNotEmpty))
                                      _compactIconButton(
                                        cornerRipple: true,
                                        icon: Icons.keyboard_arrow_down,
                                        rotation:
                                            (_expandedNotes[habit.id] ?? false)
                                            ? 3.14159 // пи — стрелка вверх
                                            : 0,
                                        color:
                                            (_expandedNotes[habit.id] ?? false)
                                            ? theme.colorScheme.primary
                                            : theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                        onPressed: () => setState(
                                          () => _expandedNotes[habit.id] =
                                              !(_expandedNotes[habit.id] ??
                                                  false),
                                        ),
                                      ),
                                    const SizedBox(height: 2),
                                    _compactIconButton(
                                      icon: Icons.edit_outlined,
                                      color: theme.colorScheme.onSurfaceVariant,
                                      onPressed: () => _editHabit(habit),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          AnimatedSwitcher(
                            // Reserve the 10 dp streak plus its 6 + 2 dp padding.
                            // The controls stay centred as the first dot fades in.
                            layoutBuilder: (current, previous) => ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: habit.type == 'good' ? 18 : 0,
                              ),
                              child: AnimatedSwitcher.defaultLayoutBuilder(
                                current,
                                previous,
                              ),
                            ),
                            duration: const Duration(milliseconds: 350),
                            switchInCurve: Curves.easeInOutSine,
                            switchOutCurve: Curves.easeInOutSine,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SizeTransition(
                                    sizeFactor: animation,
                                    alignment: Alignment.topCenter,
                                    child: child,
                                  ),
                                ),
                            child: habit.type == 'good'
                                ? (effectiveStreak > 0
                                      ? Padding(
                                          key: const ValueKey('streak_dots'),
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                            bottom: 2,
                                          ),
                                          child: Row(
                                            children: List.generate(7, (index) {
                                              final isDone =
                                                  effectiveStreak > (6 - index);
                                              return AnimatedContainer(
                                                duration: const Duration(
                                                  milliseconds: 320,
                                                ),
                                                curve: Curves.easeOut,
                                                margin: const EdgeInsets.only(
                                                  right: 6,
                                                ),
                                                width: 10,
                                                height: 10,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: isDone
                                                      ? theme
                                                            .colorScheme
                                                            .primary
                                                      : theme
                                                            .colorScheme
                                                            .surfaceContainerHighest,
                                                ),
                                              );
                                            }),
                                          ),
                                        )
                                      : const SizedBox.shrink(
                                          key: ValueKey('streak_empty'),
                                        ))
                                : _cleanRun(context, theme, habit),
                          ),
                          // Раскрытие/закрытие заметки: высота и прозрачность
                          // едут ВМЕСТЕ по одной кривой (Align.heightFactor +
                          // Opacity), поэтому при закрытии панель не «исчезает
                          // мгновенно», а так же плавно сжимается и растворяется,
                          // как раскрывалась.
                          // 760 мс (было 480): вход и выход — одна мягкая волна
                          // (easeInOutCubic), без рывка в конце.
                          // Раскрытие/закрытие заметки: глубокая, роскошная плавная анимация
                          // (AnimatedCrossFade) за 760 мс по Curves.easeInOutCubic:
                          // при закрытии карточка плавно растворяется и сжимается,
                          // в полной гармонии с плавным 760 мс поворотом стрелочки.
                          if (habit.notes.isNotEmpty ||
                              (habit.type == 'good' && habit.status.isNotEmpty) ||
                              (_expandedNotes[habit.id] ?? false))
                            AnimatedCrossFade(
                              duration: const Duration(milliseconds: 760),
                              firstCurve: Curves.easeInOutCubic,
                              secondCurve: Curves.easeInOutCubic,
                              sizeCurve: Curves.easeInOutCubic,
                              crossFadeState:
                                  (_expandedNotes[habit.id] ?? false) &&
                                      (habit.notes.isNotEmpty ||
                                          (habit.type == 'good' && habit.status.isNotEmpty))
                                  ? CrossFadeState.showFirst
                                  : CrossFadeState.showSecond,
                              firstChild: Padding(
                                padding: const EdgeInsets.only(
                                  top: 6,
                                  bottom: 4,
                                ),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: theme
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (habit.type == 'good' &&
                                          habit.status.isNotEmpty) ...[
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Icon(
                                              Icons.lightbulb,
                                              size: 16,
                                              color: theme.colorScheme.primary,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: TiltLabel(
                                                child: Text(
                                                  habit.status,
                                                  style: theme
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        color: theme
                                                            .colorScheme
                                                            .onSurface,
                                                        height: 1.5,
                                                      ),
                                                  softWrap: true,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (habit.notes.isNotEmpty)
                                          const SizedBox(height: 8),
                                      ],
                                      CardTextChange(
                                        text: habit.notes,
                                        resize: false,
                                        child: habit.notes.isEmpty
                                            ? const SizedBox.shrink()
                                            : TiltLabel(
                                          stable: true,
                                          child: Text(
                                            habit.notes,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .glassText,
                                                  height: 1.5,
                                                ),
                                            softWrap: true,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              secondChild: const SizedBox(
                                width: double.infinity,
                                height: 0,
                              ),
                            ),
                          _daysRow(habit, theme, context),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return inner;
  }

  /// Оформление таблетки «Сегодня очищено» — аккуратный стеклянный бейдж
  /// в фирменном оттенке текущей темы (не «кровавый»): тонкая полупрозрачная
  /// заливка + светлая кромка + лёгкий внутренний блик сверху. Бейдж
  /// Ряд дней недели: активные дни привычки подсвечены компактными кружками.
  Widget _daysRow(Habit habit, ThemeData theme, BuildContext context) {
    if (habit.activeDays.isEmpty) return const SizedBox.shrink();
    final names = Translations.dayNames(context);
    final cs = theme.colorScheme;
    return Padding(
      // Компактнее (было 24 px кружки с шагом 5): ряд дней стал мельче и
      // «спокойнее» по цвету — не спорит с названием привычки.
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: List.generate(7, (i) {
          final day = i + 1;
          final active = habit.activeDays.contains(day);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            width: 18,
            height: 18,
            margin: const EdgeInsets.only(right: 3.5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active
                  ? cs.primary.withValues(alpha: 0.16)
                  : cs.onSurfaceVariant.withValues(alpha: 0.045),
              border: Border.all(
                color: active
                    ? cs.primary.withValues(alpha: 0.42)
                    : cs.outlineVariant.withValues(alpha: 0.22),
                width: active ? 1.1 : 0.8,
              ),
            ),
            child: Text(
              names[i][0].toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 9.5,
                height: 1,
                letterSpacing: 0,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active
                    ? cs.primary
                    : cs.onSurfaceVariant.withValues(alpha: 0.42),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _compactIconButton({
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
    double rotation = 0,
    bool cornerRipple = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    // Иконка + плавный поворот и плавная смена цвета, синхронные с анимацией заметки (760 мс)
    final rotatingIcon = AnimatedRotation(
      turns: rotation / 3.14159 / 2,
      duration: const Duration(milliseconds: 760),
      curve: Curves.easeInOutCubic,
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: color),
        duration: const Duration(milliseconds: 760),
        curve: Curves.easeInOutCubic,
        builder: (context, c, _) => Icon(icon, size: 16, color: c),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: PressScale(
        pressedScale: 0.90,
        enableTilt: true,
        maxTiltAngle: 0.30,
        duration: const Duration(milliseconds: 200),
        releaseDuration: const Duration(milliseconds: 280),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: rotatingIcon,
            ),
          ),
        ),
      ),
    );
  }

  /// Полоса перфекционизма: 4-6 карточек-напоминаний на сегодня.
  Widget _buildPerfectionismStrip(BuildContext context, ThemeData theme) {
    final plaques = _todaysPlaques();
    final seed = _perfSeed();
    return Padding(
      // Нижнего отступа больше нет: зазор до первой карточки/заголовка даёт
      // общий 12-высотный слот списка, одинаковый во всех трёх разделах.
      padding: EdgeInsets.zero,
      // Полоса перфекционизма — своя «сцена»: мягкая подложка цвета темы,
      // скруглённые углы и летящая стая НА ФОНЕ (как канарейка в уголке
      // разработчика). Птицы живут под содержимым, клики не ловят.
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      theme.colorScheme.primary.withValues(alpha: 0.075),
                      theme.colorScheme.tertiary.withValues(alpha: 0.045),
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                // Стая тикает только когда раздел привычек реально на
                // экране: на других вкладках PageView держит страницу
                // живой, и вечный repeat() жег кадры впустую.
                child: ValueListenableBuilder<int>(
                  valueListenable: sectionCurrentIndex,
                  builder: (context, idx, _) => ValueListenableBuilder<bool>(
                    valueListenable: _listScrolling,
                    // Стая встаёт на время прокрутки списка: это полноэкранный
                    // CustomPaint (репейт ~60 раз в секунду), и вместе со
                    // скроллом он забирал кадровый бюджет — отсюда «стопорится
                    // при листании». Остановка не видна глазу (декор за
                    // карточками), а кадры освобождаются.
                    builder: (context, scrolling, _) => _PerfBirdFlock(
                      key: const ValueKey('perf_birds'),
                      active: idx == 1 && !scrolling,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.auto_awesome,
                          size: 15,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          Translations.t('perfectionism', context),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Смена подборки (раз в час) — мягким кросс-фейдом: старые
                  // карточки растворяются, новые так же плавно приходят на их место.
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 700),
                    switchInCurve: Curves.easeInOutCubic,
                    switchOutCurve: Curves.easeInOutCubic,
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [...previous, ?current],
                    ),
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0.06, 0),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: SizedBox(
                      key: ValueKey('perf_strip_$seed'),
                      // 122 (было 118): содержимое карточки (бейдж иконки,
                      // заголовок и две строки текста) не помещалось в
                      // прежнюю высоту — колонка переполнялась на ~2 px и
                      // под текстом появлялась полоса обрезки.
                      height: 122,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        itemCount: plaques.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, i) {
                          final p = plaques[i];
                          return SmoothHover(
                            hoverScale: 1.025,
                            duration: const Duration(milliseconds: 280),
                            pressAlignment: Alignment.center,
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(18),
                                splashFactory: InkRipple.splashFactory,
                                onTap: () => _showPerfFullScreen(
                                  Translations.t(p.bodyKey, context),
                                  Translations.t(p.titleKey, context),
                                  p.color,
                                ),
                                child: Container(
                                  width: 160,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        p.color.withValues(alpha: 0.22),
                                        p.color.withValues(alpha: 0.06),
                                      ],
                                    ),
                                    border: Border.all(
                                      color: p.color.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          color: p.color.withValues(
                                            alpha: 0.14,
                                          ),
                                          border: Border.all(
                                            color: p.color.withValues(
                                              alpha: 0.4,
                                            ),
                                            width: 1.1,
                                          ),
                                        ),
                                        child: Icon(
                                          p.icon,
                                          size: 20,
                                          color: p.color,
                                        ),
                                      ),
                                      const SizedBox(height: 7),
                                      Text(
                                        Translations.t(p.titleKey, context),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color:
                                                  theme.colorScheme.glassText,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        Translations.t(p.shortKey, context),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              height: 1.2,
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Drag-ручка карточки привычки: долгое нажатие начинает перетаскивание
/// в ReorderableListView (index — позиция в текущем списке).
class _HabitDragHandle extends StatelessWidget {
  final int index;
  final Widget child;
  final void Function(VoidCallback) updateWithoutNativeEdgeScroll;

  final Rect? Function() sectionBounds;

  const _HabitDragHandle({
    required this.sectionBounds,
    required this.index,
    required this.child,
    required this.updateWithoutNativeEdgeScroll,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      // Only the handle responds to this contact. Flutter mounts a new row
      // in the drag overlay; tilting the old row underneath would make the
      // entire card snap flat at the handoff.
      onPointerDown: (event) => PressScale.claimContact(context, event.pointer),
      child: FingerReorderDragStartListener(
        index: index,
        wholeRow: false,
        sectionBounds: sectionBounds,
        updateWithoutNativeEdgeScroll: updateWithoutNativeEdgeScroll,
        child: child,
      ),
    );
  }
}

/// Летящая стая для фуллскрина таблички перфекционизма.
///
/// Птицы — лёгкие росчерки: точка-тельце и две дуги-крыла, взмах по
/// синусу, у каждой свой темп, высота и фаза. Один репейт-контроллер
/// на цикл в 11 секунд, стая живёт под RepaintBoundary — остальной
/// экран не перерисовывается. Раскладка детерминирована (фиксированные
/// параметры), поэтому между открытиями стая не «перепрыгивает».
class _PerfBirdFlock extends StatefulWidget {
  /// Тикать ли стаю. На невидимой вкладке контроллер стоит — иначе
  /// постоянный repeat() держит кадры и греет телефон.
  final bool active;
  const _PerfBirdFlock({super.key, this.active = true});

  @override
  State<_PerfBirdFlock> createState() => _PerfBirdFlockState();
}

class _PerfBirdFlockState extends State<_PerfBirdFlock>
    with SingleTickerProviderStateMixin, MotionAwareRepeat {
  late final AnimationController _ctrl = AnimationController(
    // Стая птиц — декор на 11 с; 60 тиков в секунду на 120-герцовом экране
    // дают тот же глазом плавный полёт за половину кадрового бюджета
    // (растр кадра на Mali упирается в 8–11 мс при бюджете 8.3 мс).
    vsync: MotionPrefs.capped(this),
    duration: const Duration(milliseconds: 11000),
  );

  @override
  void initState() {
    super.initState();
    watchMotion();
    // motionPaused учитывает и модалку поверх экрана ([MotionAwareRepeat]):
    // под открытым листом/диалогом стая стоит, а не жжёт кадр впустую.
    if (widget.active && !motionPaused) _ctrl.repeat();
  }

  @override
  void onMotionChanged() {
    if (widget.active && !motionPaused) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else if (_ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void didUpdateWidget(covariant _PerfBirdFlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    if (widget.active) {
      if (!motionPaused) _ctrl.repeat();
    } else {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // В светлом фоне — приглушённый цвет чернил, в тёмном — белёсые
    // птицы: в обоих темах стая читается, но не кричит.
    final ink = Theme.of(context).brightness == Brightness.dark
        ? Colors.white.withValues(alpha: 0.55)
        : Colors.black.withValues(alpha: 0.24);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) => CustomPaint(
          size: Size.infinite,
          painter: _BirdFlockPainter(t: _ctrl.value, color: ink),
        ),
      ),
    );
  }
}

/// Параметры одной птицы стаи: старт по горизонтали, высота, темп
/// дрейфа (доля ширины за цикл), амплитуда/частота покачивания,
/// масштаб размаха, частота взмаха и фазовый сдвиг — всё константой,
/// без Random: раскладка стабильна между запусками.
class _FlockBird {
  final double x0;
  final double y0;
  final double drift;
  final double bobAmp;
  final double bobHz;
  final double scale;
  final double flapHz;
  final double phase;

  const _FlockBird({
    required this.x0,
    required this.y0,
    required this.drift,
    required this.bobAmp,
    required this.bobHz,
    required this.scale,
    required this.flapHz,
    required this.phase,
  });
}

/// Кромки окна стаи: у самых краёв прозрачность падает до нуля, поэтому
/// птица НЕ сечётся обрезкой плашки, а мягко входит в окно и так же мягко
/// уходит. Константа публичная — на неё опирается регресс-тест.
const List<double> perfFlockEdgeStops = <double>[0.0, 0.10, 0.90, 1.0];

class _BirdFlockPainter extends CustomPainter {
  final double t;
  final Color color;

  const _BirdFlockPainter({required this.t, required this.color});

  static const _birds = <_FlockBird>[
    _FlockBird(
      x0: 0.02,
      y0: 0.30,
      drift: 0.12,
      bobAmp: 0.018,
      bobHz: 0.30,
      scale: 1.00,
      flapHz: 1.9,
      phase: 0.0,
    ),
    _FlockBird(
      x0: 0.30,
      y0: 0.17,
      drift: 0.15,
      bobAmp: 0.026,
      bobHz: 0.22,
      scale: 0.76,
      flapHz: 2.4,
      phase: 2.1,
    ),
    _FlockBird(
      x0: 0.55,
      y0: 0.25,
      drift: 0.13,
      bobAmp: 0.022,
      bobHz: 0.27,
      scale: 0.90,
      flapHz: 2.1,
      phase: 4.2,
    ),
    _FlockBird(
      x0: 0.74,
      y0: 0.12,
      drift: 0.11,
      bobAmp: 0.020,
      bobHz: 0.19,
      scale: 0.64,
      flapHz: 2.7,
      phase: 1.1,
    ),
    _FlockBird(
      x0: 0.16,
      y0: 0.38,
      drift: 0.16,
      bobAmp: 0.030,
      bobHz: 0.24,
      scale: 0.84,
      flapHz: 2.2,
      phase: 5.3,
    ),
  ];

  /// Плавная кромка стаи: у самых краёв окна птицы проявляются и гаснут, а
  /// не «секаются» обрезкой по границе. Раньше [ClipRRect] рубил птицу
  /// пополам — на входе/выходе из плашки это читалось как мигание. Теперь
  /// одна и та же прозрачность на краях работает и для крыльев (штрих), и
  /// для телец (заливка) — птица мягко «входит» в окно и так же мягко уходит.
  Shader _edgeFade(Size size) {
    final clear = color.withValues(alpha: 0);
    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [clear, color, color, clear],
      stops: perfFlockEdgeStops,
    ).createShader(Offset.zero & size);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fade = _edgeFade(size);
    final paint = Paint()
      ..shader = fade
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (final bird in _birds) {
      // Горизонталь: дрейф с заворотом за край (чуть за границу, чтобы
      // появление/исчезание не секало глаз).
      final fx = ((bird.x0 + t * bird.drift) % 1.3) - 0.15;
      final px = fx * size.width;
      // Вертикаль: базовая высота + покачивание на «потоках».
      final fy =
          bird.y0 +
          bird.bobAmp * sin(2 * pi * (t * bird.bobHz + bird.phase * 0.31));
      final py = fy * size.height;

      final span = size.width * 0.020 * bird.scale;
      final lift = sin(2 * pi * (t * bird.flapHz + bird.phase * 1.7));

      paint.strokeWidth = (span * 0.18).clamp(1.4, 2.2);

      final path = Path()
        // Левое крыло: от тела нарисованной дугой к концу.
        ..moveTo(px, py)
        ..quadraticBezierTo(
          px - span * 0.45,
          py - lift * span * 0.45 - span * 0.18,
          px - span,
          py - lift * span * 0.75 - span * 0.28,
        )
        // Правое крыло — зеркально.
        ..moveTo(px, py)
        ..quadraticBezierTo(
          px + span * 0.45,
          py - lift * span * 0.45 - span * 0.18,
          px + span,
          py - lift * span * 0.75 - span * 0.28,
        );
      canvas.drawPath(path, paint);

      // Тельце: маленькая капля под центром взмаха.
      canvas.drawCircle(
        Offset(px, py + span * 0.06),
        span * 0.11,
        Paint()..shader = fade,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BirdFlockPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.color != color;
}

// A droplet with a leaf-shaped cutout, drawn at the badge's display size.
class _ClearDayMark extends CustomPainter {
  const _ClearDayMark(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(12, 1)
      ..cubicTo(10, 4, 3.5, 10, 3.5, 14)
      ..cubicTo(3.5, 25, 20.5, 25, 20.5, 14)
      ..cubicTo(20.5, 10, 14, 4, 12, 1)
      ..close()
      ..moveTo(8, 18)
      ..quadraticBezierTo(6.5, 11, 16.8, 9.5)
      ..quadraticBezierTo(17.5, 18, 10, 18.8)
      ..lineTo(14, 13)
      ..close();
    canvas.drawPath(path, Paint()..color = ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ClearDayMark old) => old.ink != ink;
}
