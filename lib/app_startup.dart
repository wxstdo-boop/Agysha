part of 'main.dart';

/// Готовность данных к первому Home-кадру: пять сервисов + автосохранение.
///
/// Переход со сплэша ждёт этот Future ([_goHome]), чтобы Home монтировался
/// уже с загруженными списками, а не мигал пустым состоянием.
Future<void>? _dataReady;

/// Читает с диска все пять сервисов и поднимает фоновые задачи старта.
///
/// Вынесено из [_startApp], чтобы переход на Home мог дождаться результата.
Future<void> _loadStartupData() async {
  if (!kIsWeb && Platform.isAndroid) AdaCallHistory.maintain();
  try {
    // Пять сервисов читают РАЗНЫЕ JsonFile-файлы (у каждого свой per-key lock),
    // поэтому их загрузка безопасна и быстрее когда идёт ПАРАЛЛЕЛЬНО: раньше
    // они шли строго друг за другом, и время = сумма disk-I/O + AES-декода
    // пяти файлов, что на бюджетном железе складывалось в заметную паузу до
    // первого домашнего кадра. Теперь время = только самый долгий из них.
    await Future.wait<void>([
      HabitService().load(),
      TaskService().load(),
      AlarmService().load(),
      RealityCheckService().load(),
      TimerService().load(),
      // Питание — до автосохранения: его forceSave пишет файл из памяти, и
      // без загрузки пустой список затирал сохранённые приёмы пищи.
      NutritionService().load(),
      // Профиль (имя, аватарка, друзья, музыка) читается вместе с
      // остальными: к первому кадру шапки кружок онлайна уже знает статус.
      ProfileService().load(),
      // Копилка очков рейтинга — до первого кадра профиля.
      ScoreService().load(),
    ]);

    // Тумблер «Фон и декор» из панели «Плавность»: применяем ДО первого
    // кадра, иначе декор успеет раскрутиться и кадры пойдут впустую.
    setDecorFrozen(globalPrefs.getBool(kDecorFrozenKey) ?? false);

    // Свою аватарку декодируем до первого кадра профиля: иначе круг
    // секунду показывал сгенерированную заглушку, пока фото читается с
    // диска, — «аватарка не сразу подгружается».
    await prewarmAvatarImage(ProfileService().avatarImagePath);

    // Дефолтные демо-записи убраны: пользователь добавляет привычки,
    // задачи и будильники сам. Чистим остатки старых демо-данных,
    // которые могли сохраниться на диск из прошлых билдов.
    await _removeLegacyDemoData();
    // Секция таймеров появляется только при включённой экспериментальной
    // настройке. Флаг нужно прочитать ДО первого кадра, иначе на холодном
    // старте таймеры «есть», а секции нет (появлялась лишь после захода
    // в настройки и возврата).
    await SettingsService.loadExperimental();
    final autoSaveOn = await SettingsService.loadAutoSave();
    if (autoSaveOn) startAutoSave();
    final autoExportOn = await SettingsService.loadAutoExport();
    if (autoExportOn) {
      // Молча: бэкапим, только если час уже прошёл (приложение было закрыто).
      await maybeCatchUpAutoExport();
    }
  } catch (error, stackTrace) {
    _reportPersistenceFailure(error, stackTrace);
  }
}

/// Читает payload будильника из нативного intent. Возвращает null, если
/// приложение открыто не будильником.
Future<String?> _readAlarmBootPayload() async {
  // Web не поддерживает MethodChannel — сразу возвращаем null
  if (kIsWeb) return null;
  try {
    final p = await const MethodChannel(
      'com.wetcorp.agysha/alarm_payload',
    ).invokeMethod<String>('getAlarmPayload');
    if (p != null && p.startsWith('alarm:')) return p;
  } catch (error, stack) {
    // Канал не зарегистрирован (например, другой ABI-движок) — идём
    // обычным путём, обработчик после runApp подхватит payload.
    swallow('alarm payload', error, stack);
  }
  return null;
}

/// Заранее декодированный логотип сплэша — первый кадр рисуется с ним
/// мгновенно, без «мигания» и подгрузки картинки в рантайме.
ui.Image? preDecodedLogo;

/// Декодируем логотип ДО первого кадра: на слабых телефонах Image.asset
/// не успевает прогрузиться к началу сплэша и картинка мигает.
Future<void> _predecodeSplashLogo() async {
  try {
    final data = await rootBundle.load('assets/agysha.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    preDecodedLogo = frame.image;
    codec.dispose();
  } catch (error, stack) {
    // Если декод не удался — сплэш просто покажет Image.asset как раньше.
    swallow('splash logo predecode', error, stack);
  }
}

/// Всё, что обязано быть прочитано до `runApp`.
class _StartupState {
  const _StartupState({
    required this.hasPin,
    required this.theme,
    required this.lang,
    required this.fontFamily,
    required this.launchedByNotification,
    required this.notificationPayload,
    this.notificationActionId,
    this.itshnikVariant = 'phosphor',
    this.itshnikFont = 'pixel',
    this.itshnikWallpaper,
    this.itshnikWallpaperIsVideo = false,
    this.residentVariant = 'standard',
    this.cyberVariant = 'standard',
    this.residentWallpaper,
    this.cyberWallpaper,
    this.newYearUnlocked = false,
  });

  final bool hasPin;
  final String theme;
  final String lang;
  final String fontFamily;

  /// Вид эксклюзивной темы «IT-шник» — переживает перезапуск.
  final String itshnikVariant;
  final String itshnikFont;
  final String? itshnikWallpaper;
  final bool itshnikWallpaperIsVideo;

  /// Варианты оформления и обои «Резидента» и «Cyber psychos» — по ключу
  /// стиля, чтобы один не перетирал настройки другого.
  final String residentVariant;
  final String cyberVariant;
  final StyleWallpaperChoice? residentWallpaper;
  final StyleWallpaperChoice? cyberWallpaper;

  /// «Вернуть новогоднюю тему» из «Уголка разработчика».
  final bool newYearUnlocked;

  /// Запуск тапом по уведомлению будильника — сам обработчик навешивается
  /// ПОСЛЕ runApp (там уже есть дерево виджетов), сюда кладём только факт.
  final bool launchedByNotification;
  final String? notificationPayload;

  /// Кнопка баннера обновления, которой запустили приложение
  /// (`update` — «Обновить»). null — обычный тап.
  final String? notificationActionId;

  /// Копия с уточнённым признаком PIN. Бюджет старта мог истечь раньше, чем
  /// `PinService.hasPin()` успел ответить, и [fallback] по умолчанию считает,
  /// что PIN нет. Если к моменту решения он уже известен, берём настоящее
  /// значение — иначе контент успевает мелькнуть до экрана блокировки.
  _StartupState withHasPin(bool hasPin) => _StartupState(
    hasPin: hasPin,
    theme: theme,
    lang: lang,
    fontFamily: fontFamily,
    launchedByNotification: launchedByNotification,
    notificationPayload: notificationPayload,
    notificationActionId: notificationActionId,
    itshnikVariant: itshnikVariant,
    itshnikFont: itshnikFont,
    itshnikWallpaper: itshnikWallpaper,
    itshnikWallpaperIsVideo: itshnikWallpaperIsVideo,
    residentVariant: residentVariant,
    cyberVariant: cyberVariant,
    residentWallpaper: residentWallpaper,
    cyberWallpaper: cyberWallpaper,
    newYearUnlocked: newYearUnlocked,
  );

  /// Значения, с которыми стартуем, если чтение настроек не успело за бюджет.
  /// Пустой `lang` означает «как решит система»: `LocaleProvider` уже умеет
  /// подставлять язык устройства, а тема берётся из настроек системы.
  static const _StartupState fallback = _StartupState(
    hasPin: false,
    theme: 'system',
    lang: '',
    fontFamily: '',
    launchedByNotification: false,
    notificationPayload: null,
  );
}

/// Уточняет наличие PIN, когда бюджет чтения настроек истёк.
///
/// `PinService.hasPin()` — обычное чтение из уже инициализированных prefs,
/// но если инициализация не успела, оно бросит. Ждём его коротко: лучше
/// задержать старт на доли секунды, чем показать содержимое до блокировки.
Future<bool> _resolveStartupHasPin() async {
  // Уже читали — отдаём как есть.
  final known = PinService.hasPinKnown;
  if (known != null) return known;
  // Не знаем: пробуем прочитать. Не смогли (prefs ещё не готовы, канал
  // молчит) — считаем, что PIN ЕСТЬ. Показать лишний замок безопаснее,
  // чем содержимое без блокировки; LockScreen сам разблокируется, если
  // PIN на самом деле не задан.
  try {
    return await PinService.hasPin().timeout(
      const Duration(milliseconds: 1500),
      onTimeout: () => true,
    );
  } catch (_) {
    return true;
  }
}

/// Чтение стартового состояния. Независимые шаги запускаются параллельно:
/// раньше они шли строго друг за другом, и время до первого кадра было их
/// суммой (миграция JSON + инициализация плагина уведомлений + пин + шесть
/// настроек), что на слабом железе ощутимо задерживало сплэш.
Future<_StartupState> _loadStartupState() async {
  // Инициализируем SharedPreferences ОДИН раз ДО всего.
  await initPrefs();
  // Аватарка Ады читается из prefs при первом обращении к notifier'у. Если
  // это случилось до initPrefs (сторож старта), там остался 0 — возвращаем
  // сохранённый вариант, иначе после перезапуска «меняются» все аватарки.
  reloadAdaAvatarVariant();
  // Режим отладки и журнал читаются сразу после prefs: логирование должно
  // быть известно до первого действия пользователя, иначе первые записи
  // потерялись бы. Оба по умолчанию выключены.
  DebugService.init();
  ActionLog.init();
  ActionLog.record('приложение', 'запуск', data: {'версия': kAppVersion});
  // Метка «кто отвечает» доступна с первого кадра: иначе плашка начинала
  // с «ada-0.0.3» и прыгала на имя провайдера.
  AiGuideService.restoreModelLabel();
  await JsonFile.initialize();
  // Режим плавающего окошка Ады переживает перезапуск приложения.
  // Окошко — внутренний пузырь (одинаково на web и Android): он рисуется
  aiFloating.value = globalPrefs.getBool('ai_floating') ?? false;
  // Если флаг «в окне» остался от прошлой сессии, но системный оверлей
  // уже не живой (пользователь закрыл его или приложение перезапустилось)
  // — сбрасываем, чтобы значок проводника у «+» вернулся.
  // Проверка НЕ блокирует первый кадр: это MethodChannel-запрос к плагину,
  // на слабых телефонах он добавлял задержку перед белым окном.
  if (!kIsWeb && aiFloating.value) {
    unawaited(() async {
      try {
        final active = await isAdaOverlayActive();
        if (!active) {
          aiFloating.value = false;
          await globalPrefs.setBool('ai_floating', false);
        }
      } catch (_) {
        aiFloating.value = false;
      }
    }());
  } else if (!kIsWeb) {
    // Обратный случай: Аду убрали, а системное окно пузыря пережило
    // перезапуск приложения (служба оверлея живёт сама по себе). Раньше
    // оно так и висело поверх экрана «в фоне» — ровно этот баг. Гасим
    // окно на старте, если режим «в окне» выключен.
    unawaited(() async {
      try {
        // Не гасим окно кадром: пузырь должен раствориться даже здесь.
        await fadeOutAndCloseAdaOverlay();
      } catch (_) {}
    }());
  }

  // Данные старых версий переезжают в JSON-файлы до того, как их начнут
  // читать сервисы (те стартуют после runApp).
  // Системное «убрать анимации» и режим «Оптимизация» подключаются до
  // первого кадра: флаги читают декоративные петли и PressScale.
  MotionPrefs.install();
  PerfPrefs.install();
  // Частота окна: по умолчанию 60 Гц. Сцена приложения растеризуется
  // 7–11 мс, а 120-герцовому кадру нужно 8.3 — телефон честно показывает
  // рваные 90–100 fps, и это читается как «везде подлагивает». 60-герцовый
  // режим удваивает бюджет и не меняет ни вид, ни длительности анимаций.
  // Кому нужны 120 — тумблер «разрешить высокую частоту» в уголке
  // разработчика (ключ `allow_high_refresh`).
  DisplayMode.configure(
    allowHighRefresh: SettingsService.readAllowHighRefresh(),
  );
  // Фактический режим окна — для панели «Плавность» и бюджета кадра: на
  // адаптивных панелях Dart видит номинал (120) даже под ограничением 60.
  unawaited(DisplayMode.readState());

  final migration = migrateFromPrefs();
  // ВЕЧНЫЙ БЕЛЫЙ ЭКРАН. Этот шаг — самый опасный из всего старта: внутри
  // `init()` идут platform-вызовы (`getTimeZone`, `initialize`, каналы
  // уведомлений). Если канал завис (известная болячка MIUI/HyperOS: плагин
  // не отвечает, пока система показывает свой диалог), `await` ниже не
  // завершался НИКОГДА — приложение навсегда оставалось на первом кадре,
  // то есть на сплошном фоне. Пользователь видел «повис на белом экране»,
  // а иногда система потом всё же отвечала — отсюда «само очнулось».
  //
  // Теперь уведомления НЕ держат первый экран: ждём их не дольше 1.2 с и
  // идём дальше. Сама инициализация продолжается в фоне и доинициализует
  // каналы к моменту, когда её понадобится планировать (будильники
  // создаются уже после сплэша и ждут `_initialized` внутри сервиса).
  final notifications = withinBudget<Object?>(
    notificationService.init().then((_) {
      notificationService.onNotificationTap = _handleNotificationTap;
      return notificationService.getLaunchDetails();
    }),
    const Duration(milliseconds: 1200),
    fallback: null,
    label: 'notifications init',
  );
  final hasPin = PinService.hasPin();
  final theme = SettingsService.loadThemeMode();
  final lang = SettingsService.loadLanguageCode();
  final fontFamily = SettingsService.loadFontFamily();
  final itshnikVariant = SettingsService.loadItshnikVariant();
  final itshnikFont = SettingsService.loadItshnikFont();
  final itshnikWallpaper = SettingsService.loadItshnikWallpaper();
  // «Новый год» разрешён до срока или пока человек сам не вернул его:
  // флаг читаем синхронно, он нужен уже на первом кадре.
  final newYearUnlocked = SettingsService.readNewYearThemeUnlocked();
  final residentVariant = SettingsService.loadStyleVariant(ResidentPalette.key);
  final cyberVariant = SettingsService.loadStyleVariant(CyberPalette.key);
  final residentWallpaper = SettingsService.loadStyleWallpaper(
    ResidentPalette.key,
  );
  final cyberWallpaper = SettingsService.loadStyleWallpaper(CyberPalette.key);
  // Прогреваем живые флаги режимов до первого Home-кадра:
  // кнопка BERSERK и карточки не ждут открытия настроек.
  // Вибрация, звуки и «Оптимизация» тоже читаются ДО первого кадра:
  // плеск кнопок не должен успеть дать один лишний отклик, декоративные
  // петли — один лишний виток, а звук — прозвучать до применения настройки.
  final modes = Future.wait<void>([
    SettingsService.loadPerfectionism(),
    SettingsService.loadBerserk(),
    SettingsService.loadHaptics().then((v) => Haptics.enabled = v),
    SettingsService.loadSounds().then((v) => Sounds.enabled = v),
    SettingsService.loadOptimize().then((v) => PerfPrefs.enabled.value = v),
  ]);

  // СТРАХОВКА НА ВЕСЬ СТАРТ. Любой шаг выше может зависнуть (диск, ключ,
  // плагин). Раньше это навсегда оставляло приложение на первом кадре —
  // ровно жалоба «висит на белом экране». Теперь через 3 с старт идёт
  // дальше с настройками по умолчанию: лучше открыться с системной темой,
  // чем не открыться вовсе. Сами шаги продолжают догружаться в фоне и
  // досылают значение в свои сервисы.
  await withinBudgetVoid(
    Future.wait<void>([
      migration,
      notifications,
      hasPin,
      theme,
      lang,
      fontFamily,
      itshnikVariant,
      itshnikFont,
      itshnikWallpaper,
      residentVariant,
      cyberVariant,
      residentWallpaper,
      cyberWallpaper,
      modes,
    ]),
    const Duration(seconds: 3),
    label: 'startup state',
  );
  // Тип деталей — из плагина уведомлений; связывать сам старт с этим типом
  // незачем, поэтому приводим на месте.
  final details = await withinBudget<NotificationAppLaunchDetails?>(
    notifications.then((value) => value as NotificationAppLaunchDetails?),
    const Duration(milliseconds: 300),
    fallback: null,
    label: 'notification launch details',
  );
  return _StartupState(
    hasPin: await hasPin,
    theme: await theme,
    lang: await lang,
    fontFamily: await fontFamily,
    launchedByNotification: details?.didNotificationLaunchApp == true,
    notificationPayload: details?.notificationResponse?.payload,
    notificationActionId: details?.notificationResponse?.actionId,
    itshnikVariant: await itshnikVariant,
    itshnikFont: await itshnikFont,
    itshnikWallpaper: (await itshnikWallpaper)?.path,
    itshnikWallpaperIsVideo: (await itshnikWallpaper)?.isVideo ?? false,
    residentVariant: await residentVariant,
    cyberVariant: await cyberVariant,
    residentWallpaper: await residentWallpaper,
    cyberWallpaper: await cyberWallpaper,
    newYearUnlocked: newYearUnlocked,
  );
}

Future<void> _restoreStartupBackup(Map<String, dynamic> backup) async {
  await JsonFile.beginBackupRecovery();
  // Keep any remaining legacy SharedPreferences data in the fresh encrypted
  // store before applying the selected backup on top of it.
  await migrateFromPrefs();

  const fileKeys = {
    'habits',
    'tasks',
    'task_categories',
    'alarms',
    'app_timers',
    'reality_check_data',
    'nutrition_meals',
    'ai_chat_history',
    'ai_pinned_messages',
    'ada_sync_state',
    'completion_log',
    'ny_event_2027',
  };
  const settingsKeys = {
    'setting_theme',
    'setting_locale',
    'setting_font_family',
    'setting_peach_dark',
    'setting_experimental',
    'setting_auto_save',
    'setting_dev_mode',
    'developer_prompt',
    'setting_auto_export',
    'setting_ai_guide',
    'setting_ai_key',
    'setting_ada_proactive',
    'setting_ai_tracking',
    'setting_agnes_key',
    'setting_gemini_key',
    'setting_modal_url',
    'setting_modal_key',
    'perfectionism_mode',
    'berserk_mode',
    'task_quick_notes_mode',
  };
  final settings = backup['app_settings'] is Map
      ? Map<String, dynamic>.from(backup['app_settings'] as Map)
      : <String, dynamic>{};

  for (final entry in backup.entries) {
    final key = entry.key;
    final value = entry.value;
    if (value == null || key == 'app_settings') continue;
    if (fileKeys.contains(key)) {
      if (value is String) await JsonFile.write(key, value);
    } else if (settingsKeys.contains(key)) {
      settings[key] = value;
    } else if (key == 'app_pin' && value is String) {
      await PinService.importBackupValue(value);
    } else if (value is String) {
      await globalPrefs.setString(key, value);
    } else if (value is bool) {
      await globalPrefs.setBool(key, value);
    } else if (value is int) {
      await globalPrefs.setInt(key, value);
    } else if (value is double) {
      await globalPrefs.setDouble(key, value);
    } else if (value is List && value.every((item) => item is String)) {
      await globalPrefs.setStringList(key, value.cast<String>());
    }
  }

  if (settings.isNotEmpty) {
    await JsonFile.write('app_settings', jsonEncode(settings));
  }
  await globalPrefs.setBool('migrated_to_json_file_v1', true);
  await JsonFile.completeBackupRecovery();

  // Восстановление завершает старт самостоятельно: обычный путь [_startApp]
  // после сбоя хранилища уже не вызовется, поэтому здесь нужен свой runApp.
  final startup = await _loadStartupState();
  _alarmBootPayload = await _readAlarmBootPayload();
  runApp(
    AgyshaApp(
      initialLocked: startup.hasPin,
      initialTheme: startup.theme,
      initialLanguageCode: startup.lang,
      initialFontFamily: startup.fontFamily,
      initialItshnikVariant: startup.itshnikVariant,
      initialItshnikFont: startup.itshnikFont,
      initialItshnikWallpaper: startup.itshnikWallpaper,
      initialItshnikWallpaperIsVideo: startup.itshnikWallpaperIsVideo,
      initialResidentVariant: startup.residentVariant,
      initialCyberVariant: startup.cyberVariant,
      initialResidentWallpaper: startup.residentWallpaper,
      initialCyberWallpaper: startup.cyberWallpaper,
      initialNewYearUnlocked: startup.newYearUnlocked,
      alarmBootPayload: _alarmBootPayload,
    ),
  );
}

/// Запуск ровно так, как его делает `main()`, но без побочных эффектов
/// окружения — для тестов старта.
///
/// Нужен, чтобы проверить ПОВЕДЕНИЕ: запуск обязан дойти до `runApp`, даже
/// если инициализация (prefs, Keystore, уведомления) не уложилась в бюджет.
/// Проверка «в исходнике есть `timeout`» этого не доказывает — она зелёная
/// и тогда, когда таймаут стоит не на том шаге.
Future<void> startAppForTesting() => _startApp(Stopwatch()..start());

/// Дошёл ли старт до `runApp` — то есть экран появился, а не остался на
/// фоне заставки. Флаг ставится ровно перед вызовом `runApp(AgyshaApp)`.
bool startupReachedApp() => _startupReachedApp;
bool _startupReachedApp = false;

/// Сторож старта уже поднял приложение с настройками по умолчанию.
/// Поздняя инициализация в этом случае НЕ вызывает `runApp` повторно —
/// иначе дерево пересоздалось бы у человека под пальцами.
bool _startupWatchdogFired = false;

/// Живой корень приложения и признак «стартовали с умолчаниями».
///
/// Если prefs не успели за бюджет, приложение открывается с fallback-темой.
/// Когда чтение всё-таки завершится, позднее состояние нужно ДОСЫЛАТЬ в уже
/// собранное дерево: иначе человек видит чужие настройки до перезапуска —
/// ровно «очнулось только с третьего захода».
AgyshaAppState? _currentAppState;
bool _lateStartupPending = false;

/// Работа, которой не место в окне старта: ждёт первый кадр и короткую
/// паузу, чтобы вход в приложение не делил кадры с сетью и плагинами.
///
/// Ничего отсюда не нужно первому экрану: проверка обновлений, чистка APK и
/// медиасервис — это фон. Ошибку не пробрасываем: старт важнее задачи.
void _inIdle(Duration delay, Future<void> Function() task) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_idleStopped) return;
    late final Timer timer;
    timer = Timer(delay, () async {
      _idleTimers.remove(timer);
      try {
        await task();
      } catch (error, stack) {
        swallow('idle startup task', error, stack);
      }
    });
    _idleTimers.add(timer);
  });
}

/// Отложенные стартовые задачи, ещё не начатые.
///
/// Дерево может быть снято раньше (выход из приложения, тест): без отмены
/// таймеры доживали до срабатывания и дёргали плагины в мёртвом процессе.
final Set<Timer> _idleTimers = <Timer>{};

/// Дерево уже снято: отложенные задачи не нужны и не должны создавать
/// таймеры (их кадр может прийти уже после `dispose`).
bool _idleStopped = false;

void _cancelIdleTasks() {
  _idleStopped = true;
  for (final timer in _idleTimers) {
    timer.cancel();
  }
  _idleTimers.clear();
}

/// Медиауведомление для «своей музыки» профиля: без этой инициализации
/// трек по-прежнему играет, но в шторке нет ни названия, ни кнопок.
/// Ошибка инициализации не должна мешать приложению стартовать.
Future<void> _initBackgroundAudio() async {
  if (kIsWeb) return;
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.wetcorp.agysha.music',
      androidNotificationChannelName: 'Музыка',
      // Своя белая иконка: штатный `mipmap/ic_launcher` — цветная
      // адаптивная иконка, и Android 13+ её не рисует в шторке.
      androidNotificationIcon: 'drawable/ic_stat_music',
      // Пауза из шторки не убирает уведомление: трек можно вернуть тем же
      // тапом, а кнопка «дальше» остаётся под рукой.
      androidStopForegroundOnPause: false,
      androidResumeOnClick: false,
      androidNotificationOngoing: true,
      androidNotificationClickStartsActivity: true,
    );
  } catch (error, stack) {
    // Платформа без фонового сервиса — музыка работает как раньше, но
    // причина остаётся в логе: иначе «в шторке нет кнопок» не отладить.
    swallow('background audio init', error, stack);
  }
}

/// Локаль для экрана диагностики сбоя старта.
///
/// Сбой мог произойти ДО того, как настройки прочитались, поэтому здесь
/// ничего не бросаем: prefs могут быть недоступны, а значение — пустым или
/// мусорным. Нужен просто «разумный» язык для текста ошибки.
Locale _startupDiagnosticLocale() {
  try {
    final code = globalPrefs.getString('setting_locale') ?? '';
    if (code == 'ru' || code == 'fr' || code == 'en') return Locale(code);
  } catch (_) {
    // Настройки недоступны — показываем английский.
  }
  return const Locale('en');
}

/// Страховка от «вечного белого экрана» на старте.
///
/// Если инициализация зависла на любом шаге (platform-канал не ответил,
/// Keystore занят, диск занят), на экране остаётся фон первого кадра —
/// в светлой теме это почти белое полотно. Человек видит «приложение
/// открылось и умерло». Через [_kStartupWatchdog] секунд поднимаем
/// приложение принудительно с настройками по умолчанию: дальше сервисы
/// сами дочитают prefs и обновят тему. PIN при этом спрашиваем, если он
/// вообще задан, — занижать блокировку нельзя.
Timer? _startupWatchdogTimer;
const Duration _kStartupWatchdog = Duration(seconds: 9);

void _armStartupWatchdog() {
  _startupWatchdogTimer?.cancel();
  _startupWatchdogTimer = Timer(_kStartupWatchdog, () {
    if (_startupReachedApp) return;
    _startupReachedApp = true;
    _startupWatchdogFired = true;
    var hasPin = true;
    try {
      // «Ещё не читали» — это не «PIN нет»: запираем.
      hasPin = PinService.hasPinKnown ?? true;
    } catch (_) {
      hasPin = true; // Не смогли прочитать — считаем, что PIN есть.
    }
    debugPrint('startup: сторож сработал, поднимаемся с умолчаниями');
    runApp(AgyshaApp(initialLocked: hasPin));
  });
}

/// Запуск приложения. Вынесено из [main], чтобы экран диагностики сбоя
/// старта мог повторить попытку: `onRetry` вызывает эту же функцию, и
/// успешный запуск просто заменяет диагностический корень рабочим.
Future<void> _startApp([Stopwatch? bootClock]) async {
  _idleStopped = false;
  // ПЕРВЫЙ КАДР — ДО загрузки. Раньше `runApp` вызывался только после всей
  // инициализации (SharedPreferences → Keystore-ключ → плагин уведомлений →
  // часовой пояс → intent будильника). На Realme/бюджетном железе каждый
  // шаг — обращение к диску или platform-каналу, их сумма висела до первого
  // кадра: окно Android с аватаркой просто замирало, и только потом
  // появлялся сплэш. Теперь мгновенно рисуем фирменный фон, а тяжёлое
  // делаем на его фоне.
  if (kIsWeb) {
    await _runStartup(bootClock);
  } else {
    // Свежий запуск Dart — это НОВЫЙ движок и новое дерево. Метка
    // `task_closed`, оставшаяся от прошлого «смахивания из недавних»,
    // относится к пути переиспользования движка (`_onResumed`): на свежем
    // старте она ложно превращает первый `resumed` в «задачу снесли» и
    // пересобирает дерево (`refreshApp`) прямо во время сплэша — отсюда
    // мигание и пустой экран. Гасим её заранее; ждём уже перед `runApp`,
    // чтобы не задерживать первый кадр.
    final clearTaskClosed = consumeTaskClosed();
    runApp(const _BootBackdrop());
    _armStartupWatchdog();
    // Даём движку нарисовать первый кадр, чтобы окно Android гарантированно
    // сменилось фоном до дисковых и platform-вызовов. Ожидание ОГРАНИЧЕНО:
    // если приложение открылось, но кадры пока не идут (окно перекрыто
    // системным диалогом, экран погас при старте по будильнику), `endOfFrame`
    // не завершился бы никогда — и загрузка не началась бы вовсе. Это ровно
    // тот «намертво завис, потом очухался» сценарий, поэтому не ждём дольше
    // 500 мс: фон всё равно на экране, а инициализация важнее.
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(milliseconds: 500),
      onTimeout: () {},
    );
    // Метка должна быть погашена ДО первого `resumed` (он приходит уже
    // после `runApp(AgyshaApp)`). К этому моменту канал обычно ответил.
    await clearTaskClosed.timeout(
      const Duration(milliseconds: 300),
      onTimeout: () => false,
    );
    await _runStartup(bootClock);
  }
}

/// Заставка первого кадра: тот же фирменный фон, что рисует Flutter-сплэш,
/// поэтому переход «окно Android → сплэш» незаметен. Своей анимации нет:
/// она стартует вместе с настоящим [SplashScreen], когда данные готовы.
/// Цвета первого кадра Flutter. ОБЯЗАНЫ совпадать с Android-ресурсами
/// (`values/colors.xml`: `brand_background` и `window_background`), иначе
/// между системным сплэшем прошивки и первым кадром снова мелькнёт другой
/// цвет. Совпадение держит `test/boot_backdrop_colors_test.dart`.
const Color kBootBackdropLight = Color(0xFFFFF8F6); // brand_background
const Color kBootBackdropDark = Color(0xFF17181C); // window_background

class _BootBackdrop extends StatelessWidget {
  const _BootBackdrop();

  static const Color _light = kBootBackdropLight;
  static const Color _dark = kBootBackdropDark;

  @override
  Widget build(BuildContext context) {
    // Пока тема из настроек не прочитана, ориентируемся на СИСТЕМНУЮ
    // яркость — ровно так же, как Android выбирает `values-night` для окна.
    // Благодаря этому системный сплэш, окно и первый кадр Flutter идут
    // одним цветом: вспышки между ними нет, сплэш прошивки как будто
    // отсутствует. Раньше здесь был #FFF0F5 при белом окне — три разных
    // цвета подряд и читались как мигание.
    final brightness = View.of(context).platformDispatcher.platformBrightness;
    final dark = brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? _dark : _light,
      // Не «пустой экран»: пока инициализация читает настройки, человек
      // видит тот же логотип, что и на сплэше. Раньше здесь был только
      // цвет — на медленном старте это читалось как «зависло на пустом
      // экране». Логотип статичный: никаких анимаций до первого кадра.
      child: Center(
        child: Container(
          width: 88,
          height: 88,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: BrandColors.blood.withValues(alpha: 0.85),
              width: 2.4,
            ),
          ),
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              color: Colors.white.withValues(alpha: dark ? 0.10 : 0.92),
            ),
            child: Image.asset(
              'assets/agysha.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              gaplessPlayback: true,
              cacheWidth: 256,
              cacheHeight: 256,
            ),
          ),
        ),
      ),
    );
  }
}

/// Что видит человек, если кадр не собрался (release).
///
/// Своя минимальная вёрстка без MaterialApp/темы/локализации: этот виджет
/// подставляется ВМЕСТО упавшего поддерева, поэтому он не имеет права
/// зависеть от того, что могло не построиться. Никаких ассетов и шрифтов —
/// только цвета и текст.
class BootErrorView extends StatelessWidget {
  const BootErrorView({super.key});

  @override
  Widget build(BuildContext context) {
    final dark =
        View.of(context).platformDispatcher.platformBrightness ==
        Brightness.dark;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: dark ? kBootBackdropDark : kBootBackdropLight,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Agysha',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: dark ? Colors.white : const Color(0xFF2A1B21),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Что-то пошло не так на этом экране.\n'
                  'Вернитесь назад — данные не потеряны.\n\n'
                  'Something went wrong on this screen.\n'
                  'Go back — your data is safe.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: dark
                        ? Colors.white.withValues(alpha: 0.72)
                        : const Color(0xFF2A1B21).withValues(alpha: 0.68),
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

/// Тяжёлая часть запуска: настройки, ключ, плагины, сплэш-логотип, payload
/// будильника. Вызывается уже ПОСЛЕ первого кадра (см. [_startApp]).
Future<void> _runStartup(Stopwatch? bootClock) async {
  // Edge-to-edge: контент рисуется ПОД системным статус-баром, чтобы
  // глобальное скругление углов (ClipRRect в корне) доходило и до верхних
  // углов экрана. Без этого сверху остаётся чёрная квадратная полоса
  // статус-бара, и при оттягивании крайних разделов (Будильники/РП)
  // верхние края выглядят незакруглёнными.
  // Вызов ДО runApp может быть сброшен первым кадром Flutter, поэтому
  // повторяем его в postFrameCallback сразу после первого кадра.
  if (!kIsWeb) {
    // Без ограничения этот вызов мог не ответить (занятый канал движка) и
    // держал ВСЮ инициализацию: на экране оставался фон первого кадра —
    // «вечный белый экран». Режим всё равно переставится ниже, после runApp.
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
    ).timeout(const Duration(milliseconds: 400), onTimeout: () {});
  }
  // Запуск — два независимых берега вместо одной цепочки.
  //
  // Раньше шаги шли строго последовательно: декод PNG → initPrefs →
  // миграция JSON → инициализация уведомлений → детали тапа → пин →
  // чтения настроек. Время до первого кадра = СУММА всех шагов, а на
  // слабом железе (Redmi с бюджетной flash) каждое обращение к диску и
  // каждый вызов плагина стоит миллисекунды, и они складывались в
  // заметные «чёрные/белые» доли секунды до сплэша.
  //
  // Декод логотипа не зависит ни от чего; prefs → миграция/настройки/
  // уведомления зависят от prefs, и этот порядок сохранён внутри
  // [_loadStartupState].
  // nullable, а не `late final`: если бюджет старта истёк, значение могло
  // не присвоиться, и обращение к `late` полю уронило бы запуск
  // (LateInitializationError) — то есть всё тот же неоткрывшийся экран.
  _StartupState? loaded;
  try {
    // ДЕДЛАЙН НА ВСЮ ИНИЦИАЛИЗАЦИЮ.
    //
    // Здесь долго ждали без ограничения. Первым шагом идёт `initPrefs()`
    // (SharedPreferences через platform-канал), потом `JsonFile.initialize()`
    // — и то и другое обращается к плагинам. Если канал не ответил (MIUI/
    // HyperOS, Keystore занят, окно системы поверх), ожидание не
    // завершалось НИКОГДА: `runApp(AgyshaApp)` не вызывался, на экране
    // оставался `_BootBackdrop` — ровно «вечный белый экран» из жалобы.
    // Бюджеты внутри `_loadStartupState` покрывали только часть шагов:
    // до первого из них стояли `initPrefs` и `JsonFile.initialize`.
    //
    // Теперь через 4 с старт идёт дальше с настройками по умолчанию, а
    // инициализация продолжается в фоне и досылает значения в сервисы.
    final startupFuture = _loadStartupState();
    unawaited(
      startupFuture.then((value) {
        loaded = value;
        // Бюджет мог истечь раньше: применяем настройки к уже открытому
        // приложению, а не оставляем fallback до следующего запуска.
        if (_startupReachedApp) _currentAppState?._applyLateStartup(value);
      }, onError: (Object _, StackTrace _) {}),
    );
    await withinBudgetVoid(
      Future.wait(<Future<void>>[_predecodeSplashLogo(), startupFuture]),
      const Duration(seconds: 4),
      label: 'startup init',
    );
  } catch (error, stackTrace) {
    debugPrint('Application startup failed: $error\n$stackTrace');
    if (JsonFile.canRecoverFromBackup(error)) {
      runApp(
        LocaleProvider(
          locale: _startupDiagnosticLocale(),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: StartupRecoveryScreen(onRestore: _restoreStartupBackup),
          ),
        ),
      );
      return;
    }
    // Любой другой сбой старта — не «чёрный экран»: показываем экран
    // диагностики с текстом ошибки, стеком и кнопкой «Попробовать снова».
    // Раньше здесь был `rethrow`, и главный изолят умирал молча — пользователь
    // видел только тёмное окно приложения без единого слова.
    runApp(
      StartupDiagnosticApp(
        locale: _startupDiagnosticLocale(),
        error: '$error',
        stack: '$stackTrace',
        onRetry: _startApp,
      ),
    );
    return;
  }
  // Бюджет выше мог истечь раньше, чем прочитались настройки. Тогда стартуем
  // с разумными значениями по умолчанию: приложение обязано открыться, а
  // настройки догрузятся в фоне (сервисы читают их сами и уведомляют).
  // Иначе обращение к неприсвоенному `late` полю уронило бы запуск.
  // Признак PIN уточняем отдельно: `fallback` по умолчанию считает, что его
  // нет, а показывать контент до блокировки нельзя.
  final ready =
      loaded ??
      _StartupState.fallback.withHasPin(await _resolveStartupHasPin());
  // Если настройки не успели, поздний ответ ещё придёт — применим его к
  // живому дереву (см. [AgyshaAppState._applyLateStartup]).
  _lateStartupPending = loaded == null;

  // Payload будильника читаем до первого кадра: от него зависит, что
  // станет домашним экраном (см. [_AlarmBootHost]). Это один вызов
  // platform-канала; на случай зависшего канала ограничиваем его, чтобы
  // приложение не осталось на заставке навсегда.
  _alarmBootPayload = await _readAlarmBootPayload().timeout(
    const Duration(milliseconds: 1500),
    onTimeout: () => null,
  );

  if (_startupWatchdogFired) {
    // Сторож уже поднял приложение (см. [_armStartupWatchdog]). Повторный
    // runApp пересоздал бы дерево на глазах у человека. Если настройки уже
    // прочитаны — досылаем их; если нет, поздний ответ применит [_applyLateStartup]
    // через [startupFuture.then], поэтому pending не снимаем.
    if (loaded != null) _currentAppState?._applyLateStartup(ready);
    return;
  }
  _startupReachedApp = true;
  _startupWatchdogTimer?.cancel();
  runApp(
    AgyshaApp(
      initialLocked: ready.hasPin,
      initialTheme: ready.theme,
      initialLanguageCode: ready.lang,
      initialFontFamily: ready.fontFamily,
      initialItshnikVariant: ready.itshnikVariant,
      initialItshnikFont: ready.itshnikFont,
      initialItshnikWallpaper: ready.itshnikWallpaper,
      initialItshnikWallpaperIsVideo: ready.itshnikWallpaperIsVideo,
      initialResidentVariant: ready.residentVariant,
      initialCyberVariant: ready.cyberVariant,
      initialResidentWallpaper: ready.residentWallpaper,
      initialCyberWallpaper: ready.cyberWallpaper,
      initialNewYearUnlocked: ready.newYearUnlocked,
      alarmBootPayload: _alarmBootPayload,
    ),
  );
  // Замер кадров включаем ПОСЛЕ runApp: до первого кадра нет ни одного
  // замера, а `addTimingsCallback` живёт на binding'е. Пишет только кадры
  // дольше бюджета, поэтому в обычной сборке молчит.
  JankProbe.start();
  // Тихая проверка обновлений раз в сутки (БЕЗ диалогов): если на GitHub есть
  // релиз новее, таблетка в Настройках сразу предложит обновиться.
  // В сборке для F-Droid самообновление выключено — проверку не запускаем.
  if (kSelfUpdateEnabled) {
    // Плюс плашка «вышла новая версия» — но не поверх запроса PIN.
    // Проверка идёт в простое: сеть и разбор ответа GitHub не должны
    // делить кадры с первым экраном (это была заметная ступенька входа).
    _inIdle(
      const Duration(milliseconds: 2500),
      () => _checkUpdates(announce: !ready.hasPin),
    );
    // Слушаем итог самообновления: успех показываем «обновлено», а отказ
    // системы (Play Protect и т. п.) — понятной подсказкой. В F-Droid
    // самообновления нет, поэтому и слушатель не нужен.
    _watchInstallOutcome();
    // Удаляем APK, которым уже установлена эта версия: после автообновления
    // он оставался на телефоне и копил мегабайты.
    _inIdle(const Duration(milliseconds: 3600), Installer.cleanupInstalledApk);
    _inIdle(const Duration(milliseconds: 2600), _adoptBackgroundUpdate);
    _inIdle(const Duration(milliseconds: 3000), _prepareBackgroundUpdateCheck);
  }
  // Повторный edge-to-edge ПОСЛЕ первого кадра — на MIUI/HyperOS вызов  // до runApp не применяется (Flutter сбрасывает системный UI при старте).
  // Без него сверху остаётся чёрная квадратная полоса статус-бара, и
  // верхние углы экрана не закруглены при оттягивании крайних разделов.
  if (!kIsWeb) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setSystemUIOverlayStyle(
        const SystemUiOverlayStyle(
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
        ),
      );
    });
  }

  // Обратная живая синхронизация: мини-окошко (отдельный движок) сообщает
  // о смене аватарки — применяем к общему notifier'у, все аватарки главного
  // чата обновляются мгновенно.
  if (!kIsWeb) {
    FlutterOverlayWindow.overlayListener.listen((msg) {
      // Тап по пузырю: мини-окошко больше не открывается — пузырь просит
      // показать ОБЫЧНЫЙ чат Ады (OverlayService уже поднял приложение).
      if (msg is Map && msg['cmd'] == kOpenAdaChatCmd) {
        _openAdaFromBubble();
        return;
      }
      if (msg is Map && msg['cmd'] == 'sync_avatar') {
        final v = msg['variant'];
        if (v is int) {
          final clamped = v.clamp(0, adaVariants.length - 1);
          adaAvatarVariant.value = clamped;
          try {
            globalPrefs.setInt('ada_avatar_variant', clamped);
          } catch (_) {}
        }
      }
    });
  }

  // Разрешения на уведомления и будильники пользователь включает сам
  // в настройках приложения (SettingsScreen). Здесь только перепланировка.
  Future.delayed(const Duration(milliseconds: 500), _rescheduleAllOnStart);

  // Автосохранение — загружаем данные ПЕРВЫМ ДЕЛОМ, потом стартуем таймер
  // только если пользователь включал autosave. Future сохраняем: переход на
  // Home ждёт его (см. [_goHome]) — иначе на слабом железе сплэш заканчивался
  // раньше загрузки, Home монтировался с пустыми сервисами и списки «мигали»
  // пустым состоянием, пока данные не доедут.
  _dataReady = _loadStartupData();

  // Флаг — уже обработали запуск от будильника, чтобы не открыть
  // WakeTaskScreen дважды (из getLaunchDetails и getAlarmPayload).
  bool alarmHandled = false;

  if (ready.launchedByNotification) {
    _pendingAlarmPayload = ready.notificationPayload;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleNotificationTap(_pendingAlarmPayload, ready.notificationActionId);
      _pendingAlarmPayload = null;
      alarmHandled = true;
    });
  }

  // Кнопка «Обновить» из шторки на части прошивок приходит обычным
  // запуском: плагин отдаёт пустой actionId, и нажатие терялось. Нативная
  // сторона помнит такой запуск — забираем флаг один раз и доводим дело до
  // загрузки, не дожидаясь готовности интерфейса.
  if (!kIsWeb) {
    try {
      final pendingAction = await _alarmPayloadChannel.invokeMethod<String>(
        'consumeUpdateAction',
      );
      if (pendingAction == 'update') {
        // Не сверяемся с ready.notificationActionId: плагин мог не отдать
        // детали запуска, и тогда кнопка терялась. Повтор внутри
        // _runUpdateFromShade гасится по времени.
        unawaited(_runUpdateFromShade());
      }
    } catch (_) {}
  }

  // Также проверяем payload из intent (для fullScreenIntent).
  if (!kIsWeb) {
    try {
      final intentPayload = await _alarmPayloadChannel.invokeMethod<String>(
        'getAlarmPayload',
      );
      if (!alarmHandled && intentPayload != null && intentPayload.isNotEmpty) {
        _pendingAlarmPayload = intentPayload;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _handleNotificationTap(_pendingAlarmPayload);
          _pendingAlarmPayload = null;
        });
      }
    } catch (_) {}
  }
}
