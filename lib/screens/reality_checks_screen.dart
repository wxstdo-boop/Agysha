import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../services/sounds.dart';
import '../models/reality_check.dart';
import '../main.dart';
import '../services/reality_check_service.dart';
import '../services/habit_service.dart';
import '../services/task_service.dart';
import '../l10n/translations.dart';
import '../widgets/card_title_actions.dart';
import '../widgets/animated_strike_text.dart';
import '../widgets/strike_style.dart';
import '../widgets/section_pill.dart';
import '../widgets/swipe_to_delete.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../widgets/volumetric_switch.dart';
import '../widgets/manual_time_dialog.dart';
import '../widgets/norm_sheet.dart' show NormSliderThumb;
import '../utils/motion_prefs.dart';
import '../utils/design_tokens.dart' show GlassTextColors;
import '../utils/spring_math.dart';
import '../utils/markdown_text.dart' show sanitizeTextForWrap;
import '../utils/page_transitions.dart';
import '../utils/snackbar.dart';
import '../utils/time_format.dart';
import '../widgets/animated_fab_row.dart';
import '../widgets/premium_empty_state.dart';
import 'add_reality_check_screen.dart';
import '../widgets/agysha_confirm_dialog.dart';
import '../widgets/smooth_tooltip.dart' show SmoothTooltip;

class RealityChecksScreen extends StatefulWidget {
  final ValueNotifier<double>? scrollOffset;

  /// Индекс этого раздела в PageView — ключ в sectionOffsetByPage.
  final int pillIndex;

  /// Optional isolated service for previews and widget tests.
  final RealityCheckService? service;
  const RealityChecksScreen({
    super.key,
    this.scrollOffset,
    this.pillIndex = 0,
    this.service,
  });

  @override
  State<RealityChecksScreen> createState() => _RealityChecksScreenState();
}

class _RealityChecksScreenState extends State<RealityChecksScreen>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late final _service = widget.service ?? RealityCheckService();
  final _habitSvc = HabitService();
  final _taskSvc = TaskService();
  // FAB-ряд прячется при прокрутке вниз и плавно возвращается у верха.
  final ValueNotifier<bool> _fabVisible = ValueNotifier<bool>(true);
  // Данные ещё не загружены: не показываем пустое состояние до готовности
  // сервиса (иначе после сплэша раздел мигает «пусто → список»).
  bool _loaded = false;
  final ScrollController _pillCtrl = ScrollController();
  List<TimeOfDay> _lastRangeSchedule = const [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pillCtrl.addListener(_syncPillOffset);
    // Данные уже загружены в main() до первого кадра — показываем их СРАЗУ,
    // без ожидания повторного load() (иначе после сплэша раздел мигает).
    _loaded = _service.isLoaded;
    if (_loaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleReminders();
      });
    } else {
      _service.load().then((_) {
        _scheduleReminders();
        if (mounted) setState(() => _loaded = true);
      });
    }
    if (!_habitSvc.isLoaded) _habitSvc.load();
    if (!_taskSvc.isLoaded) _taskSvc.load();
    // При пересоздании вкладки (вкл/выкл в настройках) сброс офсета, иначе
    // map держит старый прокрут и таблетка висит невидимой пока первый скролл
    // не обновит значение.
    sectionOffsetByPage[widget.pillIndex] = 0.0;
    // Общий ряд «плюс + Ада» на Home берёт действие именно этого раздела.
    sectionAddActions[widget.pillIndex] = _addCheck;
    sectionCurrentIndex.addListener(_onCurrentSectionChanged);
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

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    sectionAddActions.remove(widget.pillIndex);
    sectionCurrentIndex.removeListener(_onCurrentSectionChanged);
    _pillCtrl.removeListener(_syncPillOffset);
    _pillCtrl.dispose();
    _fabVisible.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Возврат из фона: keep-alive восстановил позицию скролла, а общий
    // sectionScrollOffset мог остаться stale. Форсируем ресинк с реального
    // контроллера, чтобы таблетка встала по месту сразу.
    if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPillOffset();
      });
    }
  }

  void _syncPillOffset() {
    final target = widget.scrollOffset;
    if (target == null) return;
    // Позиция скроллера на миг отваливается (перезаход на главный экран,
    // пересборка страницы PageView). Раньше в этом случае писался 0 — и
    // таблетка разделов выскакивала поверх УЖЕ прокрученного списка, причём
    // навсегда: исправить потом было некому, офсет больше никто не пишет.
    // Не зная реальной позиции — держим последнюю: настоящая приедет своим
    // событием скролла.
    if (_pillCtrl.positions.length != 1) return;
    final v = _pillCtrl.offset;
    // В общий офсет пишет [reportSectionPillOffset] и только когда раздел
    // активен и карусель стоит ровно на нём: во время переезда высоту
    // таблетки ведёт Home интерполяцией между соседними разделами.
    reportSectionPillOffset(widget.pillIndex, v < 0 ? 0.0 : v);
  }

  /// Потянуть вниз — обновить: перечитываем данные с диска и заново
  /// планируем уведомления (система могла потерять их за время в фоне).
  Future<void> _onRefresh() async {
    try {
      await _service.load();
    } catch (_) {}
    _scheduleReminders();
  }

  void _scheduleReminders() {
    // Если пользователь выключил раздел РП целиком — снимаем все
    // уведомления, чтобы случайные напоминания не приходили.
    // (История проверок и галочки «Сегодня очищено» сохранятся.)
    if (!_service.enabled) {
      notificationService.cancelAllRealityChecks();
      return;
    }
    // Проверки планируются только если пользователь добавил свою проверку.
    // Если проверок нет — отменяем все уведомления РП, чтобы не приходили
    // случайные напоминания со встроенным текстом.
    if (_service.checks.isEmpty) {
      notificationService.cancelAllRealityChecks();
      return;
    }
    // Если сегодня уже выполнен лимит — не перепланируем, просто отменим.
    if (_shouldCancelNotificationsToday()) {
      notificationService.cancelAllRealityChecks();
      return;
    }
    // Сброс флага отмены, чтобы оставшиеся проверки могли запланироваться
    // после изменений (добавления/удаления/редактирования).
    notificationService.resetRcCancellation();
    // Используем расписание из сервиса — уважает time range И exact times.
    final schedule = _service.todaySchedule;
    final questions = _service.checks.map((c) => c.question).toList();
    notificationService.scheduleRealityChecks(
      schedule,
      questions,
      title: Translations.t('rcNotificationTitle', context, 'Reality Check'),
      cancelExisting: true,
    );
  }

  void _addCheck() async {
    Haptics.light();
    if (_service.checks.isNotEmpty) {
      showBeautifulSnackBar(
        context,
        message: Translations.t('maxRc', context),
        icon: Icons.warning_amber_outlined,
        iconColor: Colors.orange,
      );
      return;
    }
    final result = await Navigator.of(
      context,
    ).push<RealityCheck>(slideUpRoute(const AddRealityCheckScreen()));
    if (result != null) {
      SwipeToDelete.reveal(ValueKey('dismiss_${result.id}'));
      _service.add(result);
      _scheduleReminders();
    }
  }

  void _editCheck(RealityCheck check) async {
    final result = await Navigator.of(
      context,
    ).push<RealityCheck>(slideUpRoute(AddRealityCheckScreen(existing: check)));
    if (result != null) {
      _service.update(result);
      _scheduleReminders();
    }
  }

  Future<void> _deleteCheck(RealityCheck check) async {
    final index = _service.checks.indexWhere((item) => item.id == check.id);
    if (index < 0) return;
    await _service.remove(check.id);
    if (!mounted) return;
    _scheduleReminders();
    showBeautifulUndoSnackBar(
      context,
      message: Translations.t(
        'realityCheckDeleted',
        context,
        'Reality check deleted',
      ),
      groupKey: 'reality_check_delete',
      actionLabel: Translations.t('undo', context, 'Undo'),
      onAction: () async {
        if (_service.checks.any((item) => item.id == check.id)) return;
        SwipeToDelete.restore(ValueKey('dismiss_${check.id}'));
        await _service.add(check, index: index);
        if (mounted) _scheduleReminders();
      },
    );
  }

  DateTime? _lastCheckTap;

  void _doCheck(RealityCheck check) async {
    // Защита от двойного срабатывания: второй tap в течение 500 мс
    // игнорируется — значок не мигает туда-обратно.
    final now = DateTime.now();
    if (_lastCheckTap != null &&
        now.difference(_lastCheckTap!) < const Duration(milliseconds: 500)) {
      return;
    }
    _lastCheckTap = now;
    // Приятный тактильный отклик на отметку проверки.
    Haptics.light();
    // Парный мягкий звук отметки.
    Sounds.success();
    final previous = check.isDoneToday ? check.doneToday : 0;
    final saving = _service.doCheck(check.id);
    // doCheck records the increment in memory before awaiting the disk.
    // Time the confirmation from the tap, not from disk or score updates.
    if (mounted && check.isDoneToday && check.doneToday > previous) {
      showBeautifulSnackBar(
        context,
        message: Translations.t('rcDone', context),
        duration: const Duration(seconds: 1),
        groupKey: 'reality_check_done',
        extendOnRepeat: true,
      );
    }
    await saving;
    if (_shouldCancelNotificationsToday()) {
      notificationService.cancelAllRealityChecks();
    }
  }

  bool _shouldCancelNotificationsToday() {
    if (!notificationService.enabled || !notificationService.isInitialized) {
      return false;
    }
    return _service.notificationsDoneForToday;
  }

  /// Long-press на любую точку включённой секции → подтверждение → секция
  /// плавно сворачивается в OFF-таблетку (AnimatedSwitcher делает кросс-фейд
  /// благодаря ValueKey).
  String _fmtTimeOfDay(TimeOfDay t) => formatHmValues(t.hour, t.minute);

  Future<void> _addExactTime() async {
    final picked = await showManualTimePicker(
      context,
      initial: TimeOfDay.now(),
    );
    if (picked == null || !mounted || _service.exactTimes.contains(picked)) {
      return;
    }
    _service.addExactTime(picked);
    _scheduleReminders();
  }

  void _removeExactTime(int index, TimeOfDay time) {
    final times = _service.exactTimes;
    final currentIndex = index < times.length && times[index] == time
        ? index
        : times.indexOf(time);
    if (currentIndex < 0) return;
    // The outgoing chip animates from its own snapshot. Another deletion
    // before the next frame still resolves the tapped time, not a stale slot.
    _service.removeExactTime(currentIndex);
    _scheduleReminders();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: _service,
      builder: (context, _) {
        final checks = _service.checks;
        final hasChecks = checks.isNotEmpty;
        // Пока данные не загружены — пусто: пустое состояние не мелькает
        // перед появлением списка (тот же гвард, что в задачах/привычках).
        if (!_loaded) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: const SizedBox.shrink(key: ValueKey('rc_loading')),
          );
        }
        final listSlivers = hasChecks
            ? _buildListSlivers(context, theme, checks)
            : const <Widget>[];
        // Используем CustomScrollView вместо SingleChildScrollView + Column
        // чтобы избежать двойной прокрутки и проблем рендеринга, когда
        // ListView внутри SingleChildScrollView пытается занять место.
        return Scaffold(
          // Без своего AppBar: белая полоса под таблеткой убрана, кнопка
          // «назад» поднята к верху, рядом с таблеткой.
          // Прозрачный фон: общая «skin»-подложка Home уже стоит ПОД
          // PageView — раздел показывает ОДНУ ту же поверхность, которая
          // «задвигается» при прокрутке (а не дорисовывает свой белый блок
          // под сворачивающейся таблеткой).
          backgroundColor: Colors.transparent,
          body: FabScrollListener(
            visible: sectionPillVisible,
            child: FabScrollListener(
              visible: _fabVisible,
              // Keep one ScrollPosition and one settings card during the
              // swap. Cross-fading two complete viewports reset scrolling and
              // repainted the settings card and footer twice.
              child: RefreshIndicator(
                edgeOffset: kSectionRefreshEdgeOffset,
                onRefresh: _onRefresh,
                child: CustomScrollView(
                  key: const ValueKey('rc_scroll'),
                  controller: _pillCtrl,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    const SliverToBoxAdapter(
                      child: SizedBox(height: kSectionTopInset),
                    ),
                    SliverToBoxAdapter(
                      child: _buildSettingsCard(context, theme),
                    ),
                    SliverToBoxAdapter(
                      child: Container(
                        margin: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.onSurface.withValues(alpha: .055),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: theme.colorScheme.onSurface.withValues(alpha: .10)),
                        ),
                        child: Row(children: [
                          Icon(Icons.nights_stay_outlined, size: 20,
                            color: theme.colorScheme.onSurface.withValues(alpha: .62)),
                          const SizedBox(width: 10),
                          Expanded(child: TiltLabel(stable: true, child: Text(
                            'Попробуй дневник сновидений в профиле🍬',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface.withValues(alpha: .78),
                            ),
                          ))),
                        ]),
                      ),
                    ),
                    TweenAnimationBuilder<double>(
                      duration: sectionEmptyMotionDuration(context),
                      curve: sectionEmptyMotionCurve,
                      tween: Tween<double>(end: hasChecks ? 0 : 1),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 8),
                        child: RepaintBoundary(
                          child: _buildEmptyState(context),
                        ),
                      ),
                      builder: (context, emptyProgress, empty) {
                        return SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(
                              child: emptyProgress == 0
                                  ? const SizedBox.shrink()
                                  : ClipRect(
                                      child: Align(
                                        alignment: Alignment.topCenter,
                                        heightFactor: emptyProgress,
                                        child: IgnorePointer(
                                          ignoring: hasChecks,
                                          child: ExcludeSemantics(
                                            excluding: hasChecks,
                                            child: Opacity(
                                              opacity: emptyProgress,
                                              child: empty,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                            SliverOpacity(
                              opacity: 1 - emptyProgress,
                              sliver: SliverMainAxisGroup(slivers: listSlivers),
                            ),
                          ],
                        );
                      },
                    ),
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: _footer(context, theme),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(height: sectionBottomInset(context)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Карточки проверок — ЛЕНИВЫЙ sliver, а не `ListView(shrinkWrap: true)`.
  /// Раньше список лежал внутри общего `SliverToBoxAdapter` и в каждом кадре
  /// прокрутки раскладывал все элементы сразу (плюс лишний вьюпорт внутри
  /// вьюпорта). Порядок, отступы (16 по бокам, 8 сверху и снизу) и вид
  /// карточек при этом не меняются.
  List<Widget> _buildListSlivers(
    BuildContext context,
    ThemeData theme,
    List<RealityCheck> checks,
  ) {
    final goalReached = _service.notificationsDoneForToday;
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        sliver: SliverList.builder(
          itemCount: checks.length,
          itemBuilder: (context, i) {
            final check = checks[i];
            return SwipeToDelete(
              key: ValueKey('item_rc_${check.id}'),
              dismissKey: ValueKey('dismiss_${check.id}'),
              // Фон удаления = границы карточки (стандартный margin [Card] 4 px).
              inset: const EdgeInsets.all(4),
              confirmDismiss: (_) async =>
                  await showAgyshaDeleteConfirm(context, undoAvailable: true),
              onDismissed: (_) => _deleteCheck(check),
              child: PressScale(
                // Та же отдача, что у карточек привычек и задач: карточка не
                // только вдавливается, но и живо наклоняется в сторону пальца.
                // Раньше здесь был SmoothHover — уменьшение без 3D, и проверки
                // заметно выбивались из остального приложения.
                pressedScale: 0.963,
                liquidCard: true,
                matchTiltTiming: true,
                duration: const Duration(milliseconds: 550),
                releaseDuration: const Duration(milliseconds: 765),
                curve: Curves.easeInOutSine,
                smoothPressOverlay: true,
                softTilt: true,
                enableTilt: true,
                deferToChildPress: true,
                child: Card(
                  key: ValueKey(check.id),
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
                  child: PressTintBehind(
                    radius: BorderRadius.circular(20),
                    child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                    // Долгое зажатие карточки — редактирование (кнопка-
                    // карандаш справа убрана).
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onLongPress: () => _editCheck(check),
                      child: Column(
                        children: [
                          CardTitleActions(
                            leading: true,
                            gap: 6,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            title: AnimatedStrikeText(
                              text: sanitizeTextForWrap(check.question),
                              style: StrikeStyle.textStyle(
                                theme,
                                fontSize: 19.5,
                                height: 1.35,
                              ),
                              textScaler: MediaQuery.textScalerOf(context),
                              struck: check.isDoneToday && goalReached,
                              // Полупрозрачный приглушённый текст: раньше
                              // цвет был непрозрачным, и «выполненная» фраза
                              // оставалась такой же яркой.
                              struckColor: StrikeStyle.textColor(theme),
                              // Линия берётся НЕ `outline`: он светлее
                              // текста примерно на 15 уровней серого, и на
                              // телефоне зачёркивание не читалось совсем.
                              strikeColor: StrikeStyle.lineColor(theme),
                              maxLines: null,
                            ),
                            actions: _controlInteraction(
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _doCheck(check),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 365),
                                  curve: Curves.easeInOutSine,
                                  // Компактные 28 px; в покое
                                  // ПРОЗРАЧНЫЙ (без цветной заливки-«плашки»),
                                  // только тематическая обводка. Раньше здесь
                                  // была залитая primary-подложка 36 px — она
                                  // читалась как отдельный «бейдж» и выбивалась
                                  // из ряда привычек/задач.
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: check.isDoneToday
                                        ? theme.colorScheme.primary
                                        : Colors.transparent,
                                    border: Border.all(
                                      color: check.isDoneToday
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.outline,
                                      width: 2,
                                    ),
                                  ),
                                  // Плавная смена значка: значок проверки → галка
                                  // с лёгким «попом» (fade + scale), как в
                                  // привычках и задачах.
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 365),
                                    switchInCurve: Curves.easeInOutSine,
                                    switchOutCurve: Curves.easeInOutSine,
                                    transitionBuilder: (child, animation) =>
                                        ScaleTransition(
                                          scale: animation.drive(Tween(begin: .975, end: 1.0)),
                                          child: FadeTransition(
                                            opacity: animation,
                                            child: child,
                                          ),
                                        ),
                                    child: check.isDoneToday
                                        ? Icon(
                                            Icons.check,
                                            key: const ValueKey('rc_done_check'),
                                            size: 19,
                                            color: theme.colorScheme.onPrimary,
                                          )
                                        : Icon(
                                            check.icon,
                                            key: const ValueKey('rc_icon'),
                                            size: 19,
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Футер "N Сделано" — цифра меняется ПЛАВНО (ролик).
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                // Счётчик СБРАСЫВАЕТСЯ каждый день: если последняя
                                // отметка была вчера, сегодня показываем 0.
                                // (раньше висело вчерашнее значение до первой
                                // отметки нового дня).
                                _AnimatedCount(
                                  key: ValueKey('rc_done_count_${check.id}'),
                                  value: check.isDoneToday
                                      ? check.doneToday
                                      : 0,
                                  style:
                                      theme.textTheme.bodySmall?.copyWith(
                                        color: theme.colorScheme.cardAccentInk,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                      ) ??
                                      const TextStyle(),
                                ),
                                const SizedBox(width: 4),
                                TiltLabel(
                                  child: Text(
                                    Translations.t('doneToday', context),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.cardAccentInk,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ];
  }

  Widget _buildEmptyState(BuildContext context) => PremiumEmptyState(
    key: const ValueKey('rc_empty_state'),
    icon: Icons.visibility_outlined,
    title: Translations.noRealityChecksOf(context),
    hint: Translations.t('emptyRealityHint', context),
    advice: Translations.t('emptyRealityAdvice', context),
    actionLabel: Translations.t('newRc', context),
    accent: const Color(0xFF7B6BB2),
    onPressed: _addCheck,
  );

  Widget _buildSettingsCard(BuildContext context, ThemeData theme) {
    // While exact-time mode fades in, keep painting the outgoing range
    // mode with its own last schedule, not the exact-time list.
    if (!_service.useExactTimes) {
      _lastRangeSchedule = _service.todaySchedule;
    }
    final card = Card(
      color: theme.colorScheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.repeat, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                // Flexible + многоточие: заголовок карточки в узком окне
                // (или с увеличенным системным шрифтом) ужимается, а не
                // выпирает за карточку полосатой плашкой.
                Flexible(
                  child: TiltLabel(
                    child: Text(
                      Translations.t('rcChecksPerDay', context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.cardAccentInk,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                SmoothTooltip(
                  message: Translations.t('rcReset', context),
                  preferredAbove: true,
                  child: _controlInteraction(
                    PressScale(
                      key: const ValueKey('rc_reset_stats_press'),
                      pressedScale: .89,
                      maxTiltAngle: .34,
                      softTilt: true,
                      curve: Curves.easeInOutSine,
                      minTapProgress: .32,
                      duration: const Duration(milliseconds: 215),
                      releaseDuration: const Duration(milliseconds: 410),
                      child: IconButton(
                        icon: const Icon(Icons.refresh, size: 20),
                        onPressed: () async {
                          final confirm = await showAgyshaConfirm(
                            context,
                            title: Translations.t('rcReset', context),
                            body: Translations.t('rcResetBody', context),
                            icon: Icons.restart_alt_rounded,
                            confirmLabel: Translations.t('rcReset', context),
                            destructive: true,
                          );
                          if (mounted && confirm == true) {
                            _service.resetAllStats();
                            _scheduleReminders();
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
            _controlInteraction(
              _PerDayControl(
                value: _service.checksPerDay,
                onCommit: (v) {
                  _service.setChecksPerDay(v);
                  _scheduleReminders();
                },
                theme: theme,
              ),
            ),
            const Divider(height: 16),
            // Режим: рандом или точное время.
            Row(
              children: [
                Icon(
                  Icons.access_time,
                  size: 18,
                  color: theme.colorScheme.cardAccentInk,
                ),
                const SizedBox(width: 8),
                TiltLabel(
                  child: Text(
                    Translations.t('timeMode', context),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.cardAccentInk,
                    ),
                  ),
                ),
                const Spacer(),
                _controlInteraction(
                  VolumetricSwitch(
                    activeColor: theme.colorScheme.primary,
                    semanticLabel: Translations.t('timeMode', context),
                    value: _service.useExactTimes,
                    onChanged: (v) {
                      _service.setUseExactTimes(v);
                      _scheduleReminders();
                    },
                  ),
                ),
              ],
            ),
            AnimatedCrossFade(
              duration: _rcDuration(context, 480),
              alignment: Alignment.topCenter,
              sizeCurve: Curves.easeInOutCubic,
              firstCurve: Curves.easeInOutSine,
              secondCurve: Curves.easeInOutSine,
              crossFadeState: _service.useExactTimes
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              firstChild: _buildExactMode(context, theme),
              secondChild: _buildRangeMode(context, theme, _lastRangeSchedule),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: PressScale(
        key: const ValueKey('rc_per_day_card_press'),
        pressedScale: .972,
        maxTiltAngle: .23,
        softTilt: true,
        curve: Curves.easeInOutSine,
        duration: const Duration(milliseconds: 290),
        releaseDuration: const Duration(milliseconds: 480),
        child: card,
      ),
    );
  }

  Widget _buildExactMode(BuildContext context, ThemeData theme) => Column(
    key: const ValueKey('rc_exact_times'),
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 8),
      SizedBox(
        height: 38,
        child: _controlInteraction(
          _ExactTimeStrip(
            times: _service.exactTimes,
            onRemove: _removeExactTime,
            format: _fmtTimeOfDay,
          ),
        ),
      ),
      const SizedBox(height: 6),
      SmoothTooltip(
        message: Translations.t(
          'rcAddTimeHint',
          context,
          'Добавить точное время проверки',
        ),
        preferredAbove: false,
        child: _controlInteraction(
          PressScale(
            pressedScale: 0.94,
            enableTilt: true,
            softTilt: true,
            curve: Curves.easeInOutSine,
            minTapProgress: .27,
            duration: const Duration(milliseconds: 245),
            releaseDuration: const Duration(milliseconds: 440),
            maxTiltAngle: 0.14,
            pressTint: theme.colorScheme.primary,
            pressTintStrength: 0.08,
            pressTintRadius: BorderRadius.circular(20),
            child: ActionChip(
              backgroundColor: theme.colorScheme.primary.withValues(alpha: .065),
              avatar: Icon(Icons.more_time_rounded, size: 18,
                  color: theme.colorScheme.primary.withValues(alpha: .78)),
              label: TiltLabel(
                stable: true,
                doubleSample: true,
                child: Text(
                  Translations.t('addTime', context),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface.withValues(alpha: .76),
                  ),
                ),
              ),
              onPressed: _addExactTime,
            ),
          ),
        ),
      ),
    ],
  );

  Widget _buildRangeMode(
    BuildContext context,
    ThemeData theme,
    List<TimeOfDay> schedule,
  ) => Column(
    key: const ValueKey('rc_time_range'),
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(height: 16),
      Row(
        children: [
          Icon(Icons.schedule, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          TiltLabel(
            child: Text(
              Translations.t('rcTimeRange', context),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.cardAccentInk,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          _timeChip(
            context,
            theme,
            label: Translations.t('rcFrom', context),
            time: TimeOfDay(
              hour: _service.timeFromHour,
              minute: _service.timeFromMinute,
            ),
            onTap: () async {
              final picked = await showManualTimePicker(
                context,
                initial: TimeOfDay(
                  hour: _service.timeFromHour,
                  minute: _service.timeFromMinute,
                ),
              );
              if (mounted && picked != null) {
                _service.setTimeFrom(picked);
                _scheduleReminders();
              }
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Icon(
              Icons.arrow_forward,
              size: 16,
              color: theme.colorScheme.cardDetailInk,
            ),
          ),
          _timeChip(
            context,
            theme,
            label: Translations.t('rcTo', context),
            time: TimeOfDay(
              hour: _service.timeToHour,
              minute: _service.timeToMinute,
            ),
            onTap: () async {
              final picked = await showManualTimePicker(
                context,
                initial: TimeOfDay(
                  hour: _service.timeToHour,
                  minute: _service.timeToMinute,
                ),
              );
              if (mounted && picked != null) {
                _service.setTimeTo(picked);
                _scheduleReminders();
              }
            },
          ),
          if (schedule.isNotEmpty)
            // Expanded, а не Spacer + Text: обычный Text в
            // Row получает НЕОГРАНИЧЕННУЮ ширину и не
            // переносится — «12 по расписанию» выпирало за
            // карточку на 411dp (замер: строка 501 px при
            // 339 доступных). Теперь остаток ширины
            // достаётся счётчику, а хвост ужимается
            // многоточием.
            Expanded(
              child: TiltLabel(
                child: Text(
                  '${schedule.length} ${Translations.t('rcScheduled', context)}',
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.cardDetailInk,
                  ),
                ),
              ),
            ),
        ],
      ),
      // Keep the row's footprint fixed. In exact mode the service may
      // temporarily return no times; resizing this hidden part during the
      // outer time-mode crossfade made the whole card jump.
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          key: const ValueKey('rc_generated_time_slot'),
          height: 38,
          child: AnimatedOpacity(
            duration: _rcDuration(context, 300),
            curve: Curves.easeInOutSine,
            opacity: schedule.isNotEmpty ? 1 : 0,
            child: IgnorePointer(
              ignoring: schedule.isEmpty,
              child: _controlInteraction(
                _GeneratedTimeStrip(times: schedule, format: _fmtTimeOfDay),
              ),
            ),
          ),
        ),
      ),
    ], // close Column2 children list
  );

  Widget _timeChip(
    BuildContext context,
    ThemeData theme, {
    required String label,
    required TimeOfDay time,
    required VoidCallback onTap,
  }) {
    return SmoothTooltip(
      message: Translations.t(
        'rcTimeHint',
        context,
        'Нажми, чтобы поменять время',
      ),
      preferredAbove: true,
      child: _controlInteraction(
        PressScale(
          pressedScale: 0.94,
          enableTilt: true,
          softTilt: true,
          curve: Curves.easeInOutSine,
          minTapProgress: .28,
          duration: const Duration(milliseconds: 260),
          releaseDuration: const Duration(milliseconds: 460),
          maxTiltAngle: 0.14,
          pressTint: theme.colorScheme.primary,
          pressTintStrength: 0.08,
          pressTintRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TiltLabel(
                    child: Text(
                      label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.cardDetailInk,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _TimeLabel(
                    text: _fmtTimeOfDay(time),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.glassCardTitle,
                      fontWeight: FontWeight.bold,
                      fontFeatures: const [FontFeature.tabularFigures()],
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

  Widget _footer(BuildContext context, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Center(
        child: DecoratedBox(
          key: const ValueKey('rc_made_with_love_pill'),
          decoration: BoxDecoration(
            color: const Color(0xFFEF5350).withValues(alpha: .12),
            shape: BoxShape.rectangle,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: const Color(0xFFEF5350).withValues(alpha: .35),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    Translations.madeWithLoveOf(context),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Duration _rcDuration(BuildContext context, int milliseconds) =>
    MotionPrefs.shouldReduceMotion || MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

Widget _controlInteraction(Widget child) => Builder(
  builder: (context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) => PressScale.claimContact(context, event.pointer),
    child: child,
  ),
);

class _TimeLabel extends StatelessWidget {
  const _TimeLabel({required this.text, this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: _rcDuration(context, 430),
    switchInCurve: Curves.easeInOutSine,
    switchOutCurve: Curves.easeInOutSine,
    child: TiltLabel(
      key: ValueKey(text),
      child: Text(text, maxLines: 1, style: style),
    ),
  );
}

class _ExactTimeStrip extends StatefulWidget {
  const _ExactTimeStrip({
    required this.times,
    required this.onRemove,
    required this.format,
  });
  final List<TimeOfDay> times;
  final void Function(int, TimeOfDay) onRemove;
  final String Function(TimeOfDay) format;

  @override
  State<_ExactTimeStrip> createState() => _ExactTimeStripState();
}

class _ExactTimeStripState extends State<_ExactTimeStrip> {
  final _key = GlobalKey<AnimatedListState>();
  late final _visible = widget.times.toList();

  @override
  void didUpdateWidget(covariant _ExactTimeStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final list = _key.currentState;
    if (list == null) {
      _visible
        ..clear()
        ..addAll(widget.times);
      return;
    }
    final duration = _rcDuration(context, 460);
    void remove(int i) {
      final time = _visible.removeAt(i);
      list.removeItem(
        i,
        (context, animation) => _reveal(
          animation,
          ExcludeSemantics(child: IgnorePointer(child: _chip(time, () {}))),
        ),
        duration: duration,
      );
    }

    // Reconcile against local slot order, not an earlier service index.
    // Unchanged times retain their live item and its gliding scroll position.
    for (var i = 0; i < widget.times.length; i++) {
      final time = widget.times[i];
      if (i < _visible.length && _visible[i] == time) continue;
      final at = i < _visible.length ? _visible.indexOf(time, i) : -1;
      if (at >= 0) {
        for (var j = i; j < at; j++) {
          remove(i);
        }
      } else {
        _visible.insert(i, time);
        list.insertItem(i, duration: duration);
      }
    }
    while (_visible.length > widget.times.length) {
      remove(widget.times.length);
    }
  }

  Widget _reveal(Animation<double> animation, Widget child) {
    final t = CurveTween(curve: Curves.easeInOutSine).animate(animation);
    return SizeTransition(
      sizeFactor: t,
      axis: Axis.horizontal,
      alignment: AlignmentDirectional.centerStart,
      child: FadeTransition(opacity: t, child: child),
    );
  }

  Widget _chip(TimeOfDay time, VoidCallback onDeleted) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: PressScale(
      pressedScale: .915,
      maxTiltAngle: .24,
      softTilt: true,
      curve: Curves.easeInOutSine,
      duration: const Duration(milliseconds: 245),
      releaseDuration: const Duration(milliseconds: 430),
      child: Chip(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
        label: TiltLabel(
          child: Text(
            widget.format(time),
            style: TextStyle(
              color: Theme.of(context).colorScheme.glassCardTitle,
            ),
          ),
        ),
        deleteIcon: const Icon(Icons.close, size: 16),
        onDeleted: onDeleted,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AnimatedList(
    key: _key,
    scrollDirection: Axis.horizontal,
    primary: false,
    initialItemCount: _visible.length,
    itemBuilder: (context, index, animation) {
      final time = _visible[index];
      return _reveal(
        animation,
        _chip(time, () => widget.onRemove(index, time)),
      );
    },
  );
}

class _GeneratedTimeStrip extends StatelessWidget {
  const _GeneratedTimeStrip({required this.times, required this.format});
  final List<TimeOfDay> times;
  final String Function(TimeOfDay) format;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final now = TimeOfDay.now();
    final nowMinutes = now.hour * 60 + now.minute;
    return SizedBox(
      height: 38,
      child: ListView.separated(
        key: const ValueKey('rc_generated_times'),
        scrollDirection: Axis.horizontal,
        primary: false,
        itemCount: times.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final time = times[index];
          final isPast = time.hour * 60 + time.minute <= nowMinutes;
          return Center(
            child: PressScale(
              pressedScale: .92,
              maxTiltAngle: .24,
              softTilt: true,
              curve: Curves.easeInOutSine,
              duration: const Duration(milliseconds: 235),
              releaseDuration: const Duration(milliseconds: 430),
              child: AnimatedContainer(
                duration: _rcDuration(context, 430),
                curve: Curves.easeInOutSine,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: isPast
                      ? colors.surfaceContainerHighest
                      : colors.primary,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: _TimeLabel(
                  text: format(time),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: isPast
                        ? colors.readableInk(
                            colors.onSurfaceVariant,
                            colors.surfaceContainerHighest,
                          )
                        : colors.readableInk(colors.onPrimary, colors.primary),
                    fontWeight: isPast ? FontWeight.w600 : FontWeight.w700,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Retarget from the currently displayed position, not the last stored count.
class _AnimatedCount extends StatelessWidget {
  const _AnimatedCount({super.key, required this.value, required this.style});

  final int value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final target = value.toDouble();
    return Semantics(
      label: '$value',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: target, end: target),
        duration: _rcDuration(context, 460),
        curve: Curves.easeInOutCubic,
        builder: (context, displayed, _) =>
            _CountReel(value: displayed, style: style),
      ),
    );
  }
}

/// Reserve two digits for the 0–40 daily count. Only the two neighboring
/// values are drawn, moving on the same baseline without resizing the row.
class _CountReel extends StatelessWidget {
  const _CountReel({required this.value, required this.style});

  final double value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final shown = value.roundToDouble();
    final displayValue = (shown - value).abs() < .001 ? shown : value;
    final lower = displayValue.floor();
    final upper = displayValue.ceil();
    final fraction = displayValue - lower;
    final digits = (style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget text(String label) => TiltLabel(
      child: Text(
        label,
        style: digits,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
      ),
    );

    return ClipRect(
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          ExcludeSemantics(child: Opacity(opacity: 0, child: text('00'))),
          if (lower == upper)
            text('$lower')
          else ...[
            FractionalTranslation(
              translation: Offset(0, -fraction),
              child: Opacity(opacity: 1 - fraction, child: text('$lower')),
            ),
            FractionalTranslation(
              translation: Offset(0, 1 - fraction),
              child: Opacity(opacity: fraction, child: text('$upper')),
            ),
          ],
        ],
      ),
    );
  }
}

/// The drawn thumb follows the raw, continuous pointer value. Only a
/// completed gesture changes the schedule; the final rounded step eases in.
class _PerDayControl extends StatefulWidget {
  final int value;
  final ValueChanged<int> onCommit;
  final ThemeData theme;

  const _PerDayControl({
    required this.value,
    required this.onCommit,
    required this.theme,
  });

  @override
  State<_PerDayControl> createState() => _PerDayControlState();
}

class _PerDayControlState extends State<_PerDayControl>
    with TickerProviderStateMixin {
  static const _min = 5.0;
  static const _max = 15.0;
  late final _shown = ValueNotifier<double>(widget.value.toDouble());
  late final Ticker _follow;
  late final _halo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 420),
  );
  late double _target = widget.value.toDouble();
  double _velocity = 0;
  Duration _lastTick = Duration.zero;
  bool _dragging = false;

  bool get _reduceMotion => _rcDuration(context, 1) == Duration.zero;

  @override
  void initState() {
    super.initState();
    // Initialize from the original widget, not the first external update.
    _target = _shown.value;
    _follow = createTicker(_tick);
  }

  @override
  void didUpdateWidget(covariant _PerDayControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && oldWidget.value != widget.value) {
      _followTo(widget.value.toDouble());
    }
  }

  void _settle() {
    _follow.stop();
    _velocity = 0;
    _shown.value = _target;
  }

  void _followTo(double value) {
    _target = value.clamp(_min, _max);
    final gap = _target - _shown.value;
    if (_reduceMotion || gap.abs() < .008) {
      _settle();
      return;
    }
    if (_velocity * gap < 0) _velocity = 0;
    if (!_follow.isActive) {
      _lastTick = Duration.zero;
      _follow.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.0, .05);
    _lastTick = elapsed;
    final previous = _shown.value;
    final next = criticallyDampedStep(
      value: previous,
      velocity: _velocity,
      target: _target,
      omega: _dragging ? 34 : 19,
      dt: dt,
    );
    _velocity = next.velocity;
    final gap = _target - next.value;
    if ((_target - previous) * gap <= 0 ||
        (gap.abs() < .01 && next.velocity.abs() < .25)) {
      _settle();
    } else {
      _shown.value = next.value.clamp(_min, _max);
    }
  }

  void _start(double _) {
    _dragging = true;
    if (_reduceMotion) {
      _halo.value = 1;
    } else {
      _halo.forward();
    }
  }

  void _end(double value) {
    _dragging = false;
    final finalValue = value.round();
    _followTo(finalValue.toDouble());
    if (_reduceMotion) {
      _halo.value = 0;
    } else {
      _halo.reverse();
    }
    if (finalValue != widget.value) widget.onCommit(finalValue);
  }

  @override
  void dispose() {
    _follow.dispose();
    _halo.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final colors = theme.colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 30,
          child: ValueListenableBuilder<double>(
            valueListenable: _shown,
            builder: (_, value, _) => Semantics(
              label: '${value.round()}',
              excludeSemantics: true,
              child: _CountReel(
                value: value,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.cardAccentInk,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: Listenable.merge([_shown, _halo]),
              builder: (context, _) => SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  // Keep the normal hit area. The halo is drawn from the
                  // same moving center and fades on its own slower clock.
                  overlayColor: Colors.transparent,
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 22,
                  ),
                  thumbShape: NormSliderThumb(
                    Curves.easeInOutSine.transform(_halo.value),
                    colors.primary,
                  ),
                ),
                child: Slider(
                  key: const ValueKey('rc_per_day_slider'),
                  value: _shown.value,
                  min: _min,
                  max: _max,
                  onChangeStart: _start,
                  onChanged: _followTo,
                  onChangeEnd: _end,
                ),
              ),
            ),
          ),
        ),
        TiltLabel(
          child: Text(
            '5–15',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.cardDetailInk,
            ),
          ),
        ),
      ],
    );
  }
}
