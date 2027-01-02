import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import '../services/haptics.dart';
import '../services/diary_service.dart';
import '../services/ada_voice_service.dart';
import '../services/key_sound.dart';
import '../services/sounds.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';
import '../widgets/ada_free_providers_card.dart';
import '../widgets/smooth_tooltip.dart' show BackButtonTooltip;
import 'package:flutter/scheduler.dart' show Ticker, TickerCanceled;
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import '../main.dart';
import '../utils/android_settings.dart';
import '../services/pin_service.dart';
import '../services/reality_check_service.dart';
import '../widgets/canary_icon.dart';
import '../widgets/ada_icon.dart';
import '../widgets/settings_search_icon.dart';
import '../widgets/smooth_typing.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../services/alarm_service.dart';
import '../services/app_version.dart';
import '../services/display_mode.dart';
import '../services/settings_service.dart';
import '../theme/cyber_theme.dart';
import '../theme/itshnik_theme.dart';
import '../utils/design_tokens.dart';
import '../services/action_log.dart';
import '../services/background_update_check.dart';
import '../services/debug_service.dart';
import '../services/timer_service.dart';
import '../services/prefs.dart';
import '../services/json_file.dart';
import '../services/habit_service.dart';
import '../services/task_service.dart';
import '../services/nutrition_service.dart';
import '../services/new_year_event_service.dart';
import '../services/ai_guide_service.dart';
import '../services/ai_chat_store.dart';
import '../services/completion_log_service.dart';
import '../services/music_service.dart';
import '../utils/spring_math.dart';
import '../l10n/translations.dart';
import '../l10n/locale_provider.dart';
import '../utils/context_menu.dart';
import '../utils/italic_controller.dart';
import '../widgets/noise_mask_tile.dart';
import '../widgets/volumetric_switch.dart';
import '../widgets/confetti_burst.dart';
import '../widgets/credits_footer.dart';
import '../widgets/theme_glyphs.dart';
import '../widgets/stagger_in.dart';
import '../widgets/smooth_keyboard_body.dart';
import '../widgets/update_pill.dart';
import 'perf_panel_screen.dart';
import 'lock_screen.dart';
import 'developer_corner_screen.dart';
import 'debug_menu_screen.dart';
import '../services/update_service.dart';
import 'forge_screen.dart';
import '../utils/page_transitions.dart';
import '../utils/perf_prefs.dart';
import '../utils/snackbar.dart';
import 'changelog_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import '../widgets/agysha_confirm_dialog.dart';
import '../widgets/exclusive_theme_tiles.dart';
import '../theme/matrix_theme.dart';
import '../theme/resident_theme.dart';
import '../services/style_options.dart';
import '../widgets/style_wallpaper.dart';

part 'settings_components.dart';
part 'settings_permissions.dart';
part 'settings_language_font.dart';
part 'settings_transfer.dart';
part 'settings_theme_carousel.dart';
part 'settings_itshnik_button.dart';
part 'settings_itshnik_style.dart';
part 'settings_style_variants.dart';
part 'settings_dev_tools.dart';
part 'settings_links.dart';
part 'settings_section_top.dart';
part 'settings_section_look.dart';
part 'settings_section_access.dart';
part 'settings_section_behavior.dart';
part 'settings_section_ada.dart';
part 'settings_section_diagnostics.dart';
part 'settings_reset.dart';
part 'settings_support_sheet.dart';

/// Чип, который реагирует на зажатие N секунд (по таймеру), а не
/// через системный LongPressGesture (тот срабатывает через ~0.5с).
/// Нужен для темы MUTILATED, где пасхалка «Вы элегантны?» показывается,
/// только если держать плашку 10 секунд.
class _LongPressChip extends StatefulWidget {
  final Widget child;
  final Duration duration;

  /// null — пасхалка выключена. Обёртка всё равно остаётся в дереве: она
  /// должна быть в одном и том же месте при любой теме, иначе при переходе
  /// на MUTILATED и обратно поддерево пересобирается с нуля и значок в
  /// центре барабана подменяется одним кадром вместо плавного затухания.
  final VoidCallback? onLongPress;

  const _LongPressChip({
    required this.child,
    required this.duration,
    required this.onLongPress,
  });

  @override
  State<_LongPressChip> createState() => _LongPressChipState();
}

class _LongPressChipState extends State<_LongPressChip> {
  Timer? _timer;

  void _start() {
    _timer?.cancel();
    final callback = widget.onLongPress;
    if (callback == null) return;
    _timer = Timer(widget.duration, () {
      callback();
      _timer = null;
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPressDown: widget.onLongPress == null ? null : (_) => _start(),
      onLongPressUp: widget.onLongPress == null ? null : _stop,
      onLongPressCancel: widget.onLongPress == null ? null : _stop,
      onTap: _stop,
      behavior: HitTestBehavior.opaque,
      child: widget.child,
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _paletteFrame = GlobalKey();
  final _oldPalette = ValueNotifier<ui.Image?>(null);
  late final _paletteClock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 580),
  );

  void _selectPalette(AgyshaAppState app, String key) {
    if (app.themeKey == key) return;
    final frame = _paletteFrame.currentContext?.findRenderObject();
    ui.Image? image;
    if (frame is RenderRepaintBoundary &&
        frame.hasSize &&
        !_aiKeyVisible &&
        !MediaQuery.disableAnimationsOf(context) &&
        !kIsWeb) {
      try {
        // One transient GPU layer. Never persist pixels or capture an exposed key.
        image = frame.toImageSync(
          pixelRatio: math
              .min(
                MediaQuery.devicePixelRatioOf(context),
                math.sqrt(1550000 / (frame.size.width * frame.size.height)),
              )
              .clamp(1.0, 2.5),
        );
      } catch (_) {
        // A detached or not-yet-painted route uses the regular theme animation.
      }
    }
    _paletteClock.stop();
    final previous = _oldPalette.value;
    _oldPalette.value = image;
    if (previous != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
    app.setThemeMode(key, reveal: image != null);
    if (image == null) return;
    _paletteClock.forward(from: 0).then((_) {
      if (!mounted || image != _oldPalette.value) return;
      _oldPalette.value = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => image?.dispose());
    });
  }

  bool _hasPin = false;
  bool _autoSave = false;
  bool _aiGuide = false;
  Future<void> _guideWrite = Future.value();

  void _toggleGuide(bool value) {
    if (_aiGuide == value) return;
    if (!value) FocusScope.of(context).unfocus();
    setState(() {
      _aiGuide = value;
      if (!value) _aiKeyVisible = false;
    });
    _guideWrite = _guideWrite
        .then((_) => SettingsService.saveAiGuide(value))
        .catchError((Object error) {
          if (mounted && _aiGuide == value) {
            setState(() => _aiGuide = SettingsService.aiGuideEnabled.value);
          }
        });
  }

  bool _toneSupported = false;
  bool _toneBusy = false;
  String _aiKey = '';
  final TextEditingController _aiKeyController = ItalicController();
  bool _aiKeyVisible = false;

  /// Отложенная запись ключа: пишем через паузу в наборе, а не на каждую
  /// букву, но и не ждём «готово»/выхода с экрана (раньше ключ, введённый
  /// без Enter, терялся, и Ада отвечала бесплатными моделями).
  Timer? _keySaveTimer;
  bool _aiTracking = true;
  bool _autoExport = false;
  bool _experimental = false;
  bool _devMode = false;
  bool _devModeChanged = false;
  bool _perfectionism = false;
  bool _berserk = false;
  bool _haptics = true;
  bool _sounds = false;
  bool _optimize = false;
  bool _updateNotifications = true;
  bool _permissionWarningDismissed = false;
  bool _grantPressed = false; // Состояние зажатия кнопки «Выдать»
  bool _changingNotifications = false;
  bool? _notificationsEnabled; // Кэш статуса уведомлений

  late AnimationController _perfController;
  late Animation<double> _perfScale;
  late Animation<double> _perfFade;

  /// Каскад «входа» отыгран для плиток, которые были на экране при открытии.
  /// ListView строит остальные лениво — уже во время прокрутки, — и для них
  /// вход не запускается: на скорости листания задержка `index * 40` (до
  /// 600 мс) плюс 380 мс проявления оставляла человека с пустыми местами, а
  /// при возврате наверх (плитки к тому моменту выброшены из кэша и строятся
  /// заново) каскад проигрывался обратно. Теперь всё, что появляется после
  /// первого кадра, видно сразу и не анимируется повторно.
  bool _entranceDone = false;

  // All visible cards enter together with the profile route.
  static const Duration _entranceSpan = Duration(milliseconds: 300);
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: _entranceSpan,
  );

  // Поиск по настройкам: строка плавно раскрывается в AppBar, а список
  // карточек фильтруется по ключевым словам с мягкой сменой результатов.
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  bool _searchOpen = false;
  String _query = '';
  // Применённый к списку запрос: обновляется с короткой паузой после ввода,
  // чтобы быстрый набор не перетряхивал карточки на каждой букве.
  String _appliedQuery = '';

  /// Где пользователь коснулся плитки языка/шрифта: от этой точки растёт
  /// мини-карточка выбора.
  Offset? _pickerTapOrigin;
  Timer? _searchDebounce;

  // Пульсация поля ключа при переключении глазка: текст плавно
  // проявляется/гаснет, а не дёргается мгновенно.
  late final AnimationController _keyPulse = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 155),
  );

  Future<void> _toggleKeyVisibility() async {
    if (_keyPulse.isAnimating) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _aiKeyVisible = !_aiKeyVisible);
      return;
    }
    try {
      await _keyPulse.reverse().orCancel;
      if (!mounted) return;
      setState(() => _aiKeyVisible = !_aiKeyVisible);
      await _keyPulse.forward().orCancel;
    } on TickerCanceled {
      // Settings closed during the transition.
    }
  }

  @override
  void initState() {
    super.initState();
    _perfController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _perfScale = CurvedAnimation(
      parent: _perfController,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    _perfFade = CurvedAnimation(
      parent: _perfController,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
      reverseCurve: Curves.easeIn,
    );
    // Все асинхронные загрузки — параллельно, но UI перестраивается ОДИН раз
    // в конце. Раньше каждая загрузка дёргала свой setState — вход в
    // настройки «подлагивал» серией мгновенных перестроек.
    _loadInitialState();
    // Прокрутка не должна запускать вход заново.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _entranceDone = true;
    });
    _entrance.forward();
    // Слушаем изменения статуса уведомлений
    notificationService.addListener(_onNotificationChanged);
    // Право полноэкранных уведомлений выдаётся В СИСТЕМНЫХ настройках, и
    // пользователь возвращается сюда прямо оттуда: на resumed перечитываем
    // реальное состояние, чтобы переключатель не врал про будильник.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Изменение системного права видно только при возврате в приложение.
      notificationService.refreshFullScreenGrant();
    }
  }

  Future<void> _loadInitialState() async {
    await Future.wait<void>([
      _checkPin(),
      _loadAutoSave(),
      _loadAutoExport(),
      _loadExperimental(),
      _loadDevMode(),
      _loadPerfectionism(),
      _loadBerserk(),
      _loadHaptics(),
      _loadSounds(),
      _loadOptimize(),
      _loadUpdateNotifications(),
      _checkPermissionWarning(),
      _checkNotificationsEnabled(),
      _checkFullScreenGrant(),
      _loadAiGuide(),
      _loadAiTracking(),
      // Версию уточняем по установленному APK: на Android она отличается
      // от pubspec, если сборка собрана из другой ветки.
      AppVersion.refresh(),
    ]);
    if (mounted) setState(() {});
  }

  /// Реальное состояние права полноэкранных уведомлений из ОС: с Android 14
  /// оно выключено по умолчанию, и без него будильник не откроет экран
  /// задачи поверх блокировки.
  Future<void> _checkFullScreenGrant() async {
    await notificationService.refreshFullScreenGrant();
  }

  @override
  void dispose() {
    _paletteClock.dispose();
    _oldPalette.value?.dispose();
    _oldPalette.dispose();
    _keySaveTimer?.cancel();
    _searchDebounce?.cancel();
    // Сохраняем введённый AI-ключ, даже если пользователь не нажал
    // «готово» на клавиатуре.
    SettingsService.saveAiKey(_aiKey);
    SettingsService.saveAgnesKey(_aiKey);
    _perfController.dispose();
    _entrance.dispose();
    _keyPulse.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _aiKeyController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    notificationService.removeListener(_onNotificationChanged);
    super.dispose();
  }

  Future<void> _loadAiGuide() async {
    _aiGuide = await SettingsService.loadAiGuide();
    _aiKey = await SettingsService.loadAiKey();
    // Старые сборки хранили ключ Agnes отдельно — подхватываем его, чтобы
    // после обновления единственное поле не оказалось пустым.
    if (_aiKey.isEmpty) _aiKey = await SettingsService.loadAgnesKey();
    _aiKeyController.text = _aiKey;
    final voice = AdaVoiceService.instance;
    _toneSupported =
        await voice.voicePackStatus() == AdaLocalVoicePack.installed;
  }

  /// Ключ пишется в оба хранилища (Poolside и Agnes) с короткой паузой:
  /// вставленный ключ сохраняется сразу, без Enter и без выхода с экрана.
  void _scheduleKeySave(String value) {
    _keySaveTimer?.cancel();
    _keySaveTimer = Timer(const Duration(milliseconds: 400), () {
      SettingsService.saveAiKey(value);
      SettingsService.saveAgnesKey(value);
    });
  }

  Future<void> _loadAiTracking() async {
    _aiTracking = await SettingsService.loadAiTracking();
  }

  /// Включает/выключает Ада-трекинг: Ада сама пишет утренний отчёт (08:00)
  /// и вечерний разбор (21:00) прямо в ЧАТ — уведомления не нужны.
  Future<void> _toggleAiTracking(bool v) async {
    await SettingsService.saveAiTracking(v);
    // Настройки могут закрыть, пока идёт запись: без проверки setState
    // падал бы на размонтированном State.
    if (!mounted) return;
    setState(() => _aiTracking = v);
    debugPrint('[ada-tracking] toggle=$v');
    if (v) {
      try {
        final lang = await SettingsService.loadLanguageCode();
        // Если время утреннего/вечернего отчёта уже наступило — пишем
        // в чат сразу же, не дожидаясь следующего дня.
        final delivered = await AiGuideService.maybeDeliverAdaReports(lang);
        if (!mounted) return;
        if (delivered.isEmpty) {
          showBeautifulSnackBar(
            context,
            message: Translations.t(
              'adaTrackingOn',
              context,
              'Ада теперь сама пишет в чат утром в 08:00 и вечером в 21:00',
            ),
            icon: Icons.auto_awesome,
            iconColor: Theme.of(context).colorScheme.primary,
            duration: const Duration(seconds: 3),
            groupKey: 'ada_tracking_on',
          );
        }
      } catch (_) {}
    }
  }

  /// Красивая адаптивная плашка «Разрешения не выданы»: работает и на
  /// светлых, и на тёмных темах (вместо жёстко-красного errorContainer
  /// с белой кнопкой, который на тёмных темах выглядел плохо).

  Future<void> _loadAutoSave() async {
    final v = await SettingsService.loadAutoSave();
    _autoSave = v;
    final lastOk = await SettingsService.loadAutoSaveLastOk();
    if (lastOk != null) SettingsService.autoSaveLastOk.value = lastOk;
  }

  Future<void> _loadAutoExport() async {
    final v = await SettingsService.loadAutoExport();
    _autoExport = v;
  }

  Future<void> _loadExperimental() async {
    final v = await SettingsService.loadExperimental();
    _experimental = v;
  }

  Future<void> _loadDevMode() async {
    final v = await SettingsService.loadDevMode();
    if (!mounted || _devModeChanged) return;
    _devMode = v;
    // Сразу устанавливаем значение без создания лишних кадров анимации.
    _perfController.value = v ? 1.0 : 0.0;
  }

  Future<void> _loadPerfectionism() async {
    _perfectionism = await SettingsService.loadPerfectionism();
  }

  Future<void> _loadBerserk() async {
    _berserk = await SettingsService.loadBerserk();
  }

  Future<void> _loadHaptics() async {
    _haptics = await SettingsService.loadHaptics();
    Haptics.enabled = _haptics;
  }

  Future<void> _setHaptics(bool value) async {
    // Переключатель отвечает сразу, не дожидаясь записи на диск: иначе
    // кружок «думает» до конца файлового ввода-вывода. Если запись сорвалась —
    // возвращаем как было, чтобы настройка не врала.
    Haptics.enabled = value;
    if (mounted) setState(() => _haptics = value);
    // Отклик на само включение: когда включаем — даём короткий клик, чтобы
    // человек сразу услышал/почувствовал, что стало иначе.
    if (value) Haptics.select();
    try {
      await SettingsService.saveHaptics(value);
    } catch (_) {
      Haptics.enabled = !value;
      if (mounted) setState(() => _haptics = !value);
    }
  }

  Future<void> _loadSounds() async {
    _sounds = await SettingsService.loadSounds();
    Sounds.enabled = _sounds;
  }

  Future<void> _setSounds(bool value) async {
    Sounds.enabled = value;
    if (mounted) setState(() => _sounds = value);
    // Отклик на само включение: короткий клик подтверждает, что звук жив.
    if (value) {
      unawaited(Sounds.click());
      unawaited(KeySound.warmUp());
    }
    try {
      await SettingsService.saveSounds(value);
    } catch (_) {
      Sounds.enabled = !value;
      if (mounted) setState(() => _sounds = !value);
    }
  }

  Future<void> _loadOptimize() async {
    _optimize = await SettingsService.loadOptimize();
    PerfPrefs.enabled.value = _optimize;
  }

  Future<void> _loadUpdateNotifications() async {
    _updateNotifications = SettingsService.readUpdateNotificationsEnabled();
  }

  Future<void> _setUpdateNotifications(bool value) async {
    if (mounted) setState(() => _updateNotifications = value);
    try {
      await SettingsService.saveUpdateNotificationsEnabled(value);
      // Расписание WorkManager следует за тумблером: выключили — снимаем
      // задачу, чтобы она не будила устройство впустую; включили — ставим.
      unawaited(syncBackgroundUpdateRegistration());
    } catch (_) {
      if (mounted) setState(() => _updateNotifications = !value);
    }
  }

  Future<void> _setOptimize(bool value) async {
    // Флаг применяется сразу (петли и наклон читают его на ходу), запись —
    // в фоне: тумблер не должен ждать диск.
    PerfPrefs.enabled.value = value;
    if (mounted) setState(() => _optimize = value);
    try {
      await SettingsService.saveOptimize(value);
    } catch (_) {
      PerfPrefs.enabled.value = !value;
      if (mounted) setState(() => _optimize = !value);
    }
  }

  /// Перерисовка из part-файлов: `setState` — protected член `State`, и в
  /// расширениях `_Settings*` напрямую недоступен.
  void _refresh(VoidCallback fn) => setState(fn);

  Future<void> _checkPin() async {
    final has = await PinService.hasPin();
    if (mounted && has != _hasPin) setState(() => _hasPin = has);
  }

  void _managePin() {
    Navigator.of(context).push(
      slideUpRoute(
        LockScreen(
          isSetting: true,
          onSet: () {
            // ВАЖНО: здесь НЕ блокируем приложение. Раньше после сохранения
            // ПИНа вызывался `AgyshaApp.of(context).lock()`: экран установки
            // закрывался, но поверх мгновенно встал НОВЫЙ ПИН-экран — уже в
            // режиме разблокировки. Владелец читал это как «после двух
            // вводов меня снова кинуло вводить ПИН». Теперь окно просто
            // плавно уезжает, а спрятанное приложение остаётся разблокированным;
            // блокировка сработает как обычно при уходе в фон.
            Navigator.of(context).pop();
            _checkPin();
          },
        ),
      ),
    );
  }

  void _removePin() async {
    final confirm = await showAgyshaConfirm(
      context,
      title: Translations.removePinOf(context),
      body: Translations.t('areYouSure', context),
      icon: Icons.lock_outline_rounded,
      confirmLabel: Translations.deleteOf(context),
      destructive: true,
    );
    if (confirm == true) {
      // Плавно стираем ПИН: выключаем размытие в «недавних» через несколько
      // миллисекунд, чтобы переключатель задач сразу показывал реальный
      // контент (без замораживания размытого превью), затем сверяем флаг.
      await PinService.removePin();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      setSecureWindow(false);
      _checkPin();
    }
  }

  // The notification card and permission warning are built lazily inside
  // a ListenableBuilder and AnimatedSize. Their outer face still needs motion.
  Widget _pressableCard(Widget item) {
    if (item is! Card && item is! ListenableBuilder && item is! AnimatedSize) {
      return item;
    }
    return _settingsCardMotion(item);
  }

  static String _normalizeSearch(String value) =>
      value.toLowerCase().replaceAll('ё', 'е').trim();

  void _openSearch() {
    _searchDebounce?.cancel();
    setState(() {
      _searchOpen = true;
      _query = '';
      _appliedQuery = '';
      _searchCtrl.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchOpen) _searchFocus.requestFocus();
    });
  }

  void _closeSearch() {
    _searchDebounce?.cancel();
    _searchFocus.unfocus();
    if (!_searchOpen && _query.isEmpty && _appliedQuery.isEmpty) return;
    setState(() {
      _searchOpen = false;
      _query = '';
      _appliedQuery = '';
      _searchCtrl.clear();
    });
  }

  void _onSearchChanged(String value) {
    if (value == _query) return;
    // The field paints its own text. Only the clear button / padding depend
    // on emptiness, and the result list is already debounced below.
    final toggleClear = value.isEmpty != _query.isEmpty;
    _query = value;
    if (toggleClear) setState(() {});
    _searchDebounce?.cancel();
    if (value.trim().isEmpty) {
      if (_appliedQuery.isNotEmpty) setState(() => _appliedQuery = '');
      return;
    }
    // 150 мс — пауза после последней буквы; результаты затем проявляются
    // мягко, а не перестраиваются рывком на каждом символе.
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted || !_searchOpen) return;
      if (_appliedQuery == value) return;
      setState(() => _appliedQuery = value);
    });
  }

  Widget _buildSearchField(BuildContext context, ThemeData theme) {
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final textStyle = theme.textTheme.bodyMedium?.copyWith(color: cs.onSurface);
    return PressScale(
      pressedScale: 0.972,
      enableTilt: true,
      softTilt: true,
      maxTiltAngle: 0.10,
      duration: const Duration(milliseconds: 120),
      releaseDuration: const Duration(milliseconds: 300),
      child: ListenableBuilder(
        listenable: _searchFocus,
        builder: (context, _) {
          final focused = _searchFocus.hasFocus;
          return AnimatedContainer(
            key: const ValueKey('settingsSearchField'),
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeInOutCubic,
            height: 42,
            decoration: BoxDecoration(
              // Та же спокойная заливка и радиус, что у остальных полей.
              color: cs.surfaceContainerHighest.withValues(
                alpha: dark ? 0.42 : 0.6,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: (focused ? cs.primary : cs.outlineVariant).withValues(
                  alpha: focused ? 0.75 : (dark ? 0.5 : 0.7),
                ),
                width: focused ? 1.9 : 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: cs.primary.withValues(alpha: focused ? 0.14 : 0.0),
                  blurRadius: 12,
                  spreadRadius: -5,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: SmoothTyping(
              smoothCursor: true,
              controller: _searchCtrl,
              style: textStyle,
              cursorColor: cs.primary,
              duration: const Duration(milliseconds: 260),
              builder: (style) => TextField(
                showCursor: !SmoothTyping.animatedCaret(context),
                selectionControls: SmoothTyping.balls(context),
                controller: _searchCtrl,
                focusNode: _searchFocus,
                autofocus: true,
                onChanged: _onSearchChanged,
                inputFormatters: [LengthLimitingTextInputFormatter(40)],
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _searchFocus.unfocus(),
                cursorColor: cs.primary,
                cursorOpacityAnimates: true,
                style: style,
                // Без лупы, без меню копирования/вставки и без выделения:
                // поле только для набора запроса.
                enableInteractiveSelection: false,
                magnifierConfiguration: TextMagnifierConfiguration.disabled,
                contextMenuBuilder: (_, _) => const SizedBox.shrink(),
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.fromLTRB(
                    14,
                    10,
                    _query.isEmpty ? 14 : 0,
                    10,
                  ),
                  hintText: Translations.t(
                    'settingsSearchHint',
                    context,
                    'Поиск',
                  ),
                  hintMaxLines: 1,
                  hintStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                  suffixIcon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    reverseDuration: const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      final curved = CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutBack,
                        reverseCurve: Curves.easeInCubic,
                      );
                      return FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween(begin: 0.68, end: 1.0).animate(curved),
                          child: child,
                        ),
                      );
                    },
                    child: _query.isEmpty
                        ? const SizedBox(
                            key: ValueKey('settingsSearchClearHidden'),
                            width: 36,
                            height: 36,
                          )
                        : PressScale(
                            key: const ValueKey('settingsSearchClearMotion'),
                            pressedScale: 0.72,
                            enableTilt: true,
                            softTilt: true,
                            maxTiltAngle: 0.22,
                            duration: const Duration(milliseconds: 110),
                            releaseDuration: const Duration(milliseconds: 240),
                            child: IconButton(
                              key: const ValueKey('settingsSearchClear'),
                              tooltip: 'Очистить',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints.tightFor(
                                width: 36,
                                height: 36,
                              ),
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                _searchDebounce?.cancel();
                                _searchCtrl.clear();
                                _onSearchChanged('');
                                _searchFocus.requestFocus();
                              },
                              icon: Icon(
                                Icons.cancel_rounded,
                                size: 18,
                                color: cs.onSurfaceVariant.withValues(
                                  alpha: 0.8,
                                ),
                              ),
                            ),
                          ),
                  ),
                  suffixIconConstraints: const BoxConstraints(
                    minWidth: 38,
                    minHeight: 38,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildNoSearchResults(BuildContext context, ThemeData theme) {
    final cs = theme.colorScheme;
    return ListView(
      key: const ValueKey('settingsSearchEmptyList'),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: MediaQuery.sizeOf(context).height * 0.22),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 12 * (1 - t)),
              child: child,
            ),
          ),
          child: Column(
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 46,
                color: cs.onSurfaceVariant.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 12),
              TiltLabel(
                stable: true,
                child: Text(
                  'Ничего не найдено',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              TiltLabel(
                stable: true,
                child: Text(
                  'Попробуйте другое слово',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AgyshaApp.of(context);
    final theme = Theme.of(context);
    // Список собирается заранее, но рендерится ЛЕНИВО (ListView.builder):
    // экран настроек открывается без подлагивания — за кадром строятся
    // только видимые карточки, а не все сразу.
    final allItems = <Widget>[
      // Разделы живут в part-файлах settings_section_*.dart: список остаётся
      // плоским и ленивым, но без тысяч строк в одном build.
      ..._settingsTopSection(context, appState, theme),
      ..._settingsLookSection(context, appState, theme),
      ..._settingsAccessSection(context, appState, theme),
      ..._settingsBehaviorSection(context, appState, theme),
      ..._settingsAdaSection(context, appState, theme),
      ..._settingsDiagnosticsSection(context, appState, theme),
      // Подпись тестеров — последним элементом: под всеми карточками,
      // полупрозрачной строкой на красноватой полосе, а под ней лицензия
      // MIT и кнопка «Agysha» (скрытый вход в dev-режим).
      CreditsFooter(onAgyshaTap: _showDevModeDialog),
    ];
    final query = _normalizeSearch(_appliedQuery);
    final searching = _searchOpen && query.isNotEmpty;
    final settingsItems = searching
        ? allItems
              .where(
                (item) => item is _SettingsSearchable && item.matches(query),
              )
              .toList(growable: false)
        : allItems;
    // Use the app's typography and the user's native (possibly nonlinear) scaler.
    final content = PopScope(
      canPop: !_searchOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searchOpen) _closeSearch();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            switchInCurve: Curves.easeInOutSine,
            switchOutCurve: Curves.easeInOutSine,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween(begin: 0.94, end: 1.0).animate(animation),
                child: child,
              ),
            ),
            child: _searchOpen
                // Круглая подложка та же, что у «Назад»: при переходе в поиск
                // кнопка не вспыхивает и не меняет форму — только мягко
                // сменяет стрелку на закрытие поиска.
                ? Padding(
                    key: const ValueKey('settingsSearchCloseMotion'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 5,
                    ),
                    child: PressScale(
                      pressedScale: .78,
                      enableTilt: true,
                      softTilt: true,
                      maxTiltAngle: 0.26,
                      duration: const Duration(milliseconds: 90),
                      releaseDuration: const Duration(milliseconds: 260),
                      minTapProgress: 0.85,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: theme.colorScheme.surfaceContainerHigh
                              .withValues(
                                alpha: theme.brightness == Brightness.dark
                                    ? 0.32
                                    : 0.42,
                              ),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant.withValues(
                              alpha: theme.brightness == Brightness.dark
                                  ? 0.22
                                  : 0.30,
                            ),
                            width: 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: theme.brightness == Brightness.dark
                                    ? 0.14
                                    : 0.04,
                              ),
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
                            key: const ValueKey('settingsSearchClose'),
                            customBorder: const CircleBorder(),
                            // Тот же круглый отклик InkWell, что у «Назад».
                            splashColor: theme.colorScheme.primary.withValues(
                              alpha: 0.22,
                            ),
                            highlightColor: theme.colorScheme.primary
                                .withValues(alpha: 0.16),
                            onTap: _closeSearch,
                            child: Center(
                              child: Icon(
                                Icons.arrow_back_rounded,
                                size: 20,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : const BackButtonTooltip(key: ValueKey('settingsBack')),
          ),
          // Постоянные ширина и выравнивание заголовка: строка поиска
          // раскрывается и сворачивается на месте, без скачка вёрстки.
          titleSpacing: 0,
          // Ширина области заголовка фиксирована на всё время перехода:
          // иначе AppBar центрировал растущее поле поиска и уводил надпись
          // «Настройки» к левому краю. Теперь надпись стоит по центру, а
          // поле раскрывается слева направо поверх той же области.
          title: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.hasBoundedWidth
                  ? constraints.maxWidth
                  : MediaQuery.sizeOf(context).width - 104;
              return SizedBox(
                width: width,
                child: AnimatedSwitcher(
                  // Та же мягкая кривая и темп, что у нижней таблетки
                  // разделов: поле поиска выезжает слева направо плавно.
                  duration: const Duration(milliseconds: 480),
                  reverseDuration: const Duration(milliseconds: 420),
                  switchInCurve: Curves.easeInOutSine,
                  switchOutCurve: Curves.easeInOutSine,
                  transitionBuilder: (child, animation) {
                    final curved = CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeInOutSine,
                    );
                    if (child.key == const ValueKey('settingsSearchField')) {
                      return SizeTransition(
                        sizeFactor: curved,
                        axis: Axis.horizontal,
                        alignment: Alignment.centerLeft,
                        child: FadeTransition(opacity: curved, child: child),
                      );
                    }
                    // Заголовок «Настройки» стоит на месте: только мягко
                    // тает, без сдвига влево/вниз при открытии и закрытии.
                    return FadeTransition(opacity: animation, child: child);
                  },
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.center,
                    children: [...previous, ?current],
                  ),
                  child: _searchOpen
                      ? _buildSearchField(context, theme)
                      : Center(
                          child: TiltLabel(
                            stable: true,
                            child: Text(
                              key: const ValueKey('settingsTitle'),
                              style: Theme.of(
                                context,
                              ).colorScheme.sectionHeading,
                              Translations.settingsOf(context),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                ),
              );
            },
          ),
          // Задизайненный «Назад» (тултип), а не голый системный стрелочный —
          // как в остальных экранах. Лупа плавно раскрывает строку поиска.
          leadingWidth: 48,
          actions: [
            AnimatedOpacity(
              opacity: _searchOpen ? 0 : 1,
              duration: const Duration(milliseconds: 340),
              curve: Curves.easeInOutSine,
              child: IgnorePointer(
                ignoring: _searchOpen,
                child: SettingsSearchIcon(onTap: _openSearch),
              ),
            ),
            const SizedBox(width: 4),
          ],
          centerTitle: true,
          backgroundColor: Colors.transparent, // Make AppBar transparent
          elevation: 0, // Remove shadow
        ),
        resizeToAvoidBottomInset: false,
        body: SmoothKeyboardBody(
          // Список остаётся на месте: при поиске текст настроек не уезжает
          // влево и не сползает к центру — меняется только содержимое.
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 340),
            switchInCurve: Curves.easeInOutCubic,
            switchOutCurve: Curves.easeInOutCubic,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.016),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: settingsItems.isEmpty && searching
                ? _buildNoSearchResults(context, theme)
                : ListView.builder(
                    // Ключ меняется только между обычным списком и
                    // результатами; смена запроса не пересоздаёт весь список.
                    key: ValueKey(
                      searching ? 'settingsSearchResults' : 'settingsAll',
                    ),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    // Каскадное появление карточек: каждая мягко всплывает
                    // (fade + подъём) через index * 40мс, а не вся страница
                    // разом. Ленивый билдер + лёгкие Transform/Opacity — не
                    // грузит слабые устройства.
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: settingsItems.length,
                    itemBuilder: (context, index) {
                      // Обёртка-_SettingsSearchable хранит ключевые слова,
                      // а в дерево отдаём саму карточку без лишнего слоя.
                      var item = settingsItems[index];
                      if (item is _SettingsSearchable) item = item.child;
                      final card = _pressableCard(item);
                      if (searching) {
                        // Результаты проявляются мягко и чуть поднимаются
                        // после паузы ввода; новый запрос — новое появление.
                        return _SearchResultReveal(
                          key: ValueKey('searchReveal-$query-$index'),
                          child: card,
                        );
                      }
                      return StaggerIn(
                        index: index,
                        animate: !_entranceDone,
                        gentle: true,
                        clock: _entrance,
                        clockDuration: _entranceSpan,
                        step: Duration.zero,
                        duration: _entranceSpan,
                        child: card,
                      );
                    },
                  ),
          ),
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(key: _paletteFrame, child: content),
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder<ui.Image?>(
              valueListenable: _oldPalette,
              builder: (_, old, _) => old == null
                  ? const SizedBox.shrink()
                  : ClipPath(
                      clipper: _PaletteReveal(_paletteClock),
                      child: RawImage(
                        image: old,
                        fit: BoxFit.fill,
                        filterQuality: FilterQuality.low,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Карточка настроек с ключевыми словами для поиска. В дерево отдаёт
/// [child] без изменений; используется только при фильтрации списка.
class _SettingsSearchable extends StatelessWidget {
  const _SettingsSearchable({required this.terms, required this.child});

  final List<String> terms;
  final Widget child;

  bool matches(String normalizedQuery) {
    final tokens = normalizedQuery
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty);
    return tokens.every(
      (token) => terms.any(
        (term) => _SettingsScreenState._normalizeSearch(term).contains(token),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => child;
}

Widget _searchable(List<String> terms, Widget child) =>
    _SettingsSearchable(terms: terms, child: child);

/// Плавное появление карточки в результатах поиска: без резкой подмены
/// содержимого — мягкий подъём и проявление за 440 мс.
class _SearchResultReveal extends StatelessWidget {
  const _SearchResultReveal({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 440),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

Widget _settingsCardMotion(Widget card) => PressScale(
  liquidCard: true,
  pressedScale: .966,
  softTilt: true,
  maxTiltAngle: .16,
  deferToChildPress: true,
  minTapProgress: .32,
  curve: Curves.easeInOutSine,
  duration: const Duration(milliseconds: 315),
  releaseDuration: const Duration(milliseconds: 510),
  child: card,
);

// Reveal the next *complete* palette. A colour tween across light/dark
// otherwise passes through a frame of grey text on a grey surface.
class _PaletteReveal extends CustomClipper<Path> {
  _PaletteReveal(this.clock) : super(reclip: clock);
  final Animation<double> clock;

  @override
  Path getClip(Size size) {
    final origin = Offset(size.width / 2, size.height * .36);
    final radius = (size.bottomRight(Offset.zero) - origin).distance;
    final t = Curves.easeInOutSine.transform(clock.value);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: origin, radius: radius * t + .5));
  }

  @override
  bool shouldReclip(_PaletteReveal oldClipper) => oldClipper.clock != clock;
}
