import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../utils/snackbar.dart';
import 'app_version.dart';
import 'notification_service.dart';
import 'prefs.dart';
import 'settings_service.dart';
import 'update_service.dart';

/// System update notifications and the manually requested Settings offer.
class UpdateNotice {
  UpdateNotice._();
  static final UpdateNotice instance = UpdateNotice._();

  /// Версия, о которой уже приходил баннер в шторке. Отдельный ключ: баннер
  /// и плашка в приложении живут своей жизнью — плашку могли показать раньше
  /// (например, до появления баннеров), и тогда выпуск всё равно должен один
  /// раз дойти до шторки.
  @visibleForTesting
  static const String notifiedVersionKey = 'update_notification_version';

  /// Версия, о которой баннер уже поставлен в очередь: защищает от двух
  /// баннеров, если проверки совпадут по времени.
  static String? _shadeQueued;

  /// Показывать ли баннер в шторке для версии [version].
  @visibleForTesting
  static bool shouldNotifyShade(String version) =>
      version.isNotEmpty &&
      globalPrefs.getString(notifiedVersionKey) != version;

  /// Баннер в системной шторке — один раз на выпуск.
  ///
  /// Плашку внутри приложения видно, только когда оно на экране; баннер
  /// остаётся в шторке и после сворачивания, поэтому о выпуске узнаёшь,
  /// даже если не смотрел на приложение в момент проверки.
  void _notifyShade(UpdateInfo info) {
    if (!SettingsService.readUpdateNotificationsEnabled()) return;
    if (_installing || !shouldNotifyShade(info.versionName)) return;
    if (_shadeQueued == info.versionName) return;
    _shadeQueued = info.versionName;
    // Отметку «баннер уже был» пишем только после того, как он реально
    // встал в шторку: иначе единственный сбой (нет разрешения, плагин ещё
    // не готов) навсегда глушил бы уведомления об этом выпуске.
    unawaited(() async {
      final shown = await NotificationService().showUpdateAvailable(
        info.versionName,
        release: info.toJson(),
        notes: info.notes,
        releaseName: info.releaseName,
      );
      if (shown) {
        await globalPrefs.setString(notifiedVersionKey, info.versionName);
      } else {
        _shadeQueued = null;
      }
    }());
  }

  /// Повторяет баннер в шторке по уже известному выпуску — без сети.
  ///
  /// Зачем: проверка ходит в сеть не чаще раза в час, а первый показ баннера
  /// мог не встать (разрешение на уведомления выдали позже, канал ещё был
  /// заблокирован в системе). Раньше повтор ждал следующей сетевой проверки —
  /// со стороны это «уведомление приходит через раз». Здесь мы просто
  /// пробуем ещё раз на каждом возврате в приложение и при заходе в
  /// настройки.
  Future<void> notifyShadeFromCache() async {
    // Кэш и отметку «баннер уже был» пишет фоновый изолят WorkManager.
    // Главный изолят держит SharedPreferences в памяти, поэтому без reload()
    // при возврате в приложение он видел старые значения и ставил второй
    // баннер о том же выпуске.
    try {
      await globalPrefs.reload();
    } catch (_) {}
    final cached = _resolveCached();
    if (cached != null) _notifyShade(cached);
  }

  /// Уже известный выпуск: свежий результат проверки или сохранённый, если
  /// проверка в этом процессе ещё не отвечала.
  ///
  /// Нужно действию «Обновить» из шторки: нажатие обязано сработать сразу,
  /// даже когда приложение только что поднялось и сети в этот момент нет.
  UpdateInfo? knownUpdate() => _resolveCached();

  /// Non-modal offer requested by the Update button in Settings.
  void showOffer(
    BuildContext context,
    UpdateInfo pending, {
    required VoidCallback onAction,
  }) {
    showBeautifulSnackBar(
      context,
      message:
          '${Translations.t('updateAvailable', context, 'Доступна свежая версия')}'
          ' · v${pending.versionName}',
      icon: Icons.system_update_rounded,
      groupKey: 'update',
      duration: const Duration(seconds: 8),
      actionLabel: Translations.t('updateNoticeAction', context, 'Обновить'),
      onAction: onAction,
    );
  }

  /// Что объявлять: свежий результат проверки, а если его нет — выпуск,
  /// найденный раньше и переживший перезапуск процесса.
  ///
  /// Проверка ходит в сеть не чаще раза в час, а приложение открывают куда
  /// чаще, и в новом процессе [pendingUpdate] пуст. Без этого запаса
  /// единственная неудачная попытка показа (плагин ещё не готов, канал
  /// заблокирован в системе, разрешение выдали позже) откладывала новость до
  /// следующей сетевой проверки — со стороны «уведомление приходит не всегда».
  ///
  /// Сохранённый выпуск сверяем с установленной версией по имени: после
  /// установки он устарел и всплывать не должен.
  UpdateInfo? _resolveCached() {
    final cached = UpdateService.cachedPendingUpdate();
    if (cached == null) return null;
    final cmp = UpdateService.compareVersionNames(
      cached.versionName,
      AppVersion.current,
    );
    return cmp > 0 ? cached : null;
  }

  /// Кнопка «Обновить» в шторке: скачивание стартует сразу, без плашки.
  ///
  /// Раньше действие баннера лишь открывало приложение с тем же payload, что
  /// и тап, — человек нажимал «Обновить», а попадал в список изменений и
  /// должен был искать установку руками. Теперь это тот же путь, что и
  /// кнопка на плашке, но без лишнего шага.
  Future<void> installFromNotification(UpdateInfo info) async {
    await installWithProgress(info);
  }

  /// Common transaction for settings, legacy notification actions and retries.
  Future<UpdateOutcome?> installWithProgress(UpdateInfo info) async {
    if (!kSelfUpdateEnabled) return null;
    // Нажатие может прийти двумя путями сразу (ответ плагина и отложенный
    // флаг натива на прошивках, где действие теряется). Вторая установка
    // поверх первой означала бы две загрузки одного APK. Но зависшая
    // загрузка не должна блокировать кнопку навсегда: через 12 минут
    // (дедлайн скачивания — 10) разрешаем новую попытку.
    if (_installing) {
      final at = _installingAt;
      if (at == null ||
          DateTime.now().difference(at) < const Duration(minutes: 12)) {
        return null;
      }
    }
    dismissBeautifulSnackBar(groupKey: 'update');
    _installing = true;
    _installingAt = DateTime.now();
    pendingUpdate.value = info;
    try {
      // A shade action may precede the startup check on a cold launch.
      unawaited(globalPrefs.setString(notifiedVersionKey, info.versionName));
      return await _install(info);
    } finally {
      _installing = false;
      _installingAt = null;
    }
  }

  bool _installing = false;
  DateTime? _installingAt;

  /// Весь ход загрузки и повторная попытка остаются в шторке.
  Future<UpdateOutcome> _install(UpdateInfo info) async {
    final notifications = NotificationService();
    // Replace the offer in place, including when Android keeps the shade open.
    unawaited(notifications.showUpdateDownloadProgress());
    var target = info;
    if (!UpdateService.hasValidSha256(target.sha256) ||
        target.downloadUrl.isEmpty) {
      try {
        await UpdateService.instance.silentDailyCheck(force: true);
      } catch (_) {}
      final fresh = pendingUpdate.value ?? knownUpdate();
      if (fresh != null && UpdateService.hasValidSha256(fresh.sha256)) {
        target = fresh;
      }
    }
    if (!UpdateService.hasValidSha256(target.sha256) ||
        target.downloadUrl.isEmpty) {
      await notifications.hideUpdateDownloadProgress();
      await notifications.showUpdateAvailable(
        target.versionName,
        errorKey: 'updateHashMissing',
      );
      return UpdateOutcome.downloadFailed;
    }
    UpdateOutcome outcome;
    try {
      outcome = await UpdateService.instance.downloadAndInstall(target);
    } catch (_) {
      outcome = UpdateOutcome.downloadFailed;
    } finally {
      await notifications.hideUpdateDownloadProgress();
    }
    final error = switch (outcome) {
      UpdateOutcome.installed => null,
      UpdateOutcome.downloadFailed => 'updateDownloadFailed',
      UpdateOutcome.permissionNeeded => 'updateAllowSource',
      UpdateOutcome.installFailed => 'updateInstallFailed',
    };
    if (error != null) {
      await notifications.showUpdateAvailable(
        target.versionName,
        release: target.toJson(),
        errorKey: error,
      );
    }
    return outcome;
  }
}
