import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:workmanager/workmanager.dart';

import 'app_version.dart';
import 'notification_service.dart';
import 'prefs.dart';
import 'settings_service.dart';
import 'update_service.dart';
import 'wallet_receipts.dart';

/// Фоновая проверка релизов через WorkManager.
///
/// В приложении проверка идёт только на старте и при возврате из фона: если
/// человек неделю не открывает Agysha, о новом выпуске он не узнает. Здесь
/// Android сам будит приложение по расписанию, сверяет последний
/// релиз с установленной версией и кладёт баннер в шторку — без запуска UI.
const String kBackgroundUpdateTask = 'agysha.update_check';

/// Уникальное имя периодической задачи. Регистрируется с политикой `update`:
/// повторная регистрация переписывает расписание, а не оставляет старую
/// частоту навсегда.
const String kBackgroundUpdateUniqueName = 'agysha.update_check.periodic';

/// Разовый «догоняющий» прогон после запуска приложения: периодическая задача
/// может ждать следующего окна, а новость о выпуске нужна сразу.
const String kBackgroundUpdateCatchUpName = 'agysha.update_check.catch_up';

/// Минимальный интервал WorkManager. В Doze Android может отложить запуск.
const Duration kBackgroundUpdateInterval = Duration(minutes: 15);

/// Разовая проверка после старта при наличии сети.
const Duration kBackgroundUpdateCatchUpDelay = Duration(minutes: 2);

/// Ключи, которые основной изолят кладёт в prefs для фонового работника:
/// в фоне нет доступа к нативному каналу `appInfo`, поэтому версия и ABI
/// кэшируются при каждом запуске приложения.
const String kAppVersionCodeKey = 'app_version_code';
const String kAppVersionNameKey = 'app_version_name';
const String kAppAbiKey = 'app_abi';

/// Должен совпадать с [UpdateNotice.notifiedVersionKey]: один ключ — один
/// баннер на выпуск. Дублируем литерал, чтобы фоновый изолят не тянул
/// `update_notice.dart` (он импортирует `main.dart`). Совпадение держит
/// `test/background_update_check_test.dart`.
const String kNotifiedVersionKey = 'update_notification_version';

/// Точка входа фонового изолята. Должна быть функцией верхнего уровня с
/// аннотацией `vm:entry-point`, иначе дерево встряхивания вырежет её из
/// релизной сборки.
@pragma('vm:entry-point')
void backgroundUpdateDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task == 'agysha.wallet.receipts') {
      try {
        DartPluginRegistrant.ensureInitialized();
        await initPrefs();
        await backgroundReceipts();
      } catch (_) {
        return false;
      }
      return true;
    }
    if (!kSelfUpdateEnabled || task != kBackgroundUpdateTask) return true;
    try {
      DartPluginRegistrant.ensureInitialized();
      await initPrefs();
      await runBackgroundUpdateCheck();
    } catch (error, stack) {
      // false просит WorkManager повторить запуск после сбоя инициализации.
      debugPrint('background update check failed: $error\n$stack');
      return false;
    }
    return true;
  });
}

/// Периодическая и догоняющая задачи могут совпасть по времени: второй
/// прогон в этом же изоляте ничего не выигрывает, а два баннера подряд
/// поставить может.
bool _checkInFlight = false;

/// Один прогон проверки: сравнить релиз с установленной версией и, если
/// выпуск новее, поставить баннер в шторку.
///
/// Возвращает `true`, если баннер действительно поставлен. Отметку «уже
/// сообщили» пишем ТОЛЬКО тогда: при запрещённых уведомлениях или сбое
/// плагина выпуск остаётся неотмеченным и дойдёт в следующий раз.
///
/// [find] и [notify] подменяются в тестах: настоящая проверка ходит в сеть
/// и в плагин уведомлений, а нам нужно проверить именно решение «сообщать
/// или нет» и запись отметки.
@visibleForTesting
Future<bool> runBackgroundUpdateCheck({
  Future<UpdateInfo?> Function()? find,
  Future<bool> Function(UpdateInfo info)? notify,
}) async {
  // Тумблер в настройках: человек попросил не беспокоить. Проверку версии
  // в приложении это не выключает — только баннер в шторке.
  if (!SettingsService.readUpdateNotificationsEnabled()) return false;
  if (_checkInFlight) return false;
  _checkInFlight = true;
  try {
    UpdateInfo? info;
    try {
      info = await (find ?? findBackgroundUpdate)();
    } catch (error) {
      // Нет сети, таймаут, 403 rate limit GitHub — это НЕ «обновления нет».
      // Выпуск остаётся неотмеченным, следующий прогон попробует снова.
      debugPrint('background update fetch failed: $error');
      return false;
    }
    if (info == null) return false;
    // Выпуск запоминаем раньше баннера: если он не встанет (плагин в фоне
    // не поднялся), приложение повторит показ при следующем запуске.
    await UpdateService.savePendingCache(info);
    if (globalPrefs.getString(kNotifiedVersionKey) == info.versionName) {
      return false;
    }
    final shown = await (notify ?? _showShadeNotification)(info);
    if (shown) {
      await globalPrefs.setString(kNotifiedVersionKey, info.versionName);
    }
    return shown;
  } finally {
    _checkInFlight = false;
  }
}

/// Баннер в шторку о [info]: версия, название выпуска и краткое описание.
Future<bool> _showShadeNotification(UpdateInfo info) async {
  try {
    return await NotificationService().showUpdateAvailable(
      info.versionName,
      notes: info.notes,
      releaseName: info.releaseName,
      background: true,
    );
  } catch (error) {
    // Сбой плагина в фоне не должен валить задачу WorkManager: выпуск
    // просто останется неотмеченным.
    debugPrint('background update notify failed: $error');
    return false;
  }
}

/// Сверяет релиз с версией APK, даже если кеш ещё не заполнен.
@visibleForTesting
Future<UpdateInfo?> findBackgroundUpdate({
  Future<UpdateInfo?> Function(String abi, int code, String name)? check,
}) async {
  // A worker can start after an APK upgrade before the first Activity.
  final cached = globalPrefs.getString(kAppVersionNameKey);
  final name =
      cached != null &&
          UpdateService.compareVersionNames(cached, kAppVersion) > 0
      ? cached
      : kAppVersion;
  final code = globalPrefs.getInt(kAppVersionCodeKey) ?? 0;
  final abi = globalPrefs.getString(kAppAbiKey) ?? '';
  if (check != null) return check(abi, code, name);
  return UpdateService.instance.check(
    abi: abi,
    currentVersionCode: code,
    currentVersionName: name,
  );
}

Future<void>? _dispatcherReady;
Future<void> scheduleWalletReceipts() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  await initializeBackgroundUpdates();
  const task = 'agysha.wallet.receipts';
  await Workmanager().registerPeriodicTask(
    task,
    task,
    frequency: const Duration(minutes: 15),
    initialDelay: const Duration(minutes: 15),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}

Future<void> initializeBackgroundUpdates() async {
  if (kIsWeb) return;
  try {
    await (_dispatcherReady ??= Workmanager().initialize(
      backgroundUpdateDispatcher,
    ));
  } catch (error) {
    _dispatcherReady = null;
    debugPrint('background update init failed: $error');
  }
}

/// Приводит расписание в соответствие с тумблером «уведомления об
/// обновлениях».
///
/// Задача WorkManager сама по себе не знает про тумблер: `runBackgroundUpdateCheck`
/// выходит на первой строке, но система всё равно будит процесс (а после
/// перезагрузки — и устройство) ради проверки, которая заведомо
/// ничего не сделает. Поэтому при выключенных уведомлениях расписание
/// снимается, а не «висит вхолостую».
///
/// [enabled], [register] и [cancel] подменяются в тестах: настоящий вызов
/// идёт в плагин WorkManager, а проверить нужно само решение «ставить или
/// снимать», в том числе на веб-сборке.
Future<void> syncBackgroundUpdateRegistration({
  bool? enabled,
  Future<void> Function()? register,
  Future<void> Function(String uniqueName)? cancel,
}) async {
  if (kIsWeb) return;
  final on = enabled ?? SettingsService.readUpdateNotificationsEnabled();
  if (!on) {
    try {
      await initializeBackgroundUpdates();
      final stop =
          cancel ?? (String name) => Workmanager().cancelByUniqueName(name);
      await stop(kBackgroundUpdateUniqueName);
      await stop(kBackgroundUpdateCatchUpName);
    } catch (error) {
      debugPrint('background update cancel failed: $error');
    }
    return;
  }
  if (register != null) {
    await register();
    return;
  }
  await registerBackgroundUpdateCheck();
}

/// Регистрирует периодическую задачу. Вызывается из основного изолята после
/// того, как версия и ABI сохранены в prefs.
///
/// Ошибки не пробрасываем: на сборках без WorkManager (например, десктоп)
/// приложение обязано открыться, а проверка на старте всё равно работает.
Future<void> registerBackgroundUpdateCheck() async {
  if (kIsWeb) return;
  try {
    var native = false;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        native =
            await const MethodChannel(
              'com.wetcorp.agysha/updater',
            ).invokeMethod<bool>('scheduleReleaseCheck') ??
            false;
      } on Exception catch (error) {
        debugPrint('Native update schedule unavailable: $error');
      }
    }
    // Android schedules both jobs under the same unique names. A second
    // headless Flutter job cannot attach the native download action.
    if (native) return;
    await initializeBackgroundUpdates();
    await Workmanager().registerPeriodicTask(
      kBackgroundUpdateUniqueName,
      kBackgroundUpdateTask,
      frequency: kBackgroundUpdateInterval,
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
    await Workmanager().registerOneOffTask(
      kBackgroundUpdateCatchUpName,
      kBackgroundUpdateTask,
      initialDelay: kBackgroundUpdateCatchUpDelay,
      constraints: Constraints(networkType: NetworkType.connected),
      // Не сдвигать уже запланированную проверку при каждом запуске.
      existingWorkPolicy: ExistingWorkPolicy.keep,
    );
  } catch (error) {
    debugPrint('background update registration failed: $error');
  }
}
