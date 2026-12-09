import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'screens/splash_screen.dart';
import 'utils/android_settings.dart' show setSecureWindow;
import 'screens/lock_screen.dart';
import 'screens/home_screen.dart';
import 'screens/wake_task_screen.dart';
import 'screens/startup_recovery_screen.dart';
import 'screens/startup_diagnostic_screen.dart';
import 'widgets/mutilated_overlay.dart';
import 'widgets/metel_overlay.dart';
import 'widgets/itshnik_overlay.dart';
import 'widgets/itshnik_tap_effects.dart';
import 'widgets/matrix_overlay.dart';
import 'widgets/resident_overlay.dart';
import 'widgets/resident_tap_effects.dart';
import 'widgets/cyber_overlay.dart';
import 'widgets/cyber_tap_effects.dart';
import 'theme/cyber_theme.dart';
import 'theme/itshnik_theme.dart';
import 'theme/matrix_theme.dart';
import 'theme/resident_theme.dart';
import 'theme/new_year_keys.dart';
import 'theme/new_year_theme.dart';
import 'widgets/new_year_overlay.dart';
import 'widgets/new_year_tap_effects.dart';
import 'services/music_service.dart';
import 'services/style_options.dart';
import 'l10n/locale_provider.dart';
import 'l10n/translations.dart';
import 'services/pin_service.dart';
import 'services/dynamic_color_service.dart';
import 'services/display_mode.dart';
import 'services/settings_service.dart';
import 'services/notification_service.dart';
import 'services/noise_mask_service.dart';
import 'services/alarm_black_box.dart';
import 'services/alarm_scheduler.dart';
import 'services/haptics.dart';
import 'services/sounds.dart';
import 'theme/app_theme.dart';
import 'utils/ambient_loop.dart';
import 'utils/decor_prefs.dart';
import 'utils/design_tokens.dart' show BrandColors;
import 'utils/motion_prefs.dart';
import 'utils/perf_prefs.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show NotificationAppLaunchDetails;

import 'utils/bounded_wait.dart';
import 'utils/swallow.dart';
import 'models/alarm.dart';
import 'models/wake_task.dart';
import 'services/alarm_service.dart';
import 'services/reality_check_service.dart';
import 'services/habit_service.dart';
import 'services/task_service.dart';
import 'services/timer_service.dart';
import 'services/prefs.dart';
import 'services/nutrition_service.dart';
import 'services/profile_service.dart';
import 'services/score_service.dart';
import 'services/ai_guide_service.dart';
import 'services/json_file.dart';
import 'services/migration.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import 'overlay/ada_overlay.dart'
    show
        initOverlayChannel,
        syncOverlayAvatarFromHost,
        syncOverlayModelFromHost,
        fadeOutOverlayFromHost,
        resetOverlayFromHost,
        kOpenAdaChatCmd,
        AdaOverlayApp;
import 'overlay/overlay_bridge.dart';
import 'overlay/launch_intent.dart'
    show
        listenOpenAdaChat,
        consumePendingOpenAdaChat,
        consumeTaskClosed,
        shouldOpenAdaChatOnLaunch;
import 'widgets/ada_avatars.dart';
import 'widgets/ai_guide.dart';
import 'utils/page_transitions.dart';
import 'utils/snackbar.dart';
import 'utils/jank_probe.dart';
import 'services/action_log.dart';
import 'services/debug_service.dart';
import 'services/error_log.dart';
import 'services/update_service.dart';
import 'services/update_notice.dart';
import 'services/installer.dart';
import 'services/app_version.dart';
export 'services/backup_service.dart';
import 'services/backup_service.dart';
import 'services/background_update_check.dart';
import 'utils/avatar_image.dart';

final NotificationService notificationService = NotificationService();
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Наблюдатель для jank-пробы: по нему в логе кадров видно, НА КАКОМ экране
/// снят каждый медленный кадр. Экземпляр — верхнего уровня намеренно:
/// `NavigatorObserver` переживает пересборки `MaterialApp`, а новый объект на
/// каждом build сбрасывал бы стек роутов.
final JankRouteObserver _jankObserver = JankRouteObserver();

/// Пишет в журнал действий переходы по именованным маршрутам (только когда
/// логирование включено в меню отладки).
final ActionLogRouteObserver _actionLogObserver = ActionLogRouteObserver();
Timer? _autoSaveTimer;
bool _autoSaveFailureActive = false;

/// Короткая пауза перед записью после правки. Одна запись на серию правок
/// (перетасовал пять задач — пишем один раз), но не десять секунд, как у
/// периодического тика: если приложение свернут или убьют сразу после
/// правки, данные уже на диске.
Timer? _autoSaveDebounce;
bool _autoSaveSaving = false;
bool _autoSaveDirty = false;

/// Слушатели сторов → что писать, когда стор изменился. Сервисы —
/// синглтоны, поэтому ключ переживает пересоздание списка.
final Map<ChangeNotifier, VoidCallback> _autoSaveListeners = {};

/// Сторы, менявшиеся с прошлой записи. Пишем только их (и раз в минуту —
/// всё подряд): тик каждые 10 секунд больше не сериализует и не читает
/// шесть документов, из которых не изменился ни один.
final Set<ChangeNotifier> _autoSavePending = <ChangeNotifier>{};
int _autoSaveTicks = 0;

/// Включено ли автосохранение прямо сейчас. Нужен, чтобы тик, который уже
/// шёл в момент выключения, не завёл таймер заново, и чтобы уход в фон
/// мог сохранить данные.
bool _autoSaveOn = false;
// Флаг — WakeTaskScreen уже показан, не пушить второй при тапе
// по уведомлению (onNewIntent → onNewAlarmPayload).
bool _wakeScreenShowing = false;

/// Когда последний раз открывали чат Ады тапом по пузырю. Один тап доходит
/// до приложения несколькими каналами (native, метка в prefs, команда
/// оверлея) — без этой отметки чат открывался повторно и мигал.
DateTime? _lastBubbleOpenAt;

/// Просьба открыть Аду пришла, пока был PIN/сплэш/загрузка. Держим её до
/// первого Home-кадра: иначе чат либо оказывается под LockScreen, либо его
/// стирает `pushAndRemoveUntil` при переходе на главный экран.
bool _pendingAdaOpen = false;

/// Home уже на экране. До этого `showAiGuideChat` открывать нельзя: на
/// холодном старте контекст есть у сплэша, и лист Ады уходил вместе с ним.
bool _homeReady = false;

/// Payload будильника, с которым приложение ЗАПУЩЕНО (холодный старт).
///
/// Читается из нативного intent ДО runApp. Это принципиально: раньше экран
/// задачи открывался поверх дерева, которое ещё строилось, — а параллельно
/// доигрывал SplashScreen и в конце вызывал `_goHome()` с
/// `pushAndRemoveUntil((route) => false)`, то есть стирал ВСЕ роуты вместе
/// с только что открытым экраном будильника. Будильник «срабатывал», но
/// человек видел обычный главный экран. Теперь payload известен до первого
/// кадра, и экран задачи становится домашним — сплэш и PIN не запускаются.
String? _alarmBootPayload;

/// Готовность данных к первому Home-кадру: пять сервисов + автосохранение.
///
/// Переход со сплэша ждёт этот Future ([_goHome]), чтобы Home монтировался
/// уже с загруженными списками, а не мигал пустым состоянием.
Future<void>? _dataReady;

/// Читает с диска все пять сервисов и поднимает фоновые задачи старта.
///
/// Вынесено из [_startApp], чтобы переход на Home мог дождаться результата.
Future<void> _loadStartupData() async {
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

/// Маппинг prefs-ключей на короткие имена, чтобы при экспорте обратно
/// в payload ключи совпадали с именами, которыми пользуется импорт
/// в settings_screen.
/// Все локальные хранилища, которые автосохранение обязано записывать.
/// Подписка на их изменения — вторая половина автосохранения: десятисекундный
/// тик не успевал, если человек правил данные и сразу закрывал приложение.
/// Таймер — исключение: он тикает и зовёт слушателей каждую секунду, а
/// свой runtime-снапшот уже пишет сам раз в 10 секунд. Подписка на него
/// означала бы запись ВСЕХ файлов ежесекундно, поэтому в списке его нет:
/// его файл пишется вместе с каждым непустым проходом автосохранения.
Map<ChangeNotifier, Future<void> Function()> _localStores() =>
    <ChangeNotifier, Future<void> Function()>{
      HabitService(): () => HabitService().forceSave(),
      TaskService(): () => TaskService().forceSave(),
      AlarmService(): () => AlarmService().forceSave(),
      RealityCheckService(): () => RealityCheckService().forceSave(),
      NutritionService(): () => NutritionService().forceSave(),
      ProfileService(): () => ProfileService().forceSave(),
    };

void startAutoSave() {
  _autoSaveOn = true;
  SettingsService.autoSaveEnabled.value = true;
  _autoSaveTimer?.cancel();
  _autoSaveTimer = null;
  _listenLocalStores(true);
  _autoSaveTick();
}

void _listenLocalStores(bool attach) {
  for (final entry in _autoSaveListeners.entries) {
    entry.key.removeListener(entry.value);
  }
  _autoSaveListeners.clear();
  _autoSavePending.clear();
  if (!attach) return;
  for (final store in _localStores().keys) {
    void listener() => _onLocalStoreChanged(store);
    _autoSaveListeners[store] = listener;
    store.addListener(listener);
  }
  // Первый проход после включения пишет всё: до него на диск ничего не шло.
  _autoSavePending.addAll(_autoSaveListeners.keys);
}

void _onLocalStoreChanged(ChangeNotifier store) {
  if (!_autoSaveOn) return;
  _autoSavePending.add(store);
  if (_autoSaveSaving) {
    // Правка пришла, пока шла запись: её данные в этот проход не попали.
    _autoSaveDirty = true;
    return;
  }
  _scheduleAutoSave();
}

void _scheduleAutoSave() {
  _autoSaveDebounce?.cancel();
  _autoSaveDebounce = Timer(const Duration(milliseconds: 900), () {
    if (_autoSaveOn) _saveAllData();
  });
}

/// Немедленная запись всех данных: включение автосохранения, уход в фон,
/// ручной вызов после «Сохранить сейчас».
Future<void> flushAutoSaveNow() => _saveAllData(force: true);

/// Пишет локальные данные на диск один раз, без запуска таймера.
///
/// По умолчанию — только изменившиеся с прошлого прохода сторы: каждая
/// запись сериализует документ целиком, и полный проход каждые 10 секунд
/// на шести файлах давал регулярный кадр-проглот даже без единой правки.
Future<void> _saveAllData({bool force = false}) async {
  if (_autoSaveSaving) return;
  final jobs = _localStores();
  final pending = force ? jobs.keys.toList() : _autoSavePending.toList();
  if (pending.isEmpty && !force) {
    // Ничего не менялось: остальные документы не сериализуем вовсе, но
    // время последнего сохранения двигаем как раньше — по нему человек
    // проверяет, что автосохранение живо. Таймер не подписан на слушателей
    // (тикает каждую секунду) и сам сравнивает состояние со снимком, так
    // что неизменённые данные на диск не идут.
    await TimerService().forceSave();
    await SettingsService.markAutoSaveOk();
    return;
  }
  _autoSaveSaving = true;
  _autoSavePending.clear();
  try {
    // Параллельно — не блокируем UI последовательной записью файлов.
    await Future.wait([
      for (final store in pending) jobs[store]!(),
      // Таймер не стор-источник (тикает каждую секунду), но его состояние
      // должно пережить перезапуск — пишем вместе с любым проходом.
      TimerService().forceSave(),
    ]);
    _autoSaveFailureActive = false;
    await SettingsService.markAutoSaveOk();
  } catch (error, stackTrace) {
    // Не потеряли: следующий тик попробует эти сторы снова.
    _autoSavePending.addAll(pending);
    if (!_autoSaveFailureActive) {
      _autoSaveFailureActive = true;
      _reportPersistenceFailure(error, stackTrace);
    }
  } finally {
    _autoSaveSaving = false;
    if (_autoSaveDirty && _autoSaveOn) {
      _autoSaveDirty = false;
      _scheduleAutoSave();
    }
  }
}

Future<void> _autoSaveTick() async {
  _autoSaveTicks++;
  // Раз в минуту — полный проход по всем файлам: страховка на случай, если
  // какой-то стор изменился, не позвав слушателей.
  await _saveAllData(force: _autoSaveTicks % 6 == 0);
  // Тик мог доработать уже после выключения автосохранения — тогда новый
  // таймер не заводим, иначе оно продолжало бы работать «выключенным».
  if (!_autoSaveOn) return;
  // Увеличиваем интервал с 3 до 10 секунд, чтобы снизить нагрузку на диск.
  _autoSaveTimer = Timer(const Duration(seconds: 10), _autoSaveTick);
}

void _reportPersistenceFailure(Object error, StackTrace stackTrace) {
  debugPrint('Local data operation failed: $error\n$stackTrace');

  void show(BuildContext context) {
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

  final context = navigatorKey.currentContext;
  if (context != null && context.mounted) {
    show(context);
  } else {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final retryContext = navigatorKey.currentContext;
      if (retryContext != null && retryContext.mounted) show(retryContext);
    });
  }
}

void stopAutoSave() {
  _autoSaveOn = false;
  SettingsService.autoSaveEnabled.value = false;
  _autoSaveTimer?.cancel();
  _autoSaveTimer = null;
  _autoSaveDebounce?.cancel();
  _autoSaveDebounce = null;
  _autoSaveDirty = false;
  _listenLocalStores(false);
}

/// Показывает итог самообновления, когда он приходит.
///
/// Слушатель глобальный, а не в таблетке «Обновление»: после УСПЕШНОЙ
/// установки Android подменяет процесс, и виджет, запустивший установку, уже
/// не существует. Итог прилетает либо push-вызовом, либо pull-запросом при
/// следующем запуске (см. Installer.listen) — оба пути приходят сюда.
void _watchInstallOutcome() {
  if (_watchingInstallOutcome) return;
  _watchingInstallOutcome = true;
  Installer.listen();
  Installer.outcomes.listen((outcome) {
    if (!outcome.isFailure && !outcome.isSuccess) return;
    _showInstallOutcome(outcome);
  });
}

bool _watchingInstallOutcome = false;

/// Тихая проверка обновлений, а затем плашка «вышла новая версия».
///
/// [announce] выключают на заблокированном экране: плашка живёт в оверлее
/// выше маршрутов и легла бы поверх запроса PIN. Такую версию озвучиваем
/// уже после разблокировки (см. `unlock`).
Future<void> _checkUpdates({bool announce = true}) async {
  // Фоновая проверка (WorkManager) пишет кэш выпуска и отметку «баннер уже
  // был» в СВОЁМ изоляте. Главный изолят держит SharedPreferences в памяти,
  // поэтому без перечитывания он видел старые значения: повторно ставил
  // баннер и не находил выпуск для кнопки «Обновить». Перечитываем диск
  // перед решениями, которые от этих ключей зависят.
  try {
    await globalPrefs.reload();
  } catch (_) {}
  // Обновились, а баннер о прошлом выпуске остался в шторке — снимаем его
  // ДО новой проверки. Иначе получались две строки об одном обновлении.
  await UpdateService.instance.dropInstalledAnnouncement();
  await UpdateService.instance.silentDailyCheck();
  // Баннер в шторку ставим всегда, даже на заблокированном экране: плашку
  // внутри приложения там показывать нельзя (она легла бы поверх PIN), а
  // системный баннер живёт своей жизнью. Если показ не удался, следующий
  // `notifyShadeFromCache()` повторит его без похода в сеть.
  await UpdateNotice.instance.notifyShadeFromCache();
  if (announce) await UpdateNotice.instance.announce(pendingUpdate.value);
}

/// Догоняет загрузку обновления, пережившую перезапуск приложения.
///
/// Пользователь нажал «Обновить» и ушёл из приложения; APK при этом
/// докачался системным менеджером загрузок. Здесь доводим дело до установки,
/// чтобы обновление не оставалось «скачанным, но не поставленным».
Future<void> _adoptBackgroundUpdate() async {
  // Не мешаем сплэшу и первому кадру.
  await Future<void>.delayed(const Duration(seconds: 3));
  try {
    await UpdateService.instance.adoptBackgroundDownload();
  } catch (_) {}
}

/// Кэширует версию и ABI для фонового изолята и ставит периодическую
/// проверку релизов в WorkManager.
///
/// В фоне нет нативного канала `appInfo`, поэтому версия, имя и ABI
/// записываются сюда при каждом запуске: после установки обновления они
/// обновятся сами. Всё, кроме регистрации, не критично — ошибку глотаем,
/// чтобы запуск приложения не зависел от планировщика.
Future<void> _prepareBackgroundUpdateCheck() async {
  // Регистрацию задачи ставим независимо от того, прочиталась ли версия:
  // без версии проверка промолчит, но расписание уже будет стоять и начнёт
  // работать со следующего запуска. Раньше любой сбой чтения appInfo/ABI
  // уносил с собой и саму регистрацию — тихо, до самого переустановления.
  try {
    final info = await Installer.appInfo();
    if (info != null) {
      await globalPrefs.setInt(kAppVersionCodeKey, info.versionCode);
      await globalPrefs.setString(kAppVersionNameKey, info.versionName);
    }
  } catch (error) {
    debugPrint('background update version cache failed: $error');
  }
  try {
    await globalPrefs.setString(kAppAbiKey, await Installer.supportedAbi());
  } catch (error) {
    debugPrint('background update abi cache failed: $error');
  }
  // Не `registerBackgroundUpdateCheck` напрямую: если человек выключил
  // уведомления об обновлениях, задача должна БЫТЬ СНЯТА, а не тикать вхолостую.
  await syncBackgroundUpdateRegistration();
}

/// Показывает итог, дожидаясь готовности дерева.
///
/// На старте результат может прийти ДО первого кадра (pull-запрос уходит
/// сразу в listen), когда `navigatorKey.currentContext` ещё null. Поэтому
/// не теряем его, а повторяем попытку в следующих кадрах — пока контекст не
/// появится.
void _showInstallOutcome(InstallOutcome outcome, [int attempt = 0]) {
  final context = navigatorKey.currentContext;
  if (context == null || !context.mounted) {
    if (attempt < 120) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showInstallOutcome(outcome, attempt + 1),
      );
    }
    return;
  }
  if (outcome.isSuccess) {
    // Версия в «О приложении» берётся из манифеста — после обновления
    // подтягиваем её ДО показа, иначе в тексте останется старая.
    unawaited(
      AppVersion.refresh().then((version) {
        final ctx = navigatorKey.currentContext;
        if (ctx == null || !ctx.mounted) return;
        showBeautifulSnackBar(
          ctx,
          message: Translations.t(
            'updateInstalled',
            ctx,
            'Обновлено до v{v}',
          ).replaceAll('{v}', version),
          icon: Icons.system_update_alt,
        );
      }),
    );
  } else {
    // Система отклонила установку (STATUS_FAILURE_BLOCKED — типично вердикт
    // Play Protect на незнакомый сайдлоад). Даём не только текст, но и путь:
    // кнопка открывает экран Play Protect / «Безопасность», где вердикт
    // видно и можно переопределить. Без этого пользователь упирался в тупик.
    showBeautifulSnackBar(
      context,
      message: Translations.t(
        'updateInstallBlocked',
        context,
        'Система заблокировала обновление. Разрешите установку из этого источника и попробуйте снова.',
      ),
      icon: Icons.warning_amber_rounded,
      iconColor: Colors.redAccent,
      duration: const Duration(seconds: 8),
      actionLabel: Translations.t('open', context, 'Открыть'),
      onAction: Installer.openPlayProtectSettings,
    );
  }
}

String? _pendingAlarmPayload;
// Канал будильника: getAlarmPayload / stopAlarmSound / onNewAlarmPayload.
// Создаётся СРАЗУ (см. комментарий у [_backupChannel]) — иначе первый invoke
// падал с LateInitializationError и обработчик onNewAlarmPayload не вставал.
final MethodChannel _alarmPayloadChannel = const MethodChannel(
  'com.wetcorp.agysha/alarm_payload',
);

/// Действие «Обновить» из шторки приходит ДВУМЯ путями: колбэком плагина
/// уведомлений и нативным каналом MainActivity (см. `onNewIntent`). Оба
/// несут один payload, поэтому второй вызов в пределах пары секунд — это
/// тот же тап, а не новое намерение. Без этого APK качался бы дважды.
String? _lastUpdateActionPayload;
DateTime? _lastUpdateActionAt;
const Duration _updateActionDedupe = Duration(seconds: 3);

/// Защита самого пути «Обновить из шторки» от двух входов: ответа плагина
/// и отложенной нативной метки. Оба могут прийти в одном запуске.
DateTime? _lastShadeUpdateAt;

/// Кнопка «Обновить» из шторки — единая точка для обоих путей нажатия:
/// ответа плагина на действие и «просто запуска» (на части прошивок
/// действие теряется; нативная сторона запоминает такой запуск, и при
/// старте его добирает вызывающий код). Дедупликацию повторов делает
/// [_handleNotificationTap], поэтому двойного скачивания не будет.
Future<void> _runUpdateFromShade() async {
  final now = DateTime.now();
  if (_lastShadeUpdateAt != null &&
      now.difference(_lastShadeUpdateAt!) < _updateActionDedupe) {
    return;
  }
  _lastShadeUpdateAt = now;
  // Нативная сторона могла запомнить нажатие в prefs, даже если канал
  // успел доставить actionId. Забираем флаг здесь же, чтобы возврат в
  // приложение не запустил ту же загрузку второй раз.
  if (!kIsWeb) {
    try {
      await _alarmPayloadChannel.invokeMethod<String>('consumeUpdateAction');
    } catch (_) {}
  }
  // Кнопку могли нажать в живом приложении после фоновой проверки. Её кэш
  // записан другим изолятом — без reload() `knownUpdate()` пуст, и нажатие
  // уходило в сетевую проверку, которая на плохой связи ничего не находила.
  try {
    await globalPrefs.reload();
  } catch (_) {}
  // О версии могли сообщить раньше, поэтому берём сохранённый выпуск, а
  // если его нет — проверяем принудительно: суточный интервал здесь не указ.
  var info = UpdateNotice.instance.knownUpdate();
  // Кэш мог остаться от прошлого выпуска: после установки он уже не новее.
  // Иначе «Обновить» скачивал ту же версию и система отвечала «не установлено».
  if (info != null &&
      UpdateService.compareVersionNames(info.versionName, AppVersion.current) <=
          0) {
    info = null;
  }
  if (info == null) {
    await UpdateService.instance.silentDailyCheck(force: true);
    info = pendingUpdate.value ?? UpdateNotice.instance.knownUpdate();
  }
  if (info != null) {
    // Не показываем баннер заново: кнопка уже закрыла его своим
    // cancelNotification. Повторный announce() ставил вторую строку в
    // шторку, а следующий hide() не всегда успевал её убрать — человек
    // видел два уведомления об одном выпуске. Загрузка и прогресс сами
    // скажут, что кнопка сработала.
    await UpdateNotice.instance.installFromNotification(info);
    return;
  }
  // Сети нет или релиз снят: молча ничего не делать нельзя — человек уже
  // нажал кнопку.
  final context = navigatorKey.currentContext;
  if (context != null && context.mounted) {
    showBeautifulSnackBar(
      context,
      message: Translations.t(
        'updateCheckFailed',
        context,
        'Не удалось проверить обновление. Попробуйте позже.',
      ),
      icon: Icons.error_outline,
      iconColor: Colors.redAccent,
      groupKey: 'update',
      duration: const Duration(seconds: 4),
    );
  }
}

/// Подбирает отложенное нажатие «Обновить», если нативный канал не успел
/// отдать его в живом приложении (или actionId потерялся на прошивке).
Future<void> _consumePendingUpdateAction() async {
  if (kIsWeb) return;
  try {
    final pending = await _alarmPayloadChannel.invokeMethod<String>(
      'consumeUpdateAction',
    );
    if (pending == 'update') unawaited(_runUpdateFromShade());
  } catch (_) {}
}

Future<void> _handleNotificationTap(String? payload, [String? actionId]) async {
  // «Позже» не открывает приложение и не должно показывать плашку.
  if (actionId == 'dismiss') return;
  if (actionId == 'update') {
    final now = DateTime.now();
    final last = _lastUpdateActionAt;
    if (_lastUpdateActionPayload == payload &&
        last != null &&
        now.difference(last) < _updateActionDedupe) {
      return;
    }
    _lastUpdateActionPayload = payload;
    _lastUpdateActionAt = now;
  }
  // actionId может прийти без payload (например, плагин уже отдал
  // действие отдельным колбэком). Для «Обновить» версия берётся из
  // сохранённого выпуска, поэтому payload не обязателен.
  final isUpdateAction =
      actionId == 'update' || (payload?.startsWith('update:') ?? false);
  if (!isUpdateAction && payload == null) return;
  if (isUpdateAction) {
    // Кнопка «Обновить» в шторке СРАЗУ качает APK, не уводя человека в
    // экран «Что нового»; тап по самому баннеру только показывает плашку.
    if (actionId == 'update') {
      await _runUpdateFromShade();
      return;
    }
    var info = UpdateNotice.instance.knownUpdate();
    if (info == null) {
      await UpdateService.instance.silentDailyCheck(force: true);
      info = pendingUpdate.value ?? UpdateNotice.instance.knownUpdate();
    }
    await UpdateNotice.instance.announce(info, force: true);
    return;
  }
  if (payload == null) return;
  if (payload.startsWith('ada:')) {
    // Уведомление Ада-трекинга (утренний отчёт / вечерний разбор) —
    // открываем мини-чат с Адой, чтобы можно было продолжить диалог.
    for (int i = 0; i < 30; i++) {
      final context = navigatorKey.currentContext;
      if (context != null && context.mounted) {
        showAiGuideChat(context);
        return;
      }
      await Future.delayed(const Duration(milliseconds: 200));
    }
    return;
  }
  if (payload.startsWith('alarm:')) {
    final id = payload.substring('alarm:'.length);
    final svc = AlarmService();
    await svc.load();
    final alarm = svc.getById(id);
    final taskType = alarm?.taskType ?? WakeUpTask.math;
    final soundName = alarm?.soundName ?? 'Default';
    final customSoundPath = alarm?.customSoundPath;
    for (int i = 0; i < 30; i++) {
      final context = navigatorKey.currentContext;
      if (context != null && context.mounted) {
        // Если WakeTaskScreen уже показан — не открываем повторно.
        // Флаг сбрасывается вручную через 500мс после pop,
        // чтобы Android не переотправил intent.
        if (_wakeScreenShowing) return;
        _wakeScreenShowing = true;
        Navigator.of(context, rootNavigator: true)
            .push<void>(
              // Плавный fade+подъём вместо стандартного MaterialPageRoute:
              // срабатывающий будильник появляется мягко, без резкого скачка.
              fadeRoute(
                WakeTaskScreen(
                  taskType: taskType,
                  isTest: false,
                  soundName: soundName,
                  customSoundPath: customSoundPath,
                ),
              ),
            )
            .then((_) {
              Future.delayed(const Duration(milliseconds: 500), () {
                _wakeScreenShowing = false;
              });
            });
        return;
      }
      await Future.delayed(const Duration(milliseconds: 200));
    }
  }
}

Future<void> _rescheduleRealityChecks() async {
  final rcSvc = RealityCheckService();
  await rcSvc.load();
  if (rcSvc.checks.isEmpty) return;
  if (rcSvc.notificationsDoneForToday) {
    await notificationService.cancelAllRealityChecks();
    return;
  }
  final lang = await SettingsService.loadLanguageCode();
  final title = switch (lang) {
    'ru' => 'Проверка реальности',
    'fr' => 'Test de réalité',
    _ => 'Reality Check',
  };
  try {
    await notificationService.scheduleRealityChecks(
      rcSvc.todaySchedule,
      rcSvc.checks.map((c) => c.question).toList(),
      title: title,
      cancelExisting: true,
    );
  } catch (_) {}
}

/// Перепланировка на старте: будильники/проверки + ежедневные отчёты Ады
/// (утро 08:00, вечер 21:00) со свежим содержанием.
/// Версия приложения, на которой уже спрашивали системное разрешение на
/// уведомления: диалог показывается один раз на выпуск, а не каждый запуск.
const String _notifAskVersionKey = 'notif_permission_asked_version';

Future<void> _rescheduleAllOnStart() async {
  // После переустановки APK prefs живут (auto-backup), а ОС-разрешение на
  // уведомления — нет: _enabled сбрасывается в false и scheduleAlarm МОЛЧА
  // возвращает false — будильник «не сработал», хотя был сохранён.
  // Восстанавливаем по НАМЕРЕНИЮ пользователя (pref), а не по Ada-трекингу.
  final wantNotifs = globalPrefs.getBool('notifications_enabled') ?? true;
  if (wantNotifs && !notificationService.enabled) {
    // Намерение пользователя («уведомления включены») есть, а ОС-разрешения
    // нет — типично после переустановки APK: prefs приезжают из auto-backup,
    // а POST_NOTIFICATIONS система сбрасывает. Раньше здесь включали флаг
    // вслепую, приложение считало уведомления рабочими, и они молча не
    // приходили. Теперь спрашиваем систему — один раз на версию приложения,
    // чтобы диалог не всплывал при каждом запуске.
    var osGranted = false;
    try {
      osGranted = await notificationService.areNotificationsEnabled();
    } catch (_) {
      osGranted = true;
    }
    if (!osGranted) {
      final version = globalPrefs.getString(kAppVersionNameKey) ?? '';
      final askedFor = globalPrefs.getString(_notifAskVersionKey);
      if (version.isNotEmpty && askedFor != version) {
        await globalPrefs.setString(_notifAskVersionKey, version);
        try {
          osGranted = await notificationService.ensureNotificationPermission();
        } catch (_) {}
      }
    }
    try {
      // Флаг включаем только при реально выданном разрешении: иначе экран
      // настроек честно покажет «разрешение не выдано» и кнопку «Выдать».
      if (osGranted) {
        await notificationService.setEnabled(true, requestPermission: false);
      }
    } catch (_) {}
  }
  await rescheduleAllNotifications();
  debugPrint(
    '[ada-tracking] wantNotifs=$wantNotifs enabled=${notificationService.enabled}',
  );
  // Ада-трекинг больше НЕ зависит от уведомлений: Ада пишет утренний
  // и вечерний отчёты прямо в ЧАТ. Если время уже наступило (08:00/21:00),
  // догоняем сразу при старте — сообщение появляется в истории чата.
  if (await SettingsService.loadAiTracking()) {
    try {
      final lang = await SettingsService.loadLanguageCode();
      debugPrint('[ada-tracking] chat catch-up lang=$lang');
      await AiGuideService.maybeDeliverAdaReports(lang);
    } catch (e) {
      debugPrint('[ada-tracking] catch-up error: $e');
    }
  }
  // Пуши Ада-трекинга: в 08:00 и 21:00 приходят РЕАЛЬНЫЕ ответы Ады
  // (утренний план и вечерний разбор), сгенерированные при последнем
  // старте/возврате из фона. Не блокирует запуск (фоновый unawaited).
  unawaited(_scheduleAdaTrackingNotifs());
}

/// Планирует утренний (08:00) и вечерний (21:00) пуши Ада-трекинга с
/// живым текстом отчётов. Если трекинг выключен — снимает оба.
Future<void> _scheduleAdaTrackingNotifs() async {
  try {
    final tracking = await SettingsService.loadAiTracking();
    if (!tracking) {
      await notificationService.cancelReminder(90);
      await notificationService.cancelReminder(91);
      return;
    }
    final lang = await SettingsService.loadLanguageCode();
    final morningTitle = switch (lang) {
      'ru' => 'Ада ☀️ Доброе утро!',
      'fr' => 'Ada ☀️ Bonjour !',
      _ => 'Ada ☀️ Good morning!',
    };
    final eveningTitle = switch (lang) {
      'ru' => 'Ада 🌙 Вечерний разбор',
      'fr' => 'Ada 🌙 Bilan du soir',
      _ => 'Ada 🌙 Evening review',
    };
    final morning = await AiGuideService.morningReportText(lang);
    final evening = await AiGuideService.eveningReportText(lang);
    await notificationService.scheduleDailyReminder(
      90,
      8,
      0,
      morningTitle,
      morning,
      payload: 'ada_morning',
    );
    await notificationService.scheduleDailyReminder(
      91,
      21,
      0,
      eveningTitle,
      evening,
      payload: 'ada_evening',
    );
    debugPrint('[ada-tracking] daily pushes scheduled');
  } catch (e) {
    debugPrint('[ada-tracking] push scheduling error: $e');
  }
}

Future<void> rescheduleAllNotifications() async {
  final alarmSvc = AlarmService();
  await alarmSvc.load();
  // СНАЧАЛА гасим одноразовые будильники, которые уже прозвенели: иначе
  // цикл ниже взведёт их заново на ближайшее будущее время, и «один раз»
  // превратится в «звонит каждый день».
  try {
    await alarmSvc.disarmFiredOneShots();
  } catch (_) {}
  var armed = 0;
  var failed = 0;
  for (final a in alarmSvc.alarms) {
    if (a.enabled) {
      try {
        if (await notificationService.scheduleAlarm(a)) {
          armed++;
        } else {
          failed++;
        }
      } catch (_) {
        failed++;
      }
    } else {
      // НЕ гасим здесь ничего. Выключение будильника (тумблер, свайп,
      // удаление) снимает срабатывание само — а этот цикл заставал
      // одноразовый будильник, который ЗВЕНИТ прямо сейчас: `disarmFiredOneShots`
      // выше уже выключил его, и `cancelAlarm` глушил звонок и уведомление
      // ровно в момент, когда открывался экран («при открытии звук пропадает»).
    }
  }
  // Итоговая проверка: что по мнению САМОЙ системы сейчас взведено. Если
  // строк SCHEDULE/DART ARM в журнале полно, а здесь next=none — будильники
  // стёрла система (агрессивная очистка MIUI/HyperOS), а не приложение.
  try {
    final next = await AlarmScheduler.nextAlarmTime();
    await AlarmBlackBox.log(
      'DART RESUME alarms=${alarmSvc.alarms.length} armed=$armed failed=$failed '
      'next=${next > 0 ? DateTime.fromMillisecondsSinceEpoch(next) : "none"}',
    );
  } catch (_) {}
  // Напоминания привычек «Вспомнить всё» — перепланируем, чтобы система
  // не потеряла их после перезагрузки/нескольких дней в фоне.
  try {
    await HabitService().rescheduleAllReminders();
  } catch (_) {}
  await _rescheduleRealityChecks();
}

/// Одноразовая чистка: удаляет дефолтные «демо»-записи из старых билдов
/// (id фиксированы — пользователь такие через UI создать не может).
Future<void> _removeLegacyDemoData() async {
  const taskIds = {'t1', 't2', 't3', 't4'};
  const alarmIds = {'a1', 'a2', 'a3'};
  const habitIds = {'h1', 'h2', 'h3'};
  try {
    final tasks = TaskService();
    for (final id in taskIds) {
      if (tasks.tasks.any((t) => t.id == id)) await tasks.remove(id);
    }
    final alarms = AlarmService();
    for (final id in alarmIds) {
      if (alarms.alarms.any((a) => a.id == id)) await alarms.remove(id);
    }
    final habits = HabitService();
    for (final id in habitIds) {
      if (habits.habits.any((h) => h.id == id)) await habits.remove(id);
    }
  } catch (_) {}
}

/// Предзагружает логотип в кэш изображений ДО первого кадра,
/// чтобы сплэш-экран показывал картинку сразу, а не после белой паузы.
Future<void> _precacheLogo() async {
  final provider = const AssetImage('assets/agysha.png');
  final completer = Completer<void>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (_, _) {
      stream.removeListener(listener);
      if (!completer.isCompleted) completer.complete();
    },
    onError: (_, _) {
      stream.removeListener(listener);
      if (!completer.isCompleted) completer.complete();
    },
  );
  stream.addListener(listener);
  // Страховка: не блокируем запуск дольше 3 секунд.
  await completer.future.timeout(const Duration(seconds: 3), onTimeout: () {});
}

/// Точка входа системного оверлея Ады — запускается плагином
/// flutter_overlay_window в ОТДЕЛЬНОМ Flutter-движке поверх других
/// приложений. Живёт, пока пользователь не закроет его кнопкой — даже
/// после выхода из основного приложения.
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  // Инициализируем канал (если Android/iOS)
  if (!kIsWeb) initOverlayChannel();
  // Сигнал от главного приложения: «окно пересоздано — сбросься и
  // покажись». Это единственный надёжный канал между движками: lifecycle
  // при повторном открытии может не долететь, и окошко оставалось бы
  // невидимым (анимация появления не стартовала).
  FlutterOverlayWindow.overlayListener.listen((msg) {
    // Команды живой синхронизации из ГЛАВНОГО чата: аватарка и модель
    // сменяются в мини-окошке МГНОВЕННО (без переоткрытия окна).
    if (msg is Map) {
      final cmd = msg['cmd'];
      if (cmd == 'sync_avatar') {
        final v = msg['variant'];
        if (v is int) syncOverlayAvatarFromHost(v);
        return;
      }
      if (cmd == 'fade_out') {
        // Главное приложение уходит в чат: пузырь должен раствориться, а не
        // пропасть вместе с окном.
        fadeOutOverlayFromHost();
        return;
      }
      if (cmd == 'reset_overlay') {
        resetOverlayFromHost();
        return;
      }
      // Команда главному движку («покажи нормальный чат Ады»): пузырю она
      // не адресована. Без явного выхода она проваливалась в общий сброс
      // ниже, пузырь заново начинал появление — со стороны это и было
      // мигание при каждом тапе.
      if (cmd == kOpenAdaChatCmd) return;
      if (cmd == 'sync_model') {
        final l = msg['label'];
        if (l is String) {
          // ГЛАВНЫЙ движок запоминает модель (общий сервис) и уведомляет
          // открытый чат — лейбл «кто ответил» меняется сразу.
          AiGuideService.recordModelUsed(l);
          syncOverlayModelFromHost(l);
        }
        return;
      }
    }
    // Окно пересоздано — сбросься и покажись.
    resetOverlayFromHost();
  });
  runApp(const AdaOverlayApp());
}

/// Заранее декодированный логотип сплэша — первый кадр рисуется с ним
/// МГНОВЕННО, без «мигания» и подгрузки картинки в рантайме.
ui.Image? preDecodedLogo;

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

void main() async {
  // Засекаем старт: если инициализация затянется, счёт пойдёт в сплэш
  // (см. [AgyshaApp.splashElapsedMs]) и двойного ожидания не будет.
  final bootClock = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  // Ни одна сломанная сборка не должна оставлять ПУСТОЕ белое окно:
  // в release ошибка в build рисует пустоту, и приложение выглядит как
  // «запустилось и зависло». Свой обработчик показывает короткое понятное
  // сообщение вместо этой пустоты.
  ErrorWidget.builder = (details) {
    if (kReleaseMode) return const BootErrorView();
    return ErrorWidget(details.exception);
  };
  // Необработанные асинхронные ошибки логируем, но НЕ роняем главный
  // изолят: падение изолята тоже читается как вечный белый экран.
  // Первопричина сбоя видна только здесь: после `true` приложение живёт
  // дальше, и без записи в журнал от неё не остаётся следа.
  FlutterError.onError = (details) {
    ErrorLog.record(
      details.exception,
      details.stack,
      context: details.context?.toString(),
    );
    FlutterError.presentError(details);
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught async error: $error\n$stack');
    ErrorLog.record(
      error,
      stack,
      context: 'необработанная async-ошибка',
      critical: true,
    );
    return true;
  };
  // Фоновый аудиоплагин и стартовое состояние не зависят друг от друга —
  // раньше они шли ЦЕПОЧКОЙ (init аудио → затем prefs, ключ, плагин
  // уведомлений, часовой пояс), и на Android их сумма платилась до первого
  // кадра: окно Android (аватарка Realme/белый экран) висело секундами.
  // Теперь аудио тоже уходит в простой: регистрация медиасервиса не нужна
  // ни одному пикселю первого экрана, а музыка запускается только из профиля.
  _inIdle(const Duration(milliseconds: 900), _initBackgroundAudio);
  // «Шумоподавление»: слушаем наушники, но только когда первый экран уже
  // нарисован — иначе подписка на аудиоустройства ест кадр у входа.
  _inIdle(const Duration(milliseconds: 1400), NoiseMaskService.instance.init);
  // Диспетчер фоновых задач регистрируем до первого кадра: если Android
  // поднял процесс ради проверки обновления, WorkManager ждёт именно его.
  unawaited(initializeBackgroundUpdates());
  try {
    await _startApp(bootClock);
  } catch (error, stack) {
    // Последний берег: любой синхронный сбой старта раньше `runApp` оставил
    // бы человека на фоне заставки навсегда. Поднимаем приложение с
    // умолчаниями — данные догрузятся сами.
    ErrorLog.record(error, stack, context: 'запуск приложения', critical: true);
    if (!_startupReachedApp) {
      var hasPin = true;
      try {
        hasPin = PinService.hasPinKnown ?? true;
      } catch (_) {}
      _startupReachedApp = true;
      runApp(AgyshaApp(initialLocked: hasPin));
    }
  }
  unawaited(_wireBubbleLaunch());
}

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

/// Тап по пузырю Ады должен вернуть обычный чат — и когда приложение уже
/// в памяти, и когда его поднимают с нуля.
///
/// Тёплый путь приходит сообщением по каналу, холодный — меткой, которую
/// MainActivity держит до первого запроса. Оба ведут в один и тот же
/// [_openAdaFromBubble], поэтому вторая точка входа ничего не дублирует.
Future<void> _wireBubbleLaunch() async {
  if (kIsWeb) return;
  listenOpenAdaChat(() => _openAdaFromBubble());
  // Метка, которую сервис окна записал в настройки: страховка на случай,
  // когда прошивка (Realme, ColorOS) не даёт сервису поднять задачу.
  _bubbleResumeListener ??= AppLifecycleListener(
    onResume: () => unawaited(_openAdaIfPending()),
  );
  // Холодный старт именно тапом по пузырю открывает чат один раз; обычный
  // запуск молча гасит остаточную метку (см. `shouldOpenAdaChatOnLaunch`).
  if (await shouldOpenAdaChatOnLaunch()) _openAdaFromBubble();
}

/// Подписка на возврат в приложение: держим ссылку, иначе сборщик мусора
/// снимет слушатель и метка из пузыря не сработает.
AppLifecycleListener? _bubbleResumeListener;

Future<void> _openAdaIfPending() async {
  if (await consumePendingOpenAdaChat()) _openAdaFromBubble();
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

/// Открыть обычный чат Ады по тапу на пузырь. Приложение только что
/// вернулось из фона: навигатор может быть ещё не готов, поэтому ждём
/// контекст несколько кадров вместо одного «слепого» вызова.
void _openAdaFromBubble({bool force = false}) {
  // Сплэш и первый Home-кадр — не время для листа Ады: на холодном старте
  // ярлык/плитка поднимают приложение, но чат успевал открыться ПОД
  // заставкой и бесследно исчезал. Запоминаем просьбу и выполним её, когда
  // Home действительно на экране.
  // PIN — не повод ждать: ярлык, плитка и пузырь — это ЯВНАЯ просьба
  // открыть Аду. Окно приложения для этого уже висит над ключгейрдом
  // (см. applyAdaWindowFlags в MainActivity), а PIN рисуется либо `home`,
  // либо маршрутом поверх Home — лист чата ложится сверху в обоих случаях.
  // Обычный запуск сюда не попадает: метка одноразовая и гасится в
  // `shouldOpenAdaChatOnLaunch`, поэтому «Ада сама на пинкоде» не вернётся.
  final overLock = aiLockScreenVisible.value;
  if (!force && !overLock && !_homeReady) {
    _pendingAdaOpen = true;
    return;
  }
  // Один тап приходит в приложение по трём каналам: native-обработчик
  // пузыря, метка в prefs на resume и команда из живого оверлея. Раньше
  // они открывали чат по очереди — лист чата пересоздавался, и со стороны
  // это читалось как мигание при каждом тапе. 1.2 с — заведомо больше
  // самой долгой доставки, но меньше паузы между двумя осознанными тапами.
  // [force] нужен отложенному входу после Home: просьба уже «согласована»
  // (ярлык/плитка/пузырь), и кулдаун 1.2 с не должен её съесть.
  final now = DateTime.now();
  if (!force &&
      _lastBubbleOpenAt != null &&
      now.difference(_lastBubbleOpenAt!) < const Duration(milliseconds: 1200)) {
    return;
  }
  _lastBubbleOpenAt = now;
  var attempts = 0;
  void attempt() {
    final ctx = navigatorKey.currentContext;
    if (ctx != null) {
      unawaited(showAiGuideChat(ctx));
      return;
    }
    // Холодный старт на слабом телефоне идёт секундами: ждём навигатор
    // ~10 с, иначе тап по пузырю молча теряется, и кажется, что он не
    // работает вовсе.
    if (++attempts < 70) {
      Future.delayed(const Duration(milliseconds: 150), attempt);
    }
  }

  // Чат открываем СРАЗУ и независимо от судьбы окна пузыря. Раньше вызов
  // стоял в хвосте цепочки «растворить пузырь → подождать 220 мс →
  // закрыть окно → подождать 120 мс»: если окно не закрывалось (сервис
  // уже убит системой, плагин ответил ошибкой), чат не открывался вовсе —
  // ровно то «нажим на пузырь и ничего не происходит».
  attempt();
  // А пузырь параллельно плавно растворяется: резкое исчезновение в
  // момент подъёма приложения читалось как мигание. Пауза = reverse пузыря
  // (320 мс) плюс запас на доставку команды между движками: окно закрывается
  // уже полностью погасшим, а не обрывается на последних кадрах фейда.
  unawaited(() async {
    try {
      await syncOverlayState({'cmd': 'fade_out'});
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 360));
    try {
      await closeAdaOverlay();
    } catch (_) {}
  }());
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
            child: ClipRRect(
              borderRadius: BorderRadius.circular(19),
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
    // runApp пересоздал бы дерево на глазах у человека — досылаем настройки
    // в живое дерево и выходим.
    _currentAppState?._applyLateStartup(ready);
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
  // Логотип прогреваем НЕ блокируя старт: сплэш анимируется 1.8с,
  // картинка успеет загрузиться к первому кадру. Так окно Android
  // (теперь фирменного цвета) не висит лишние секунды перед runApp.
  _precacheLogo();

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

/// Слушает сигналы нативной стороны, пока приложение живо: новый payload
/// будильника при `onNewIntent` (тап по уведомлению, когда приложение уже
/// запущено) и `onBootCompleted` (перезагрузка телефона/обновление APK).
///
/// Регистрируется при монтировании [AgyshaAppState] — раньше это стояло в
/// [_startApp] ПОСЛЕ `runApp` и молча не срабатывало: канал был `late final`
/// и первый же `setMethodCallHandler` падал с LateInitializationError, из-за
/// чего тап по уведомлению не открывал экран задачи. Каналы теперь создаются
/// сразу (см. [_alarmPayloadChannel]), а обработчик ставится на монтировании.
void _listenForAlarmPayloads() {
  if (kIsWeb) return;
  _alarmPayloadChannel.setMethodCallHandler((call) async {
    if (call.method == 'onNewAlarmPayload') {
      // Если WakeTaskScreen уже виден — игнорируем повторный payload
      // (пользователь тапнул по уведомлению, пока будильник уже звонит).
      if (_wakeScreenShowing) return;
      final payload = call.arguments as String?;
      if (payload != null && payload.isNotEmpty) {
        await _handleNotificationTap(payload);
      }
    } else if (call.method == 'onNewNotificationAction') {
      // Кнопка баннера обновления в живом приложении: MainActivity передаёт
      // payload И actionId, иначе «Обновить» открывал бы приложение, но не
      // начинал загрузку.
      final args = call.arguments;
      if (args is Map) {
        await _handleNotificationTap(
          args['payload'] as String?,
          args['actionId'] as String?,
        );
      }
    } else if (call.method == 'onBootCompleted') {
      // Телефон перезагрузился (или приложение обновилось) — система
      // стёрла ВСЕ одноразовые setAlarmClock. Перепланируем будильники
      // и проверки реальности, иначе они молча пропадут до ручного
      // открытия приложения.
      await rescheduleAllNotifications();
    }
  });

  // Канал жизненного цикла от нативной стороны. Раньше по нему приходили
  // userLeaveHint/windowFocus для PIN-размытия в «недавных» — размытие
  // удалено, нативные вызовы больше не нужны. Обработчик оставлен, чтобы
  // invoke не падал в MissingPluginException.
  lifecycleChannel.setMethodCallHandler((call) async {});
}

/// Поведение скролла для всего приложения: iOS-стиль «баунса»/натяжения
/// на краях (как у горизонтального PageView главного экрана) вместо
/// Android-глоу. Работает для всех вертикальных списков.
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    // ВАЖНО: БЕЗ AlwaysScrollableScrollPhysics. Диалог тайм-пикера обёрнут
    // в SingleChildScrollView, и с AlwaysScrollable он перехватывает
    // вертикальные драги у стрелки часов (зажатие не меняет время).
    // Обычный BouncingScrollPhysics даёт натяжение на краях всем спискам
    // с переполнением, но не крадёт жесты у дочерних pan-виджетов.
    return const BouncingScrollPhysics();
  }

  // Без светящейся «волны» на краях: на Android она подсвечивала и
  // подтягивала весь экран, из-за чего скролл читался как рывок.
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

class AgyshaApp extends StatefulWidget {
  final bool initialLocked;
  final String initialTheme;
  final String initialLanguageCode;
  final String initialFontFamily;

  /// Вид «IT-шника»: палитра, шрифт и обои живут в тех же настройках, что и
  /// тема, и читаются на старте — иначе после перезапуска тема встретила бы
  /// человека исходным фосфором и сброшенными обоями.
  final String initialItshnikVariant;
  final String initialItshnikFont;
  final String? initialItshnikWallpaper;
  final bool initialItshnikWallpaperIsVideo;

  /// Варианты оформления и свои обои «Резидента» и «Cyber psychos»:
  /// у каждого стиля свои, в том числе своя подгонка обоев.
  final String initialResidentVariant;
  final String initialCyberVariant;
  final StyleWallpaperChoice? initialResidentWallpaper;
  final StyleWallpaperChoice? initialCyberWallpaper;

  /// «Вернуть новогоднюю тему» уже включено в «Уголке разработчика».
  final bool initialNewYearUnlocked;

  /// Не-null, если приложение открыто срабатыванием будильника (холодный
  /// старт по full-screen intent или по тапу на уведомление).
  final String? alarmBootPayload;

  const AgyshaApp({
    super.key,
    this.initialLocked = false,
    this.initialTheme = 'light',
    this.initialLanguageCode = 'system',
    this.initialFontFamily = 'ordinary',
    this.initialItshnikVariant = 'phosphor',
    this.initialItshnikFont = 'pixel',
    this.initialItshnikWallpaper,
    this.initialItshnikWallpaperIsVideo = false,
    this.initialResidentVariant = 'standard',
    this.initialCyberVariant = 'standard',
    this.initialResidentWallpaper,
    this.initialCyberWallpaper,
    this.initialNewYearUnlocked = false,
    this.alarmBootPayload,
  });

  @override
  State<AgyshaApp> createState() => AgyshaAppState();

  static AgyshaAppState of(BuildContext context) {
    return context.findAncestorStateOfType<AgyshaAppState>()!;
  }
}

class AgyshaAppState extends State<AgyshaApp>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late String _themeKey;
  late String _languageCode;
  late String _fontFamily;
  late ItshnikVariant _itshnikVariant;
  late ItshnikFont _itshnikFont;
  String? _itshnikWallpaper;
  bool _itshnikWallpaperIsVideo = false;
  late String _residentVariant;
  late String _cyberVariant;
  StyleWallpaperChoice? _residentWallpaper;
  StyleWallpaperChoice? _cyberWallpaper;
  bool _newYearUnlocked = false;

  /// Одноразовый таймер на срок новогодней темы: приложение может быть
  /// открыто дольше, чем идёт 31 января, и тема обязана погаснуть сама.
  Timer? _newYearDeadlineTimer;
  Key _appKey = UniqueKey();
  bool _locked = false;

  /// Переход на Home уже запланирован (ждём [_dataReady]): не пушим дважды,
  /// если [_goHome] вызван и сплэшем, и решением будильника.
  bool _homeScheduled = false;

  /// Поколение запланированного выхода на Home. Страховочный таймер и
  /// повторный [_goHome] повышают его, чтобы отложенный `whenComplete`
  /// не запушил Home второй раз поверх уже показанного.
  int _homeToken = 0;

  /// Home уже стоит на экране. По нему страховочный [_bootWatchdog] решает,
  /// надо ли досрочно выводить человека с заставки.
  bool _homePushed = false;

  /// Таймер повторного перехода на Home, пока навигатор не поднимется.
  /// Не зависит от кадров (в отличие от post-frame): окно может быть ещё
  /// не показано, а Home обязан встать, как только навигатор появится.
  Timer? _homeRetryTimer;

  /// Повтор стартового маршрута (PIN/сплэш), пока навигатор не поднимется.
  /// Без него `_goSplash`/`_goLock`, вызванные в момент пересборки
  /// `MaterialApp` (смена ключа в `refreshApp`), молча ничего не пушили:
  /// новый навигатор оставался пустым, и человек видел пустой экран.
  Timer? _bootRouteRetry;

  /// Маршрут PIN уже стоит на экране (или им является `home` при холодном
  /// старте). По нему сторож старта понимает, что «заперто» — это не
  /// «пусто»: повторно пушить замок не нужно.
  bool _lockPushed = false;

  /// Последняя страховка старта: если через 6 секунд Home так и не встал,
  /// а PIN не запрашивается и будильник не звонит — показываем Home.
  /// Без неё любой потерянный сигнал от сплэша оставлял заставку навсегда.
  Timer? _bootWatchdog;

  /// Приложение ушло в фон (экран погас / свёрнуто) — при возврате нужно
  /// снова спросить PIN. Не ставим, если уходили в системный диалог/настройки
  /// ([systemUiActive]) или на экране будильника ([_wakeScreenShowing]):
  /// будильник специально обходит блокировку, а возврат из настроек не должен
  /// запирать приложение.
  bool _relockPending = false;

  /// Был ли уже хотя бы один `resumed` у этого движка. Первый — свежий
  /// запуск: дерево только построено, и метка `task_closed` (если осталась)
  /// не повод пересобирать его через `refreshApp`.
  bool _resumedOnce = false;

  /// Момент ухода в фон. Пока с него прошло меньше [kRelockGrace], возврат
  /// в приложение НЕ требует PIN: короткий взгляд в уведомления/на часы не
  /// должен выкидывать на замок. Раньше запирало мгновенно на любом уходе.
  DateTime? _backgroundedAt;

  /// Когда последний раз перепланировали уведомления на возврате из фона.
  /// Полный обход будильников/напоминаний/проверок — это десятки platform-
  /// каналов на каждый канал, и на слабом телефоне он приходился ровно на
  /// первый видимый кадр после возврата: экран «мигал» и дёргался. Частые
  /// возвраты (свернул/развернул, посмотрел уведомление) в пределах
  /// [kResumeRescheduleGrace] больше не перепланируют — порядок взведённых
  /// будильников за пару минут не меняется.
  DateTime? _lastResumeReschedule;

  static const Duration kResumeRescheduleGrace = Duration(seconds: 45);

  /// Сколько можно не вводить PIN после ухода в фон. Три минуты — компромисс:
  /// быстрый возврат не раздражает, а забытый на столе телефон сам запирается.
  static const Duration kRelockGrace = Duration(minutes: 3);

  /// Системная палитра от `dynamic_color` приходит в типе SDK-овского
  /// Material, а приложение живёт на `material_ui` — присвоить её напрямую
  /// нельзя (разные классы `ColorScheme`). Собираем свою схему из палитры
  /// обоев, перенося ВСЕ роли: primary, tertiary, все тона поверхностей,
  /// outline. Раньше переносился только основной цвет, и «Системная» почти
  /// не отличалась от обычной сид-темы.
  static ColorScheme? _adaptDynamicScheme(dynamic scheme) {
    if (scheme == null) return null;
    final Color primary = scheme.primary as Color;
    final Brightness brightness = scheme.brightness as Brightness;
    final base = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
    );
    return base.copyWith(
      primary: primary,
      onPrimary: scheme.onPrimary as Color,
      primaryContainer: scheme.primaryContainer as Color,
      onPrimaryContainer: scheme.onPrimaryContainer as Color,
      secondary: scheme.secondary as Color,
      onSecondary: scheme.onSecondary as Color,
      secondaryContainer: scheme.secondaryContainer as Color,
      onSecondaryContainer: scheme.onSecondaryContainer as Color,
      tertiary: scheme.tertiary as Color,
      onTertiary: scheme.onTertiary as Color,
      tertiaryContainer: scheme.tertiaryContainer as Color,
      onTertiaryContainer: scheme.onTertiaryContainer as Color,
      error: scheme.error as Color,
      onError: scheme.onError as Color,
      errorContainer: scheme.errorContainer as Color,
      onErrorContainer: scheme.onErrorContainer as Color,
      surface: scheme.surface as Color,
      onSurface: scheme.onSurface as Color,
      surfaceDim: scheme.surfaceDim as Color,
      surfaceBright: scheme.surfaceBright as Color,
      surfaceContainerLowest: scheme.surfaceContainerLowest as Color,
      surfaceContainerLow: scheme.surfaceContainerLow as Color,
      surfaceContainer: scheme.surfaceContainer as Color,
      surfaceContainerHigh: scheme.surfaceContainerHigh as Color,
      surfaceContainerHighest: scheme.surfaceContainerHighest as Color,
      onSurfaceVariant: scheme.onSurfaceVariant as Color,
      outline: scheme.outline as Color,
      outlineVariant: scheme.outlineVariant as Color,
      shadow: scheme.shadow as Color,
      scrim: scheme.scrim as Color,
      inverseSurface: scheme.inverseSurface as Color,
      onInverseSurface: scheme.onInverseSurface as Color,
      inversePrimary: scheme.inversePrimary as Color,
      surfaceTint: scheme.surfaceTint as Color,
    );
  }

  /// Подпись последнего применённого системного UI-стиля (яркость +
  /// цвет статуса-бара). Платформ-вызов `setSystemUIOverlayStyle` дёшев,
  /// но в первые кадры после сплэша лишних platform-каналов — как раз
  /// те «подтормозы», которые видит пользователь. Шлём только когда
  /// параметры реально изменились (смена темы/языка), а не на каждый
  /// ребилд дерева.
  String? _lastSysUiSig;
  final GlobalKey<DynamicColorBuilderState> _dynamicColorKey =
      GlobalKey<DynamicColorBuilderState>();
  ColorScheme? _lightDynamic;
  ColorScheme? _darkDynamic;
  Timer? _overlayCheckTimer;

  Timer? _adaTrackTimer;
  ThemeData? _lightThemeCache;
  ThemeData? _darkThemeCache;
  String? _lightThemeCacheKey;
  String? _darkThemeCacheKey;

  static const List<String> _supported = ['en', 'ru', 'fr'];

  ThemeMode get themeMode {
    switch (_themeKey) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'oled':
        return ThemeMode.dark;
      // Светлая Cyberpunk убрана; ключ ещё может лежать в настройках
      // старой версии — ведём его в обычную Cyberpunk (oled).
      case 'cyberpunkLight':
        return ThemeMode.dark;
      case 'grok':
        return ThemeMode.light;
      case 'darkGrok':
        return ThemeMode.dark;
      // «Системная» — ТЁМНЫЙ системный вариант (обои Material You),
      // «Сист. свет.» — светлый. Раньше первая следовала за телефоном, и
      // при светлой системе выбор «Системной» давал светлое приложение, хотя
      // в барабане это отдельная тёмная тема.
      case 'system':
        return ThemeMode.dark;
      case 'systemLight':
        return ThemeMode.light;
      case 'peach':
        // Персик всегда светлый: тёмный вариант убран из барабана.
        return ThemeMode.light;
      case 'rose':
        return ThemeMode.light; // Rose — всегда светлая, воздушная тема
      case 'mutilated':
        // MUTILATED — всегда светлая, кроваво-красная, еле заметные пятна.
        return ThemeMode.light;
      case 'metel':
        // «Метель» — подарок 12-го дня: холодный белый снег, поэтому только
        // светлая.
        return ThemeMode.light;
      case MatrixPalette.key:
        // «Матрица» — зелёный терминал, всегда тёмная.
        return ThemeMode.dark;
      case ItshnikPalette.key:
      case ResidentPalette.key:
      case CyberPalette.key:
        // Эксклюзивные темы («IT-шник», «Резидент», «Cyber psychos») всегда
        // тёмные: их фон и неон рассчитаны на ночь.
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  String get themeKey => _themeKey;

  String get fontFamily => _fontFamily;

  void setFontFamily(String family) {
    final next = family == 'caveat' ? 'caveat' : 'ordinary';
    if (next == _fontFamily) return;
    setState(() => _fontFamily = next);
    SettingsService.saveFontFamily(next);
  }

  /// Current language code.
  /// If 'system', the app will pick the preferred locale from the device
  /// (e.g. Russian if the phone is set to Russian).
  /// It is saved via SettingsService.saveLanguageCode().
  String get languageCode => _languageCode;

  Locale _resolveLocale() {
    // Настройки могли не догрузиться (зависший канал, первый запуск):
    // неизвестный код — это «системный», а не `Locale('')` (та падает
    // ассертом и оставляет белый экран).
    if (_languageCode != 'system' && _supported.contains(_languageCode)) {
      return Locale(_languageCode);
    }
    // Use PlatformDispatcher for web compatibility (Platform.localeName crashes on web)
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final candidates = [dispatcher.locale, ...dispatcher.locales];
    for (final l in candidates) {
      final langCode = l.languageCode;
      if (langCode.startsWith('ru')) return const Locale('ru');
      if (langCode.startsWith('fr')) return const Locale('fr');
      if (_supported.contains(langCode)) return Locale(langCode);
    }
    // Если ничего не подошло — дефолт русский
    return const Locale('ru');
  }

  Locale get locale => _resolveLocale();

  bool get locked => _locked;

  /// Перечитывает палитру обоев. `DynamicColorBuilder` делает это только в
  /// `initState`, а при переиспользовании движка (смахивание задачи, возврат
  /// из фона) дерево не пересоздаётся — цвет оставался от прошлых обоев.
  /// Нативный сброс кэша нужен потому, что `Resources` держит `ColorStateList`
  /// процесса, и без него даже повторное чтение отдаёт старую палитру.
  Future<void> _refreshDynamicColor() async {
    if (kIsWeb) return;
    if (_themeKey != 'system' && _themeKey != 'systemLight') return;
    await DynamicColorService.invalidateCache();
    final state = _dynamicColorKey.currentState;
    if (state == null) return;
    await state.initPlatformState();
  }

  void setThemeMode(String key) {
    // Барабан на каждой доводке зовёт onCommit, даже если тема та же.
    // Без этого guard'а лишний setState перезапускал AnimatedTheme, и при
    // смене cyberpunk → системная значок успевал мигнуть старой палитрой.
    if (key == _themeKey) return;
    // «Новый год» после срока включается только через «Уголок разработчика»:
    // кнопка не должна вернуть недоступную тему.
    if (key == NewYearThemeKeys.theme && !newYearThemeAvailable) return;
    setState(() => _themeKey = key);
    SettingsService.activeTheme = key;
    SettingsService.saveThemeMode(key);
    // Переключились на системную — палитра могла устареть, пока стояла
    // фиксированная тема. Перечитываем сразу, не дожидаясь возврата из фона.
    if (key == 'system' || key == 'systemLight') {
      unawaited(_refreshDynamicColor());
    }
    // Тема перетекает сама — MaterialApp анимирует ThemeData (AnimatedTheme),
    // без своих затемнений и вспышек.
  }

  ItshnikVariant get itshnikVariant => _itshnikVariant;

  ItshnikFont get itshnikFont => _itshnikFont;

  /// Путь к своим обоям «IT-шника» (уже скопированным в папку приложения)
  /// либо null — тогда фон рисуется процедурно.
  String? get itshnikWallpaper => _itshnikWallpaper;

  bool get itshnikWallpaperIsVideo => _itshnikWallpaperIsVideo;

  void setItshnikVariant(ItshnikVariant variant) {
    if (variant == _itshnikVariant) return;
    setState(() => _itshnikVariant = variant);
    SettingsService.saveItshnikVariant(variant.key);
  }

  void setItshnikFont(ItshnikFont font) {
    if (font == _itshnikFont) return;
    setState(() => _itshnikFont = font);
    SettingsService.saveItshnikFont(font.key);
  }

  /// Вызывается кнопками обоев: файл уже лежит в папке приложения.
  void setItshnikWallpaper(String? path, {bool isVideo = false}) {
    if (path == _itshnikWallpaper && isVideo == _itshnikWallpaperIsVideo) {
      return;
    }
    setState(() {
      _itshnikWallpaper = path;
      _itshnikWallpaperIsVideo = path != null && isVideo;
    });
    SettingsService.saveItshnikWallpaper(path, isVideo: isVideo);
  }

  // ── «Резидент» и «Cyber psychos»: вариант, обои, видеообои ────────
  String get residentVariant => _residentVariant;
  String get cyberVariant => _cyberVariant;
  StyleWallpaperChoice? get residentWallpaper => _residentWallpaper;
  StyleWallpaperChoice? get cyberWallpaper => _cyberWallpaper;

  /// Вариант и обои стиля по его ключу — чтобы панель настроек и фон
  /// работали одним кодом для обоих стилей.
  String styleVariant(String styleKey) => styleKey == ResidentPalette.key
      ? _residentVariant
      : styleKey == CyberPalette.key
      ? _cyberVariant
      : 'standard';

  StyleWallpaperChoice? styleWallpaper(String styleKey) =>
      styleKey == ResidentPalette.key
      ? _residentWallpaper
      : styleKey == CyberPalette.key
      ? _cyberWallpaper
      : null;

  void setStyleVariant(String styleKey, String variant) {
    final value = variant == 'v1' || variant == 'v2' ? variant : 'standard';
    if (styleKey == ResidentPalette.key) {
      if (value == _residentVariant) return;
      setState(() => _residentVariant = value);
    } else if (styleKey == CyberPalette.key) {
      if (value == _cyberVariant) return;
      setState(() => _cyberVariant = value);
    } else {
      return;
    }
    SettingsService.saveStyleVariant(styleKey, value);
  }

  /// `null` — вернуть процедурный фон стиля.
  void setStyleWallpaper(String styleKey, StyleWallpaperChoice? choice) {
    if (styleKey == ResidentPalette.key) {
      if (choice == _residentWallpaper) return;
      setState(() => _residentWallpaper = choice);
    } else if (styleKey == CyberPalette.key) {
      if (choice == _cyberWallpaper) return;
      setState(() => _cyberWallpaper = choice);
    } else {
      return;
    }
    SettingsService.saveStyleWallpaper(styleKey, choice);
  }

  // ── Новогодняя тема ───────────────────────────────────────────────
  bool get newYearThemeUnlocked => _newYearUnlocked;

  /// Плитка «Новый год» видна, если срок не истёк или человек вернул тему
  /// сам из «Уголка разработчика».
  bool get newYearThemeAvailable =>
      SettingsService.isNewYearThemeAvailable(unlocked: _newYearUnlocked);

  void setNewYearThemeUnlocked(bool value) {
    if (value == _newYearUnlocked) return;
    setState(() => _newYearUnlocked = value);
    SettingsService.saveNewYearThemeUnlocked(value);
    // Выключили доступ, а тема стоит — сразу возвращаемся в прежнюю.
    if (!value &&
        !newYearThemeAvailable &&
        _themeKey == NewYearThemeKeys.theme) {
      _revertFromNewYearTheme();
    }
  }

  /// Истёк срок и тема больше не доступна: уходим в прежнюю тему и
  /// запоминаем это, чтобы она не вернулась сама после срока.
  Future<void> _revertFromNewYearTheme() async {
    final previous = await SettingsService.loadThemeBeforeExclusive(
      NewYearThemeKeys.theme,
    );
    if (!mounted) return;
    if (!newYearThemeAvailable && _themeKey == NewYearThemeKeys.theme) {
      setThemeMode(previous);
    }
  }

  void setLanguageCode(String code) {
    if (code == _languageCode) return;
    // Язык просто плавно меняется: все тексты обновляются на месте,
    // без переходов, размытий и вспышек.
    setState(() => _languageCode = code);
    SettingsService.saveLanguageCode(code);
  }

  /// Будильник отзвонил и задача решена — уводим на обычный старт.
  ///
  /// PIN показываем принудительно: запуск по будильнику обходит экран
  /// блокировки приложения (иначе звонящий будильник оказался бы заперт),
  /// поэтому после решения задачи возвращаем привычную защиту.
  void _afterAlarmSolved() {
    _wakeScreenShowing = false;
    _alarmBootPayload = null;
    if (PinService.hasPinKnown ?? true) {
      _goLock();
    } else {
      _goHome();
    }
  }

  /// [dataReady] — сплэш уже дождался данных сам (см. `SplashScreen.ready`)
  /// и держал логотип на экране. Второй раз ждать нельзя: иначе после
  /// погасшего сплэша человек снова видел бы пустой фон.
  void _goHome({bool dataReady = false}) {
    // Экран будильника живёт поверх — перестраивать навигацию под ним
    // нельзя: pushAndRemoveUntil стёр бы его вместе со всем стеком.
    if (_wakeScreenShowing) return;
    _bootRouteRetry?.cancel();
    _bootRouteRetry = null;
    _locked = false;
    _lockPushed = false;
    aiLockScreenVisible.value = false;
    final nav = navigatorKey.currentState;
    // Навигатор мог ещё не подняться (сплэш позвал onDone в первом же кадре)
    // или быть заменён пересборкой MaterialApp с новым ключом. Раньше здесь
    // было 20 попыток в следующих кадрах и тихий выход — если навигатор не
    // успевал появиться, человек навсегда оставался на пустом фоне. Теперь
    // повторяем, пока он не появится: Home обязан встать.
    if (nav == null || !nav.mounted) {
      _scheduleHomeRetry(dataReady);
      return;
    }
    // Уже на Home (повторный вызов из устаревшего сплэша) — второй раз не
    // пушим, иначе главный экран пересоздаётся на глазах у человека.
    if (_homePushed && identical(nav, navigatorKey.currentState)) return;
    _homeRetryTimer?.cancel();
    // Ждём готовности данных, чтобы Home смонтировался сразу со списками:
    // на слабом железе сплэш заканчивался раньше загрузки, и разделы
    // мелькали пустым состоянием до прихода данных (те самые «флики»).
    // Сплэш уже погасил тяжёлую левитацию, так что ожидание почти незаметно.
    final ready = dataReady ? null : _dataReady;
    if (ready == null) {
      _homeToken++;
      _pushHome(nav, dataReady: dataReady);
      return;
    }
    // Ожидание асинхронное: повторный вызов (сплэш + решение будильника)
    // не должен запушить Home дважды.
    if (_homeScheduled) return;
    _homeScheduled = true;
    final token = ++_homeToken;
    // Ждём данные, но НЕ вечно: девять файлов читаются с диска и
    // расшифровываются. Если чтение зависло (битый Keystore, диск занят
    // индексацией), `whenComplete` не срабатывал никогда — сплэш гас, а
    // главный экран не появлялся: человек снова видел пустой экран, хотя
    // это уже не первый кадр. Теперь через 2.5 с показываем Home с тем, что
    // успело загрузиться; остальное догружается и уведомляет списки.
    unawaited(
      ready
          .timeout(const Duration(milliseconds: 2500), onTimeout: () {})
          .catchError((Object error, StackTrace stack) {
            swallow('startup data', error, stack);
          })
          .whenComplete(() {
            // Страховочный таймер уже вывел Home — не пушим второй раз.
            if (token != _homeToken) return;
            _homeScheduled = false;
            if (!mounted) return;
            final current = navigatorKey.currentState;
            if (current == null || !current.mounted) {
              _scheduleHomeRetry(dataReady);
              return;
            }
            _pushHome(current, dataReady: dataReady);
          }),
    );
  }

  /// Повторяет переход на Home, пока навигатор не поднимется.
  ///
  /// Не привязан к кадрам: если движок не рисует (окно ещё не показано,
  /// экран погас), `addPostFrameCallback` не выполнится, а таймер — да.
  void _scheduleHomeRetry(bool dataReady) {
    if (!mounted) return;
    _homeRetryTimer?.cancel();
    _homeRetryTimer = Timer(const Duration(milliseconds: 80), () {
      if (mounted) _goHome(dataReady: dataReady);
    });
  }

  /// Пушит стартовый маршрут (PIN/сплэш) в ЖИВОЙ навигатор.
  ///
  /// `refreshApp` меняет ключ `MaterialApp`, поэтому `navigatorKey.currentState`
  /// на мгновение указывает на снятый навигатор. Прежний код в этом случае
  /// просто ничего не делал — новый навигатор оставался пустым, и человек
  /// видел пустой экран до перезахода. Теперь ждём навигатор таймером.
  void _pushBootRoute(VoidCallback push) {
    final nav = navigatorKey.currentState;
    if (nav != null && nav.mounted) {
      _bootRouteRetry?.cancel();
      _bootRouteRetry = null;
      push();
      return;
    }
    _bootRouteRetry?.cancel();
    _bootRouteRetry = Timer(const Duration(milliseconds: 60), () {
      if (mounted) _pushBootRoute(push);
    });
  }

  void _pushHome(NavigatorState nav, {bool dataReady = false}) {
    // Навигатор заменён пересборкой, пока мы ждали данные: пушим в
    // актуальный, а не в осиротевший.
    if (!nav.mounted || !identical(nav, navigatorKey.currentState)) {
      _scheduleHomeRetry(dataReady);
      return;
    }
    _bootRouteRetry?.cancel();
    _bootRouteRetry = null;
    _homePushed = true;
    _homeReady = true;
    _lockPushed = false;
    _bootWatchdog?.cancel();
    // Лёгкий кросс-фейд (без slide+scale на весь 4-экранный дом):
    // тяжёлый [slideUpRoute] на большом PageView давал «подтормоз» на
    // первом кадре после сплэша.
    nav.pushAndRemoveUntil(
      homeEntryRoute(const HomeScreen()),
      (route) => false,
    );
    _flushPendingAda();
  }

  /// Выполнить отложенный вход в чат Ады, когда Home уже смонтирован.
  /// Ждём ровно один кадр: `pushAndRemoveUntil` ещё достраивает Home.
  void _flushPendingAda() {
    if (!_pendingAdaOpen) return;
    if (aiLockScreenVisible.value) return;
    _pendingAdaOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || aiLockScreenVisible.value || !_homeReady) {
        _pendingAdaOpen = true;
        return;
      }
      _openAdaFromBubble(force: true);
    });
  }

  void _goSplash() {
    // Home сейчас будет заменён сплэшем; просьба открыть Аду должна
    // дождаться нового Home, а не открыть лист поверх заставки.
    _homeReady = false;
    // Новый сплэш снова должен уметь вывести Home: снимаем отметку «Home уже
    // стоит» и гасим возможный повтор перехода.
    _homePushed = false;
    _lockPushed = false;
    _homeRetryTimer?.cancel();
    _pushBootRoute(() {
      final nav = navigatorKey.currentState;
      if (nav == null || !nav.mounted) return;
      // Тот же [lockRoute], что и у ПИН-экрана: блокировка и разблокировка —
      // одна и та же мягкая проявка в обе стороны. Раньше сюда шёл fadeRoute
      // с другой длительностью, и «обратно» выглядело иначе, чем «в блок» —
      // переход читался как два разных жеста.
      nav.pushAndRemoveUntil(
        lockRoute(
          SplashScreen(
            onDone: () => _goHome(dataReady: true),
            ready: _dataReady,
          ),
          // Подложка нужна и при разблокировке: `pushAndRemoveUntil` уже
          // снёс PIN-маршрут, и чистая проявка сплэша показывала пустой
          // навигатор, пока его прозрачность не дойдёт до 1.
          coverContent: true,
        ),
        (route) => false,
      );
    });
  }

  void _goLock() {
    // PIN-локскрин: плавающее окошко Ады скрываем (нельзя открыть чат
    // в обход блокировки), а в «недавних» Android покажет красиво размытый
    // снимок приложения вместо приватных данных.
    aiLockScreenVisible.value = true;
    _homePushed = false;
    _homeRetryTimer?.cancel();
    setSecureWindow(true);
    ActionLog.record('приложение', 'экран заблокирован PIN');
    // Держим флаг в актуальном состоянии: по нему решается, нужен ли
    // повторный запрос PIN при следующем возврате из фона.
    if (!_locked) setState(() => _locked = true);
    // Ада, открытая ярлыком/плиткой/пузырём, живёт ПОВЕРХ PIN. Если лист
    // был открыт или просьба уже ждала — вернём его после того, как замок
    // встанет (или сразу, если замок уже на экране).
    final reopenAda = aiGuideChatOpen || _pendingAdaOpen;
    _pendingAdaOpen = false;
    // Замок уже на экране (холодный старт `home` или ранее запущенный
    // маршрут) — второй раз не пушим, иначе LockScreen пересоздаётся.
    if (!(_locked && _lockPushed)) {
      _pushBootRoute(() {
        final nav = navigatorKey.currentState;
        if (nav == null || !nav.mounted) return;
        // Плавная симметричная проявка (см. [lockRoute]) вместо выезда снизу:
        // «в блок» и «из блока» — одно движение, без рывка на разблокировке.
        nav.pushAndRemoveUntil(
          lockRoute(LockScreen(onUnlock: () => unlock()), coverContent: true),
          (route) => false,
        );
        _lockPushed = true;
      });
    }
    if (reopenAda && !aiGuideChatOpen) {
      // Даём замку/закрытию снесённого листа осесть (кулдаун 300 мс в
      // [showAiGuideChat]); если лист всё-таки выжил — второй не открываем.
      Future<void>.delayed(const Duration(milliseconds: 450), () {
        if (!mounted || aiGuideChatOpen) return;
        _openAdaFromBubble(force: true);
      });
    }
  }

  /// Досылает настройки, прочитанные ПОСЛЕ бюджета старта, в живое дерево.
  ///
  /// Приложение уже открыто с fallback-значениями; менять всё подряд нельзя
  /// (человек мог успеть переключить тему). Поэтому трогаем только поля,
  /// которые всё ещё равны умолчаниям, и делаем это один раз.
  void _applyLateStartup(_StartupState s) {
    if (!mounted || !_lateStartupPending) return;
    _lateStartupPending = false;
    var changed = false;
    final theme = s.theme.isEmpty ? 'system' : s.theme;
    if (_themeKey == 'system' && theme != _themeKey) {
      _themeKey = theme;
      SettingsService.activeTheme = theme;
      changed = true;
    }
    if (_languageCode.isEmpty && s.lang.isNotEmpty) {
      _languageCode = s.lang;
      changed = true;
    }
    if (_fontFamily == 'ordinary' && s.fontFamily == 'caveat') {
      _fontFamily = 'caveat';
      changed = true;
    }
    final itshnik = ItshnikVariant.fromKey(s.itshnikVariant);
    if (_itshnikVariant == ItshnikVariant.phosphor &&
        itshnik != _itshnikVariant) {
      _itshnikVariant = itshnik;
      changed = true;
    }
    final itshnikFont = ItshnikFont.fromKey(s.itshnikFont);
    if (_itshnikFont == ItshnikFont.pixel && itshnikFont != _itshnikFont) {
      _itshnikFont = itshnikFont;
      changed = true;
    }
    if (_itshnikWallpaper == null && s.itshnikWallpaper != null) {
      _itshnikWallpaper = s.itshnikWallpaper;
      _itshnikWallpaperIsVideo = s.itshnikWallpaperIsVideo;
      changed = true;
    }
    if (_residentVariant == 'standard' &&
        s.residentVariant != _residentVariant) {
      _residentVariant = s.residentVariant;
      changed = true;
    }
    if (_cyberVariant == 'standard' && s.cyberVariant != _cyberVariant) {
      _cyberVariant = s.cyberVariant;
      changed = true;
    }
    if (_residentWallpaper == null && s.residentWallpaper != null) {
      _residentWallpaper = s.residentWallpaper;
      changed = true;
    }
    if (_cyberWallpaper == null && s.cyberWallpaper != null) {
      _cyberWallpaper = s.cyberWallpaper;
      changed = true;
    }
    if (s.newYearUnlocked && !_newYearUnlocked) {
      _newYearUnlocked = true;
      changed = true;
    }
    if (changed) setState(() {});
    _armNewYearDeadline();
    // Поздно узнали, что PIN всё-таки есть: показываем замок сразу, не
    // дожидаясь, пока содержимое мелькнёт до следующего возврата.
    if (s.hasPin && !_locked) {
      setState(() => _locked = true);
      _lockPushed = false;
      _goLock();
    }
  }

  Future<void> refreshApp() async {
    // Пересборка не должна откатывать аватарку Ады на первый вариант, если
    // notifier успел прочитаться до готовности prefs.
    reloadAdaAvatarVariant();
    // Если PIN точно есть, пересобираем дерево СРАЗУ в локскрине. Иначе
    // новый `MaterialApp` успевает показать сплэш, пока идёт `hasPin()`, —
    // на медленном старте это читается как «мигнуло до PIN».
    final known = PinService.hasPinKnown;
    setState(() {
      if (known == true) _locked = true;
      _appKey = UniqueKey();
    });
    // Новый `home` уже мог стать LockScreen (при known == true) — отдельный
    // маршрут в этом случае не нужен, иначе замок пересоздастся.
    _lockPushed = _locked;
    // Дерево пересобирается — палитра обоев должна быть свежей, иначе
    // «системная» тема после смахивания задачи остаётся старой.
    unawaited(_refreshDynamicColor());
    rescheduleAllNotifications();
    final hasPin = known ?? await PinService.hasPin();
    if (hasPin) {
      _goLock();
    } else {
      _goSplash();
    }
  }

  void lock() {
    _goLock();
  }

  void unlock() {
    // Чат, открытый до блокировки, не должен исчезнуть вместе с PIN:
    // [_goSplash] и [_pushHome] заменяют весь стек и сносят его лист.
    // Вернём чат, когда Home окажется на экране (см. [_flushPendingAda]).
    if (aiGuideChatOpen) _pendingAdaOpen = true;
    aiLockScreenVisible.value = false;
    ActionLog.record('приложение', 'разблокировано PIN');
    setState(() {
      _locked = false;
    });
    _goSplash();
    // Обновление, найденное до блокировки (в том числе при старте, пока
    // экран был закрыт PIN), сообщаем уже на разблокированном экране.
    // Проверка внутри держит суточный интервал — повторного запроса к API
    // при каждом разблокировании не будет.
    if (kSelfUpdateEnabled) {
      unawaited(_checkUpdates());
    }
  }

  @override
  void initState() {
    super.initState();
    _currentAppState = this;
    _themeKey = widget.initialTheme;
    SettingsService.activeTheme = widget.initialTheme;
    _languageCode = widget.initialLanguageCode;
    _fontFamily = widget.initialFontFamily == 'caveat' ? 'caveat' : 'ordinary';
    _itshnikVariant = ItshnikVariant.fromKey(widget.initialItshnikVariant);
    _itshnikFont = ItshnikFont.fromKey(widget.initialItshnikFont);
    _itshnikWallpaper = widget.initialItshnikWallpaper;
    _itshnikWallpaperIsVideo = widget.initialItshnikWallpaperIsVideo;
    _residentVariant = widget.initialResidentVariant;
    _cyberVariant = widget.initialCyberVariant;
    _residentWallpaper = widget.initialResidentWallpaper;
    _cyberWallpaper = widget.initialCyberWallpaper;
    _newYearUnlocked = widget.initialNewYearUnlocked;
    _armNewYearDeadline();
    _locked = widget.initialLocked || (PinService.hasPinKnown ?? false);
    aiLockScreenVisible.value = _locked;
    // При холодном старте `home` — сам LockScreen, отдельного маршрута нет.
    _lockPushed = _locked;
    // Ярлык/плитка могли попросить Аду ещё до первого кадра, когда признака
    // блокировки ещё не было. Это явная просьба: чат открывается ПОВЕРХ PIN,
    // как и из живого приложения.
    if (_locked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_pendingAdaOpen || aiGuideChatOpen) return;
        _pendingAdaOpen = false;
        _openAdaFromBubble(force: true);
      });
    }
    WidgetsBinding.instance.addObserver(this);
    // Слушаем payload'и будильника, пока приложение живо (тап по уведомлению
    // при работающем приложении → onNewIntent → onNewAlarmPayload).
    _listenForAlarmPayloads();
    // Polling: проверяем каждые 2 сек, жив ли оверлей Ады.
    // Lifecycle resumed НЕ fire при закрытии системного оверлея
    // (main app уже в resumed), поэтому нужен polling.
    aiFloating.addListener(_onAiFloatingChanged);
    if (aiFloating.value) _startOverlayCheck();
    // Аду выключили в настройках — системное окошко обязано умереть вместе
    // с пузырём. Раньше гасился только кружок у «+», а прозрачное окно
    // оставалось поверх экрана: после возврата в приложение оно висело в
    // фоне и перехватывало касания (разделы «не нажимались»).
    SettingsService.aiGuideEnabled.addListener(_onAiGuideEnabledChanged);
    // platformDispatcher.locale may not be populated on the very first
    // build frame. Re-resolve once the first frame is drawn so the
    // "Phone language" (system) option picks up the real device locale
    // (e.g. Russian) even if it was unavailable at startup.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _languageCode == 'system') setState(() {});
    });
    // Тумблер «Ада-трекинг» в настройках: пуши 08:00/21:00 переставляются
    // сразу, а не только при следующем запуске/возврате из фона.
    SettingsService.aiTracking.addListener(_onAiTrackingChanged);
    _armAdaTrackingTimer();
    // Страховка старта: сплэш отдаёт управление через 1.95 с, но если этот
    // сигнал потерян (навигатор не поднялся, Home упал на первом кадре),
    // раньше человек навсегда оставался на заставке. Здесь выходим на Home
    // принудительно. PIN и звонок будильника не перебиваем — они и есть
    // правильный экран.
    _bootWatchdog = Timer(const Duration(seconds: 12), () {
      if (!mounted || _homePushed || _wakeScreenShowing) return;
      // Заперто, но маршрут замка не встал (например, навигатор сменился
      // в `refreshApp`) — повторяем замок, а не оставляем пустой экран.
      if (_locked) {
        if (!_lockPushed) _goLock();
        return;
      }
      // `dataReady: true` — ждать `_dataReady` уже нельзя: именно он мог
      // зависнуть. Переход сам повторяется, пока навигатор не поднимется.
      _homeToken++;
      _homeScheduled = false;
      _goHome(dataReady: true);
    });
  }

  void _onAiTrackingChanged() {
    _armAdaTrackingTimer();
    unawaited(_scheduleAdaTrackingNotifs());
  }

  /// Ставит таймер до следующего отчёта Ады (ближайшие 08:00 или 21:00).
  void _armAdaTrackingTimer() {
    _adaTrackTimer?.cancel();
    final now = DateTime.now();
    final candidates = <DateTime>[];
    for (final h in [8, 21]) {
      var t = DateTime(now.year, now.month, now.day, h, 0);
      if (!t.isAfter(now)) t = t.add(const Duration(days: 1));
      candidates.add(t);
    }
    candidates.sort();
    _adaTrackTimer = Timer(candidates.first.difference(now), _adaTrackTick);
  }

  /// Сработал таймер: доставляем положенные отчёты в чат и ставим следующий.
  Future<void> _adaTrackTick() async {
    try {
      final lang = await SettingsService.loadLanguageCode();
      await AiGuideService.maybeDeliverAdaReports(lang);
      await AiGuideService.maybeDeliverAdaNudge(lang);
    } catch (_) {}
    _armAdaTrackingTimer();
  }

  void _onAiFloatingChanged() {
    if (aiFloating.value) {
      _startOverlayCheck();
    } else {
      _stopOverlayCheck();
      // Флаг «в окне» снят (пузырь убрали, чат открылся) — растворяем окно
      // той же дорогой, что и disableAdaFloating: раньше здесь стояло
      // немедленное closeAdaOverlay(), и пузырь исчезал кадром.
      if (!kIsWeb) unawaited(fadeOutAndCloseAdaOverlay());
    }
  }

  /// Включили/выключили Аду в настройках. Выключили — снимаем «в окне» и
  /// закрываем системный оверлей; включили — просто возвращаем пузырь.
  void _onAiGuideEnabledChanged() {
    if (!SettingsService.aiGuideEnabled.value) {
      unawaited(disableAdaFloating());
    }
  }

  void _startOverlayCheck() {
    _stopOverlayCheck();
    _overlayCheckTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!aiFloating.value) {
        _stopOverlayCheck();
        return;
      }
      isAdaOverlayActive().then((active) {
        if (!active && aiFloating.value) {
          aiFloating.value = false;
          globalPrefs.setBool('ai_floating', false);
          _stopOverlayCheck();
        }
      });
    });
  }

  void _stopOverlayCheck() {
    _overlayCheckTimer?.cancel();
    _overlayCheckTimer = null;
  }

  /// Заводит таймер ровно на конец срока темы. Сработает только если оба
  /// момента (включение и срок) пришлись на один запуск приложения; все
  /// остальные случаи закрывает проверка при возврате из фона и при старте.
  void _armNewYearDeadline() {
    _newYearDeadlineTimer?.cancel();
    final left = NewYearThemeKeys.deadline.difference(DateTime.now());
    if (left.isNegative) return;
    _newYearDeadlineTimer = Timer(left, _checkNewYearExpiry);
  }

  /// Срок вышел — гасим тему и возвращаемся туда, откуда в неё пришли.
  /// Настройки остальных стилей и самой новогодней темы не трогаем.
  void _checkNewYearExpiry() {
    if (_themeKey != NewYearThemeKeys.theme) return;
    if (newYearThemeAvailable) return;
    unawaited(_revertFromNewYearTheme());
  }

  @override
  void dispose() {
    if (identical(_currentAppState, this)) _currentAppState = null;
    _cancelIdleTasks();
    _newYearDeadlineTimer?.cancel();
    _bootWatchdog?.cancel();
    _homeRetryTimer?.cancel();
    _bootRouteRetry?.cancel();
    _stopOverlayCheck();
    _adaTrackTimer?.cancel();
    aiFloating.removeListener(_onAiFloatingChanged);
    SettingsService.aiGuideEnabled.removeListener(_onAiGuideEnabledChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (_languageCode == 'system') setState(() {});
    super.didChangeLocales(locales);
  }

  /// При возврате из фона перепланируем все будильники и проверки реальности:
  /// система могла удалить/пропустить их, если приложение лежало в фоне несколько дней.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // Уход в фон (погас экран / приложение свёрнуто): запоминаем, что при
    // возврате нужен PIN. Это закрывает обход блокировки «включил телефон —
    // приложение уже открыто без PIN». Исключения: системный диалог/настройки
    // (возврат из них не должен запирать) и экран будильника (он специально
    // открывается без PIN). Если PIN-экран уже на экране — не дублируем.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // Сворачивание/закрытие может заморозить процесс в любой момент,
      // поэтому при включённом автосохранении пишем данные сразу, не
      // дожидаясь следующего десятисекундного тика.
      if (_autoSaveOn) _saveAllData(force: true);
      if (!systemUiActive &&
          !_wakeScreenShowing &&
          !_locked &&
          PinService.hasPinSync()) {
        _relockPending = true;
        _backgroundedAt = DateTime.now();
      }
      return;
    }
    if (state == AppLifecycleState.detached) {
      // Приложение закрывают совсем (смахнули из недавних, процесс
      // умирает) — вот здесь «своя музыка» должна исчезнуть и звуком, и
      // медиауведомлением из шторки. Сворачивание и погасший экран
      // остановкой не считаются: трек продолжает играть в фоне, как в
      // любом плеере, и возвращается на передний план включённым.
      // Фейд не ждём: процесс могут убить раньше, чем он доиграет.
      if (MusicService().path != null) {
        unawaited(MusicService().stop(fade: false));
      }
      return;
    }
    if (state == AppLifecycleState.resumed) {
      // Приложение снова на переднем плане.
      // Баннер об обновлении, который в прошлый раз не встал (не было
      // разрешения, канал был заблокирован), повторяем сразу — без сети и
      // без ожидания суточной проверки.
      unawaited(UpdateNotice.instance.notifyShadeFromCache());
      // Система могла вернуть панель на номинал, пока приложение было в
      // фоне (переключение задач, звонок). Режим просим заново и заодно
      // перечитываем фактическую частоту окна.
      DisplayMode.reapply();
      unawaited(DisplayMode.readState());
      // Системный UI (файл-пикер и т.п.) закрылся — флаг сбрасываем.
      systemUiActive = false;
      // Возврат асинхронный: сперва выясняем, не пережил ли движок смахивание
      // из недавних. Если да — собираем приложение заново (см.
      // [consumeTaskClosed]), иначе это обычный возврат из фона.
      unawaited(_onResumed());
    }
  }

  /// Показывает PIN при возврате из фона, если человек отсутствовал дольше
  /// [kRelockGrace]. Синхронно: вызывается до любых `await` в [_onResumed].
  void _relockIfNeeded() {
    if (!_relockPending) return;
    _relockPending = false;
    // Грейс-период: если вернулись раньше [kRelockGrace], PIN не
    // спрашиваем — просто продолжаем с того же места. Флаг всё равно
    // снимаем, иначе следующий уход посчитает время от старой метки.
    final away = _backgroundedAt;
    _backgroundedAt = null;
    final awayMs = away == null
        ? kRelockGrace.inMilliseconds
        : DateTime.now().difference(away).inMilliseconds;
    if (awayMs >= kRelockGrace.inMilliseconds) _goLock();
  }

  /// Возврат на передний план из фона.
  Future<void> _onResumed() async {
    // Блокировку показываем ПЕРВОЙ и ДО любых `await`: `consumeTaskClosed`
    // и прочие platform-вызовы идут десятки миллисекунд, а всё это время
    // человек видел содержимое приложения до ввода PIN. Теперь PIN встаёт
    // сразу, а остальная работа идёт уже под ним.
    _relockIfNeeded();
    // Обои могли смениться, пока приложение было в фоне. `DynamicColorBuilder`
    // сам это не заметит: его `initState` уже прошёл. Перечитываем палитру
    // под уже поднятым PIN — цвет догонит до разблокировки.
    unawaited(_refreshDynamicColor());
    // Первый `resumed` этого движка — это ещё свежий запуск: дерево только
    // что построено, пересобирать его нельзя. Метку всё равно ЗАБИРАЕМ,
    // иначе она дождётся второго возврата и вызовет refreshApp тогда.
    final firstResume = !_resumedOnce;
    _resumedOnce = true;
    if (!kIsWeb && await consumeTaskClosed() && !firstResume) {
      if (!mounted) return;
      // Задачу снесли, но движок `audio_service` остался жив: показывать
      // тот же старый экран нельзя — человек ждёт обычный запуск. PIN, если
      // он задан, спросит refreshApp; будильники перепланируются там же,
      // а служба звонка и AlarmManager этой веткой не затрагиваются.
      _relockPending = false;
      _backgroundedAt = null;
      aiLockScreenVisible.value = false;
      await refreshApp();
      return;
    }
    // Приложение могло не запускаться неделями, а срок новогодней темы
    // истёк именно в фоне: сверяем системную дату при каждом возврате.
    _checkNewYearExpiry();
    HabitService().normalizeIfDayChanged();
    // Вернулись в приложение, а «в окне» уже выключено — закрываем
    // системное окно Ады, если оно пережило уход в фон. Иначе оно висит
    // поверх и глотает касания (таблетка разделов).
    if (!aiFloating.value && !kIsWeb) {
      unawaited(fadeOutAndCloseAdaOverlay());
    }
    // В фоне тики таймеров замораживаются — при возврате пересчитываем
    // остаток по стенным часам, чтобы счётчик не отставал.
    TimerService().refreshFromClock();
    // Право полноэкранного показа система снимает сама (обновление,
    // перезагрузка, Realme). При каждом возврате сверяемся с ОС: если
    // человек только что выдал право, плашка «система отключила показ»
    // должна исчезнуть сразу, а не после перезапуска приложения.
    unawaited(
      notificationService.refreshFullScreenGrant().then((granted) {
        if (granted) {
          dismissBeautifulSnackBar(groupKey: 'fullscreen_grant');
        }
      }),
    );
    // Тяжёлая перепланировка — НЕ на первый видимый кадр: сначала даём
    // кадру отрисоваться (addPostFrameCallback), и только если с прошлого
    // раза прошло больше [kResumeRescheduleGrace]. Иначе десятки
    // platform-вызовов приходились ровно на кадр возврата и экран мигал.
    final now = DateTime.now();
    final last = _lastResumeReschedule;
    if (last == null || now.difference(last) >= kResumeRescheduleGrace) {
      _lastResumeReschedule = now;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(rescheduleAllNotifications());
      });
    }
    // Ада-трекинг: догоняем пропущенный отчёт (приложение лежало в фоне)
    // и перезаводим таймер на ближайшие 08:00/21:00.
    unawaited(_adaTrackTick());
    ActionLog.record('приложение', 'возврат из фона');
    // Кнопка «Обновить» могла нажать нативную метку, пока приложение было
    // в фоне: забираем её до обычной проверки.
    if (kSelfUpdateEnabled) {
      unawaited(_consumePendingUpdateAction());
    }
    // Пока приложение лежало в фоне, мог выйти новый релиз: проверка
    // сама держит суточный интервал, а плашка — одну на версию.
    if (kSelfUpdateEnabled) {
      unawaited(_checkUpdates(announce: !_locked));
    }
    unawaited(_scheduleAdaTrackingNotifs());
    // Автоэкспорт «догоняет» пропущенный час, пока приложение было
    // закрыто или в фоне — Dart-таймер там не срабатывает.
    maybeCatchUpAutoExport();
    // Если системный оверлей Ады закрыли — возвращаем значок ИИ
    // плавно через AnimatedSwitcher.
    if (!kIsWeb && aiFloating.value) {
      isAdaOverlayActive().then((active) {
        if (!active && aiFloating.value) {
          aiFloating.value = false;
          globalPrefs.setBool('ai_floating', false);
        }
      });
    }
  }

  ThemeData _buildCachedTheme(
    ColorScheme scheme, {
    required bool isDark,
    required bool isGrokStyle,
  }) {
    // Шрифт задаётся ПРЯМО в текстовых стилях темы (copyWith ниже):
    // AnimatedTheme не умеет интерполировать fontFamily (строка), поэтому
    // смена шрифта происходит мгновенно, а палитра тем перетекает плавно.
    // cacheKey включает _fontFamily, чтобы при переключении шрифта тема
    // пересобиралась с новым шрифтом (иначе остаётся закэшированная тема
    // со старым шрифтом — Caveat не переключался).
    final cacheKey =
        '${scheme.hashCode}|$isGrokStyle|$_fontFamily|$_themeKey'
        '|${_itshnikFont.key}|${_itshnikVariant.key}'
        '|$_residentVariant|$_cyberVariant';
    final cached = isDark ? _darkThemeCache : _lightThemeCache;
    final cachedKey = isDark ? _darkThemeCacheKey : _lightThemeCacheKey;
    if (cached != null && cachedKey == cacheKey) return cached;

    final built = buildAgyshaTheme(
      scheme,
      isDark: isDark,
      isGrokStyle: isGrokStyle,
      fontFamily: _fontFamily,
      themeKey: _themeKey,
      itshnikFont: _itshnikFont,
      residentVariant: _residentVariant,
      cyberVariant: _cyberVariant,
    );
    if (isDark) {
      _darkThemeCache = built;
      _darkThemeCacheKey = cacheKey;
    } else {
      _lightThemeCache = built;
      _lightThemeCacheKey = cacheKey;
    }
    return built;
  }

  @override
  Widget build(BuildContext context) {
    // Корень — само приложение. Раньше здесь был Stack с репозиторием
    // снимка и размытым оверлеем для «недавных» (PIN) — размытие удалено,
    // остался прямой вызов _buildApp.
    return _buildApp(context);
  }

  Widget _buildApp(BuildContext context) {
    return DynamicColorBuilder(
      key: _dynamicColorKey,
      builder: (lightDynamic, darkDynamic) {
        _lightDynamic = _adaptDynamicScheme(lightDynamic);
        _darkDynamic = _adaptDynamicScheme(darkDynamic);
        final useDynamic = _themeKey == 'system' || _themeKey == 'systemLight';
        final isPeach = _themeKey == 'peach';
        final isGrok = _themeKey == 'grok';
        final isDarkGrok = _themeKey == 'darkGrok';
        // Grok-стиль (светлый или тёмный): острые 12px-углы вместо скруглённых 24px.
        final isGrokStyle = isGrok || isDarkGrok;
        final resolved = _resolveLocale();

        final ColorScheme lightScheme = (useDynamic && _lightDynamic != null)
            ? _lightDynamic!
            : (() {
                // «Матрица» тёмная всегда; светлая пара нужна только для
                // согласованности MaterialApp и не показывается.
                if (_themeKey == MatrixPalette.key) {
                  return MatrixPalette.lightScheme;
                }
                if (isPeach) {
                  return const ColorScheme.light(
                    primary: Color(0xFFD46045),
                    onPrimary: Color(0xFFFFFFFF),
                    primaryContainer: Color(0xFFFFDBCF),
                    onPrimaryContainer: Color(0xFF3B0900),
                    secondary: Color(0xFF8F4C38),
                    onSecondary: Color(0xFFFFFFFF),
                    secondaryContainer: Color(0xFFFFDAD2),
                    onSecondaryContainer: Color(0xFF3A0B02),
                    surface: Color(0xFFFFF8F6),
                    surfaceContainerLowest: Color(0xFFFFFFFF),
                    surfaceContainerLow: Color(0xFFFFF1ED),
                    surfaceContainer: Color(0xFFFFECE5),
                    surfaceContainerHigh: Color(0xFFFFE5DE),
                    surfaceContainerHighest: Color(0xFFFFDFD7),
                    onSurface: Color(0xFF231917),
                    onSurfaceVariant: Color(0xFF53433F),
                    outline: Color(0xFF85736E),
                    outlineVariant: Color(0xFFD8C2BC),
                  );
                }
                if (isGrok) {
                  // Grok (xAI) — светлая тема: почти белый фон, тёмный текст,
                  // фирменный синий акцент #78B4FF. Все иконки контрастные.
                  return ColorScheme.light(
                    primary: const Color(
                      0xFF0F1419,
                    ), // почти чёрный — кнопки/акценты
                    onPrimary: const Color(0xFFFFFFFF),
                    primaryContainer: const Color(0xFFE1E8F0),
                    onPrimaryContainer: const Color(0xFF0F1419),
                    secondary: const Color(
                      0xFF3A7CA5,
                    ), // приглушённый Grok-синий
                    onSecondary: const Color(0xFFFFFFFF),
                    secondaryContainer: const Color(0xFFD6E8F5),
                    onSecondaryContainer: const Color(0xFF0B1F30),
                    surface: const Color(0xFFF7F8FA),
                    onSurface: const Color(
                      0xFF11151A,
                    ), // основной текст — тёмный
                    onSurfaceVariant: const Color(
                      0xFF4A5560,
                    ), // иконки — тёмные, видно
                    outline: const Color(0xFFB8C0C9),
                    outlineVariant: const Color(0xFFDDE3E9),
                    surfaceContainerHighest: const Color(0xFFEAEEF2),
                  );
                }
                if (_themeKey == 'rose') {
                  // Rose — светлая, воздушная и контрастная: глубокий розовый
                  // для акцентов, почти белый фон, тёмно-розовый текст.
                  return ColorScheme.light(
                    primary: const Color(
                      0xFFC2185B,
                    ), // глубокий розовый — видно иконки
                    onPrimary: const Color(0xFFFFFFFF),
                    primaryContainer: const Color(0xFFFFD9E6),
                    onPrimaryContainer: const Color(0xFF3E0A1E),
                    secondary: const Color(0xFFE91E63),
                    onSecondary: const Color(0xFFFFFFFF),
                    secondaryContainer: const Color(0xFFFFE3EC),
                    onSecondaryContainer: const Color(0xFF3E0A1E),
                    surface: const Color(
                      0xFFFFF8FB,
                    ), // почти белый с розовым отливом
                    onSurface: const Color(
                      0xFF3E0D20,
                    ), // тёмно-бордовый текст — чёткий
                    onSurfaceVariant: const Color(
                      0xFF7D2A45,
                    ), // иконки/вторичный текст — контрастные
                    outline: const Color(0xFFE8A7BE),
                    outlineVariant: const Color(0xFFF6D9E3),
                    surfaceContainerHighest: const Color(0xFFFBE7EE),
                  );
                }
                if (_themeKey == 'mutilated') {
                  // MUTILATED — светлая, кроваво-красная, на грани.
                  // Глубокий вишнёвый акцент, очень светлый фон с тёплым
                  // розовым оттенком. Сами «кровавые пятна» рендерим
                  // отдельным слоем поверх scaffold (см. _MutilatedSplatter).
                  return ColorScheme.light(
                    primary: const Color(0xFFB8122C),
                    onPrimary: const Color(0xFFFFFFFF),
                    primaryContainer: const Color(0xFFFFD6DC),
                    onPrimaryContainer: const Color(0xFF4A0A18),
                    secondary: const Color(0xFF7E0E22),
                    onSecondary: const Color(0xFFFFFFFF),
                    secondaryContainer: const Color(0xFFFFB6BF),
                    onSecondaryContainer: const Color(0xFF3A0A14),
                    surface: const Color(0xFFFFF1F2),
                    surfaceContainerLowest: const Color(0xFFFFFFFF),
                    surfaceContainerLow: const Color(0xFFFFF5F6),
                    surfaceContainer: const Color(0xFFFFECEF),
                    surfaceContainerHigh: const Color(0xFFFFE4E8),
                    surfaceContainerHighest: const Color(0xFFFFDDE2),
                    onSurface: const Color(0xFF2A0610),
                    onSurfaceVariant: const Color(0xFF6E142D),
                    outline: const Color(0xFFE09098),
                    outlineVariant: const Color(0xFFF1C3C9),
                  );
                }
                // «Метель» — подарок 12-го дня ивента. Северное сияние по
                // белому снегу: холодный почти белый фон (ни желтинки, ни
                // розового отлива), акценты — мята/лазурь/фиолет из той же
                // палитры, что и скин скважины на ПИН-экране, чтобы подарок
                // выглядел ОДНИМ набором. `tertiary` и всю лесенку
                // `surfaceContainer*` задаём явно: ColorScheme.light()
                // додумывает их как `secondary` и `surface`, и карточки
                // получились бы одного цвета с фоном.
                if (_themeKey == 'metel') {
                  // Палитра совпадает с оверлеем «Метели»: морозный бирюзовый (cyan-teal) →
                  // кристальная лазурь → аврора-фиолет, как ленты северного сияния.
                  return const ColorScheme.light(
                    primary: Color(0xFF0D9488),
                    onPrimary: Color(0xFFFFFFFF),
                    primaryContainer: Color(0xFFB7ECDF),
                    onPrimaryContainer: Color(0xFF00201A),
                    secondary: Color(0xFF0284C7),
                    onSecondary: Color(0xFFFFFFFF),
                    secondaryContainer: Color(0xFFCFE6FA),
                    onSecondaryContainer: Color(0xFF001E33),
                    tertiary: Color(0xFF6366F1),
                    onTertiary: Color(0xFFFFFFFF),
                    tertiaryContainer: Color(0xFFE6E0FB),
                    onTertiaryContainer: Color(0xFF150D47),
                    surface: Color(0xFFFAFDFE),
                    onSurface: Color(0xFF122029),
                    onSurfaceVariant: Color(0xFF42565F),
                    outline: Color(0xFF8FA8B2),
                    outlineVariant: Color(0xFFD5E5EA),
                    surfaceContainerLowest: Color(0xFFFFFFFF),
                    surfaceContainerLow: Color(0xFFF3F9FB),
                    surfaceContainer: Color(0xFFEDF5F7),
                    surfaceContainerHigh: Color(0xFFE6F0F3),
                    surfaceContainerHighest: Color(0xFFDFEBEF),
                  );
                }
                // Обычная СВЕТЛАЯ — светло-сиреневая: фиолетовый акцент и
                // лавандовый фон. Собрана явными ролями, а не fromSeed, по
                // той же причине, что и остальные темы: от стального seedа
                // Material выдавал серо-голубую палитру, и «починить» её
                // можно было только заданными цветами.
                return const ColorScheme.light(
                  primary: Color(0xFF6750A4),
                  onPrimary: Color(0xFFFFFFFF),
                  primaryContainer: Color(0xFFEADDFF),
                  onPrimaryContainer: Color(0xFF21005D),
                  secondary: Color(0xFF625B71),
                  onSecondary: Color(0xFFFFFFFF),
                  secondaryContainer: Color(0xFFE8DEF8),
                  onSecondaryContainer: Color(0xFF1D192B),
                  surface: Color(0xFFFEF7FF),
                  surfaceContainerLowest: Color(0xFFFFFFFF),
                  surfaceContainerLow: Color(0xFFF7F2FA),
                  surfaceContainer: Color(0xFFF3EDF7),
                  surfaceContainerHigh: Color(0xFFECE6F0),
                  surfaceContainerHighest: Color(0xFFE6E0E9),
                  onSurface: Color(0xFF1D1B20),
                  onSurfaceVariant: Color(
                    0xFF49454F,
                  ), // вторичный текст/иконки — контрастные
                  outline: Color(0xFF79747E),
                  outlineVariant: Color(0xFFCAC4D0),
                );
              })();

        final ColorScheme darkScheme = (useDynamic && _darkDynamic != null)
            ? _darkDynamic!
            : (() {
                // «IT-шник» — палитра живёт в ItshnikPalette, чтобы фон и
                // эффекты нажатий брали ровно те же цвета.
                if (_themeKey == ItshnikPalette.key) {
                  return ItshnikPalette.schemeFor(_itshnikVariant);
                }
                if (_themeKey == ResidentPalette.key) {
                  return ResidentPalette.schemeFor(_residentVariant);
                }
                // «Cyber psychos» — палитра темы: фон, неон и эффекты берут
                // ровно те же цвета, что и оформление экранов.
                if (_themeKey == CyberPalette.key) {
                  return CyberPalette.schemeFor(_cyberVariant);
                }
                // «Новый год» — зимняя ночь с золотом и хвоей, палитра и
                // гирлянды живут в NewYearPalette.
                if (_themeKey == NewYearThemeKeys.theme) {
                  return NewYearPalette.scheme;
                }
                if (_themeKey == MatrixPalette.key) {
                  return MatrixPalette.scheme;
                }
                if (_themeKey == 'oled') {
                  return const ColorScheme.dark(
                    primary: Color(0xFFFF5252),
                    onPrimary: Colors.black,
                    primaryContainer: Color(0xFF2E1216),
                    onPrimaryContainer: Color(0xFFFFDADA),
                    secondary: Color(0xFFE2E2E8),
                    onSecondary: Colors.black,
                    secondaryContainer: Color(0xFF1E1F24),
                    onSecondaryContainer: Color(0xFFD6D6DF),
                    tertiary: Color(0xFF00F0FF),
                    onTertiary: Colors.black,
                    tertiaryContainer: Color(0xFF00363A),
                    onTertiaryContainer: Color(0xFF80DEEA),
                    surface: Color(0xFF000000),
                    surfaceContainerLowest: Color(0xFF000000),
                    surfaceContainerLow: Color(0xFF0D0E12),
                    surfaceContainer: Color(0xFF131418),
                    surfaceContainerHigh: Color(0xFF1A1B20),
                    surfaceContainerHighest: Color(0xFF22242B),
                    onSurface: Color(0xFFF2F2F5),
                    onSurfaceVariant: Color(0xFFA6AAB4),
                    outline: Color(0xFF32343D),
                    outlineVariant: Color(0xFF1E2026),
                  );
                }
                if (isDarkGrok) {
                  // Grok Dark (xAI) — настоящие цвета grok.com: плоский
                  // нейтральный тёмный #17181C, карточки чуть светлее,
                  // НИКАКОЙ синевы. Акценты — белый/почти белый (кнопки,
                  // ссылки) и приглушённый серо-голубой для второстепенного.
                  return ColorScheme.dark(
                    primary: const Color(
                      0xFFEDEDF0,
                    ), // почти белый — кнопки/акценты как в Grok
                    onPrimary: const Color(0xFF101013),
                    primaryContainer: const Color(0xFF26272C),
                    onPrimaryContainer: const Color(0xFFF0F1F3),
                    secondary: const Color(
                      0xFF8B93A1,
                    ), // приглушённый нейтральный серый
                    onSecondary: const Color(0xFF121316),
                    secondaryContainer: const Color(0xFF2B2D33),
                    onSecondaryContainer: const Color(0xFFD9DCE1),
                    surface: const Color(0xFF17181C), // фирменный фон Grok
                    surfaceContainerLowest: const Color(0xFF121316),
                    surfaceContainerLow: const Color(0xFF1D1E22), // карточки
                    surfaceContainer: const Color(0xFF212227),
                    surfaceContainerHigh: const Color(0xFF26272C),
                    surfaceContainerHighest: const Color(0xFF2B2C31),
                    onSurface: const Color(
                      0xFFEFEFF1,
                    ), // основной текст — почти белый
                    onSurfaceVariant: const Color(
                      0xFFA3A7AE,
                    ), // иконки/вторичный текст — читаемые
                    outline: const Color(0xFF33353B),
                    outlineVariant: const Color(0xFF26282D),
                  );
                }
                if (isPeach) {
                  return const ColorScheme.dark(
                    primary: Color(0xFFFFB5A0),
                    onPrimary: Color(0xFF5F1500),
                    primaryContainer: Color(0xFF802B15),
                    onPrimaryContainer: Color(0xFFFFDBCF),
                    secondary: Color(0xFFE7BDB2),
                    onSecondary: Color(0xFF442A22),
                    secondaryContainer: Color(0xFF5D3F37),
                    onSecondaryContainer: Color(0xFFFFDAD2),
                    surface: Color(0xFF1A110F),
                    surfaceContainerLowest: Color(0xFF140C0A),
                    surfaceContainerLow: Color(0xFF231917),
                    surfaceContainer: Color(0xFF271D1B),
                    surfaceContainerHigh: Color(0xFF322825),
                    surfaceContainerHighest: Color(0xFF3E322F),
                    onSurface: Color(0xFFF1DFDA),
                    onSurfaceVariant: Color(0xFFD8C2BC),
                    outline: Color(0xFFA08C87),
                    outlineVariant: Color(0xFF53433F),
                  );
                }
                if (_themeKey == 'rose') {
                  return ColorScheme.dark(
                    primary: const Color(0xFFFF80AB),
                    onPrimary: const Color(0xFF3A0A1E),
                    primaryContainer: const Color(0xFF5C1F38),
                    onPrimaryContainer: const Color(0xFFFFD9E6),
                    secondary: const Color(0xFFFF9EBB),
                    onSecondary: const Color(0xFF3A0A1E),
                    secondaryContainer: const Color(0xFF59223A),
                    onSecondaryContainer: const Color(0xFFFFD9E6),
                    surface: const Color(0xFF26121C),
                    onSurface: const Color(0xFFFBE4EC),
                    onSurfaceVariant: const Color(0xFFF3C1D3),
                    outline: const Color(0xFF8A5A6E),
                    outlineVariant: const Color(0xFF5C2C3E),
                    surfaceContainerHighest: const Color(0xFF3A1C28),
                  );
                }
                if (isGrok) {
                  // Тёмная версия Grok-темы (используется для grok-пары при system).
                  return ColorScheme.dark(
                    primary: const Color(0xFF78B4FF),
                    onPrimary: const Color(0xFF0B1B2E),
                    primaryContainer: const Color(0xFF23466B),
                    onPrimaryContainer: const Color(0xFFD6E9FF),
                    secondary: const Color(0xFF9FB6CC),
                    onSecondary: const Color(0xFF0B1B2E),
                    secondaryContainer: const Color(0xFF2A3B4E),
                    onSecondaryContainer: const Color(0xFFDCEAF8),
                    surface: const Color(0xFF17181C),
                    onSurface: const Color(0xFFF2F4F7),
                    onSurfaceVariant: const Color(0xFFB4BEC9),
                    outline: const Color(0xFF3E454E),
                    outlineVariant: const Color(0xFF2C3138),
                    surfaceContainerHighest: const Color(0xFF23252B),
                  );
                }
                return const ColorScheme.dark(
                  primary: Color(0xFFD0BCFF),
                  onPrimary: Color(0xFF381E72),
                  primaryContainer: Color(0xFF4F378B),
                  onPrimaryContainer: Color(0xFFEADDFF),
                  secondary: Color(0xFFCCC2DC),
                  onSecondary: Color(0xFF332D41),
                  secondaryContainer: Color(0xFF4A4458),
                  onSecondaryContainer: Color(0xFFE8DEF8),
                  surface: Color(0xFF141218),
                  surfaceContainerLowest: Color(0xFF0F0D13),
                  surfaceContainerLow: Color(0xFF1D1B20),
                  surfaceContainer: Color(0xFF211F26),
                  surfaceContainerHigh: Color(0xFF2B2930),
                  surfaceContainerHighest: Color(0xFF36343B),
                  onSurface: Color(0xFFE6E0E9),
                  onSurfaceVariant: Color(0xFFCAC4D0),
                  outline: Color(0xFF938F99),
                  outlineVariant: Color(0xFF49454F),
                );
              })();

        return MaterialApp(
          key: _appKey,
          title: 'Agysha',
          debugShowCheckedModeBanner: false,
          navigatorKey: navigatorKey,
          navigatorObservers: [_jankObserver, _actionLogObserver],
          // Такой же эффект «натяжения» при перетягивании краёв, как у
          // горизонтального PageView на главном экране, но для вертикальных
          // списков во всех разделах (Android-глоу заменяется на баунс).
          scrollBehavior: const _AppScrollBehavior(),
          locale: resolved,
          supportedLocales: const [Locale('en'), Locale('ru'), Locale('fr')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: _buildCachedTheme(
            lightScheme,
            isDark: false,
            isGrokStyle: isGrokStyle,
          ),
          darkTheme: _buildCachedTheme(
            darkScheme,
            isDark: true,
            isGrokStyle: isGrokStyle,
          ),
          themeMode: themeMode,
          // Цвета тем переходят плавно. Шрифт не входит в ThemeData и не
          // участвует в этом переходе — он меняется сразу, как язык.
          themeAnimationDuration: const Duration(milliseconds: 300),
          themeAnimationCurve: Curves.easeInOutCubic,
          // Холодный старт по будильнику: домашним становится ЭКРАН ЗАДАЧИ,
          // а не сплэш и не PIN. Иначе сплэш доигрывал свою анимацию и
          // `_goHome()` стирал все роуты вместе с экраном будильника —
          // звонок шёл, а человек видел обычный главный экран.
          home: widget.alarmBootPayload != null
              ? _AlarmBootHost(
                  payload: widget.alarmBootPayload!,
                  onFinished: _afterAlarmSolved,
                )
              : _locked
              ? LockScreen(onUnlock: () => unlock())
              : SplashScreen(
                  onDone: () => _goHome(dataReady: true),
                  ready: _dataReady,
                ),
          builder: (context, child) {
            // Глобальный множитель шрифта убран: TextScaler.linear(1.35)
            // НЕ применялся к виджетам, оборачивающим текст в собственный
            // MediaQuery (поэтому в привычках/задачах шрифт «не менялся»).
            // Базовые размеры теперь подняты в самой теме (_buildThemeData)
            // и точечно в проблемных местах — работает везде одинаково.
            // Системную навигационную панель красим в цвет фона приложения:
            // иначе внизу (под контентом) видна белая полоса, за которую
            // «залезает» экран при pull-to-refresh. Платформ-вызов
            // [SystemChrome.setSystemUIOverlayStyle] шлём ТОЛЬКО когда
            // параметры реально изменились (смена темы/языка): до этого
            // он улетал на каждый ребилд дерева (каждый кадр скролла), и
            // в первые кадры после сплэша эти лишние platform-каналы
            // читались как «подтормозы». Гвард по подписи [sig] — яркость
            // + цвет статус-бара.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final theme = Theme.of(context);
              final isDark = theme.brightness == Brightness.dark;
              final sig =
                  '${isDark ? 'd' : 'l'}|${theme.scaffoldBackgroundColor.toARGB32()}';
              if (sig == _lastSysUiSig) return; // ничего не изменилось
              _lastSysUiSig = sig;
              // Навбар делаем ПРОЗРАЧНЫМ (не просто в цвет фона): на светлых
              // темах полоса навбара всё равно выглядела белой, и при скролле
              // контент статистики «залезал» за неё. Прозрачный навбар
              // показывает тот же фон приложения — никакой отдельной полосы
              // нет. Экран статистики дополнительно защищён SafeArea снизу.
              SystemChrome.setSystemUIOverlayStyle(
                SystemUiOverlayStyle(
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarDividerColor: Colors.transparent,
                  systemNavigationBarIconBrightness: isDark
                      ? Brightness.light
                      : Brightness.dark,
                  // Android 15+ (targetSdk 35+) накладывает СВОЮ контрастную
                  // белую подложку на навбар поверх нашего цвета — отключаем,
                  // иначе внизу всё равно видна белая полоса.
                  systemNavigationBarContrastEnforced: false,
                  // Статус-бар красим в цвет фона приложения (не transparent):
                  // MIUI/HyperOS игнорирует прозрачный статус-бар и рисует
                  // чёрную квадратную полосу, из-за которой верхние углы
                  // экрана не выглядят закруглёнными при оттягивании
                  // крайних разделов. С фоном приложения полоса сливается.
                  statusBarColor: theme.scaffoldBackgroundColor,
                  statusBarIconBrightness: isDark
                      ? Brightness.light
                      : Brightness.dark,
                ),
              );
            });
            // Системный textScaler оставляем как есть — пользователь мог
            // включить крупный шрифт в системе; дополнительно не трогаем.
            // Шрифт живёт в DefaultTextStyle — НЕ в ThemeData. AnimatedTheme
            // тогда не интерполирует fontFamily, и шрифт меняется мгновенно
            // (как язык), а палитра тем перетекает плавно.
            final appFontFamily = _fontFamily == 'caveat' ? 'Caveat' : null;
            return DefaultTextStyle.merge(
              style: TextStyle(fontFamily: appFontFamily),
              child: LocaleProvider(
                locale: resolved,
                // БЕЗ меняющегося key: при смене темы/языка не пересоздаём
                // Navigator и плавающее окошко (иначе открытый чат закрывался,
                // а пузырь терял состояние).
                // Тема перетекает штатной анимацией MaterialApp (AnimatedTheme),
                // язык — просто мгновенной плавной сменой текста. Никаких
                // своих затемнений, размытий и вспышек.
                child: KeyedSubtree(
                  key: const ValueKey('app_root'),
                  // Раньше здесь стоял `ClipRRect(22)` на всё приложение:
                  // скруглённые края при оттягивании у крайних разделов. Это
                  // маска на ВЕСЬ кадр — движок применяет её при каждой
                  // перерисовке, и на слабом GPU она стоит несколько
                  // миллисекунд сама по себе. Физический экран телефона и так
                  // скруглён, поэтому маску убрали.
                  child: Listener(
                    // Любое касание — сигнал декору: часы декора гаснут после
                    // трёх секунд бездействия (см. ambient_loop.dart), и без
                    // этого фон остался бы замороженным.
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (_) => pokeDecorClock(),
                    onPointerMove: (_) => pokeDecorClock(),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Фон «IT-шника» — самый нижний слой: у темы
                        // прозрачные экраны, и терминал просвечивает сквозь
                        // интерфейс. Держим его вне AnimatedSwitcher: он
                        // непрозрачный и не должен перекрывать контент.
                        if (_themeKey == ItshnikPalette.key)
                          ItshnikBackdrop(
                            key: const ValueKey('itshnik_backdrop'),
                            variant: _itshnikVariant,
                            wallpaper: _itshnikWallpaper,
                            wallpaperIsVideo: _itshnikWallpaperIsVideo,
                            child: const SizedBox.expand(),
                          ),
                        // Фон «Резидента» — корпоративный терминал: гексагоны,
                        // ленты алого шёлка и скан-линия под прозрачными
                        // экранами темы. Вариант и обои — свои у стиля.
                        if (_themeKey == ResidentPalette.key)
                          ResidentBackdrop(
                            key: const ValueKey('resident_backdrop'),
                            variant: _residentVariant,
                            wallpaper: _residentWallpaper,
                            child: const SizedBox.expand(),
                          ),
                        // Фон «Cyber psychos»: ночной город, неоновая сетка,
                        // дождь и скан-линии под прозрачными экранами темы.
                        if (_themeKey == CyberPalette.key)
                          CyberBackdrop(
                            key: const ValueKey('cyber_backdrop'),
                            variant: _cyberVariant,
                            wallpaper: _cyberWallpaper,
                            child: const SizedBox.expand(),
                          ),
                        // Фон «Нового года»: зимняя ночь, снегопад, гирлянды
                        // и снежинки. Отдельная тема, а не слой поверх чужой.
                        if (_themeKey == NewYearThemeKeys.theme)
                          const NewYearBackdrop(
                            key: ValueKey('newyear_backdrop'),
                            child: SizedBox.expand(),
                          ),
                        // Контент (Navigator) — всегда ОДИН слой, без анимации:
                        // раньше AnimatedSwitcher оборачивал и контент, и пятна,
                        // поэтому при смене темы ВЕСЬ экран «вспыхивал» (fade
                        // контента + дубль двух subtree).
                        // Пауза декора по прокрутке убрана: она гасила
                        // анимации у ВСЕГО дерева, включая сам список и
                        // значок отправки в чате, если событие конца
                        // прокрутки терялось. Фон дешёвый, пропажа движения
                        // дороже.
                        child!,
                        // Эффекты нажатий «IT-шника»: Мита, волна и пиксели
                        // в точке тапа. Слой не перехватывает жесты (Listener
                        // translucent + IgnorePointer) и живёт только при
                        // включённой теме.
                        if (_themeKey == ItshnikPalette.key)
                          ItshnikTapEffects(
                            key: const ValueKey('itshnik_tap_effects'),
                            variant: _itshnikVariant,
                          ),
                        // Прицел «Резидента»: гексагональное кольцо, засечки
                        // по осям и «захват цели» в точке нажатия.
                        if (_themeKey == ResidentPalette.key)
                          const ResidentTapEffects(
                            key: ValueKey('resident_tap_effects'),
                          ),
                        // Глитч и неоновые кольца «Cyber psychos» в точке
                        // нажатия: слой не перехватывает жесты.
                        if (_themeKey == CyberPalette.key)
                          const CyberTapEffects(
                            key: ValueKey('cyber_tap_effects'),
                          ),
                        // Вспышка снежинок и золотая искра в точке нажатия
                        // новогодней темы.
                        if (_themeKey == NewYearThemeKeys.theme)
                          const NewYearTapEffects(
                            key: ValueKey('newyear_tap_effects'),
                          ),
                        // Пятна крови темы MUTILATED — ОТДЕЛЬНЫЙ слой поверх
                        // Navigator (включая drag-прокси при перетаскивании).
                        // Анимируется ТОЛЬКО слой пятен: плавно проявляются при
                        // включении темы и гаснут при выключении (450 мс).
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 450),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, anim) =>
                              FadeTransition(opacity: anim, child: child),
                          child: _themeKey == 'mutilated'
                              ? const MutilatedSplatter(
                                  key: ValueKey('splatter'),
                                  child: SizedBox.expand(),
                                )
                              : _themeKey == 'metel'
                              ? const MetelAurora(
                                  key: ValueKey('metel_aurora'),
                                  child: SizedBox.expand(),
                                )
                              : _themeKey == MatrixPalette.key
                              ? const MatrixRain(
                                  key: ValueKey('matrix_rain'),
                                  child: SizedBox.expand(),
                                )
                              : const SizedBox.shrink(
                                  key: ValueKey('no_splatter'),
                                ),
                        ),
                        // Плавающее мини-окошко Ады — поверх всех экранов.
                        // На Android сворачивание чата показывает СИСТЕМНЫЙ
                        // оверлей (вне приложения), поэтому внутренний пузырь
                        // монтируется только на web (плагин оверлея не
                        // поддерживает web — там пузырь внутриприложенный).
                        if (kIsWeb)
                          AiFloatingBubble(
                            onOpen: () {
                              aiFloating.value = false;
                              globalPrefs.setBool('ai_floating', false);
                              final ctx = navigatorKey.currentContext;
                              if (ctx != null) showAiGuideChat(ctx);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Домашний экран при запуске по будильнику (холодный старт).
///
/// Зачем отдельный виджет вместо «пушить WakeTaskScreen поверх»: сплэш,
/// который раньше был домашним, в конце вызывал `_goHome()` с
/// `pushAndRemoveUntil((route) => false)` и стирал экран будильника вместе
/// со всем стеком. Здесь экран задачи — И есть домашний: его некому снести,
/// а после решения задачи управление уходит в [_afterAlarmSolved].
///
/// Звук не играем: его крутит нативный AlarmForegroundService, который
/// уже запущен приёмником будильника (и работает даже с выключенным
/// экраном). Раньше параллельно играл ещё и Flutter-плеер, и втроём они
/// звучали как «какой-то другой звук».
class _AlarmBootHost extends StatefulWidget {
  final String payload;
  final VoidCallback onFinished;

  const _AlarmBootHost({required this.payload, required this.onFinished});

  @override
  State<_AlarmBootHost> createState() => _AlarmBootHostState();
}

class _AlarmBootHostState extends State<_AlarmBootHost> {
  // Future создаётся ОДИН раз: в build он пересоздавался бы на каждой
  // перестройке, и FutureBuilder заново читал бы будильники с диска.
  late final Future<Alarm?> _alarmFuture;

  @override
  void initState() {
    super.initState();
    _wakeScreenShowing = true;
    final id = widget.payload.substring('alarm:'.length);
    // Экран задачи обязан появиться даже если чтение будильников зависло
    // (битый Keystore/диск занят): иначе «домашний» экран остаётся пустым
    // `Scaffold` навсегда, а звонок при этом идёт. По таймауту показываем
    // задачу по умолчанию — выключить будильник человек сможет всегда.
    _alarmFuture = AlarmService()
        .load()
        .then((_) => AlarmService().getById(id))
        .timeout(const Duration(seconds: 5), onTimeout: () => null);
  }

  @override
  void dispose() {
    _wakeScreenShowing = false;
    super.dispose();
  }

  Future<void> _finish() async {
    // На всякий случай глушим нативный звонок: если экран закрыли системной
    // кнопкой «Назад», сервис иначе гудел бы до своего таймаута.
    try {
      const MethodChannel(
        'com.wetcorp.agysha/alarm_payload',
      ).invokeMethod('stopAlarmSound');
    } catch (_) {}
    if (!mounted) return;
    widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Alarm?>(
      future: _alarmFuture,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          // Данные ещё читаются: показываем нейтральный фон, без сплэша и
          // без мигания (первый кадр будильника должен быть спокойным).
          return const Scaffold(body: SizedBox.expand());
        }
        final alarm = snap.data;
        if (alarm == null) {
          // Будильник не найден по id (или ad-hoc) — всё равно показываем дефолтный WakeTaskScreen,
          // чтобы полноэкранный экран задачи ОБЯЗАТЕЛЬНО появился, и пользователь мог выключить будильник!
          return WakeTaskScreen(
            taskType: WakeUpTask.math,
            isTest: false,
            soundName: 'Default',
            onDismissed: _finish,
          );
        }
        return WakeTaskScreen(
          taskType: alarm.taskType,
          isTest: false,
          soundName: alarm.soundName,
          customSoundPath: alarm.customSoundPath,
          onDismissed: _finish,
        );
      },
    );
  }
}
