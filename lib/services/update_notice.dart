import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../main.dart' show navigatorKey;
import '../utils/snackbar.dart';
import 'app_version.dart';
import 'notification_service.dart';
import 'prefs.dart';
import 'settings_service.dart';
import 'update_service.dart';

/// Уведомление «вышла новая версия» внутри приложения.
///
/// Тихая проверка ([UpdateService.silentDailyCheck]) наполняет
/// [pendingUpdate], но увидеть её можно только в Настройках — человек,
/// который туда не заходит, об обновлении не узнаёт вовсе. Здесь плашка
/// поверх текущего экрана: одно сообщение на версию, с кнопкой установки.
class UpdateNotice {
  UpdateNotice._();
  static final UpdateNotice instance = UpdateNotice._();

  /// Версия, о которой уже сообщили. Хранится, чтобы один и тот же выпуск
  /// не всплывал при каждом запуске: сообщаем один раз, дальше напоминает
  /// таблетка в Настройках.
  @visibleForTesting
  static const String shownVersionKey = 'update_notice_version';

  /// Версия, о которой уже приходил баннер в шторке. Отдельный ключ: баннер
  /// и плашка в приложении живут своей жизнью — плашку могли показать раньше
  /// (например, до появления баннеров), и тогда выпуск всё равно должен один
  /// раз дойти до шторки.
  @visibleForTesting
  static const String notifiedVersionKey = 'update_notification_version';

  static const Duration _contextWait = Duration(seconds: 10);
  static const Duration _contextPoll = Duration(milliseconds: 250);

  bool _announcing = false;

  /// Когда и о какой версии плашку показали принудительно ([announce] с
  /// `force`). Тап по баннеру приходит ДВУМЯ путями (плагин уведомлений и
  /// канал MainActivity), поэтому второй вызов в пределах пары секунд —
  /// это тот же тап, а не новое намерение пользователя.
  static String? _lastForceVersion;
  static DateTime? _lastForceAt;
  static const Duration _forceDedupeWindow = Duration(seconds: 3);

  /// Версия, о которой баннер уже поставлен в очередь: защищает от двух
  /// баннеров, если проверки совпадут по времени.
  static String? _shadeQueued;

  /// Сообщать ли о версии [version] (о ней ещё не сообщали).
  @visibleForTesting
  static bool shouldAnnounce(String version) =>
      version.isNotEmpty && globalPrefs.getString(shownVersionKey) != version;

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
    if (!shouldNotifyShade(info.versionName)) return;
    if (_shadeQueued == info.versionName) return;
    _shadeQueued = info.versionName;
    // Отметку «баннер уже был» пишем только после того, как он реально
    // встал в шторку: иначе единственный сбой (нет разрешения, плагин ещё
    // не готов) навсегда глушил бы уведомления об этом выпуске.
    unawaited(() async {
      final shown = await NotificationService().showUpdateAvailable(
        info.versionName,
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
    final cached = _resolve(null);
    if (cached != null) _notifyShade(cached);
  }

  /// Уже известный выпуск: свежий результат проверки или сохранённый, если
  /// проверка в этом процессе ещё не отвечала.
  ///
  /// Нужно действию «Обновить» из шторки: нажатие обязано сработать сразу,
  /// даже когда приложение только что поднялось и сети в этот момент нет.
  UpdateInfo? knownUpdate() => _resolve(null);

  /// Показывает плашку, если в [info] есть версия новее и о ней ещё не
  /// сообщали. Возвращает true, если плашка действительно показана.
  ///
  /// [context] нужен тестам; в приложении его берём из [navigatorKey].
  /// [force] показывает плашку и для уже объявленной версии — так тап по
  /// баннеру в шторке снова предлагает установку.
  Future<bool> announce(
    UpdateInfo? info, {
    BuildContext? context,
    bool force = false,
  }) async {
    final pending = _resolve(info);
    if (pending == null || !kSelfUpdateEnabled) return false;
    // Выключенные уведомления гасят и шторку, и плашку в приложении.
    // Таблетка «доступно обновление» в настройках остаётся: это статус,
    // а не всплывающее сообщение.
    if (!SettingsService.readUpdateNotificationsEnabled()) return false;
    _notifyShade(pending);
    if (force) {
      final now = DateTime.now();
      final last = _lastForceAt;
      if (_lastForceVersion == pending.versionName &&
          last != null &&
          now.difference(last) < _forceDedupeWindow) {
        return false;
      }
      _lastForceVersion = pending.versionName;
      _lastForceAt = now;
    }
    if (_announcing) return false;
    if (!force && !shouldAnnounce(pending.versionName)) return false;
    // Старт приложения: проверка обновлений стартует сразу после runApp, и
    // первый кадр ещё может не дать контекста для оверлея. Ждём его
    // ограниченно, а не бросаем уведомление.
    final target = context ?? await _waitForContext();
    if (target == null || !target.mounted) return false;
    _announcing = true;
    try {
      await globalPrefs.setString(shownVersionKey, pending.versionName);
      // Строка выше — await: контекст мог размонтироваться за это время.
      if (!target.mounted) return false;
      showBeautifulSnackBar(
        target,
        message:
            '${Translations.t('updateAvailable', target, 'Доступна свежая версия')}'
            ' · v${pending.versionName}',
        icon: Icons.system_update_rounded,
        groupKey: 'update',
        // Дольше обычного: это не «готово», а предложение действия.
        duration: const Duration(seconds: 8),
        actionLabel: Translations.t('updateNoticeAction', target, 'Обновить'),
        onAction: () => unawaited(_install(pending)),
      );
      return true;
    } finally {
      _announcing = false;
    }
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
  UpdateInfo? _resolve(UpdateInfo? info) {
    if (info != null) return info;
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
    if (!kSelfUpdateEnabled) return;
    // Нажатие может прийти двумя путями сразу (ответ плагина и отложенный
    // флаг натива на прошивках, где действие теряется). Вторая установка
    // поверх первой означала бы две загрузки одного APK. Но зависшая
    // загрузка не должна блокировать кнопку навсегда: через 12 минут
    // (дедлайн скачивания — 10) разрешаем новую попытку.
    if (_installing) {
      final at = _installingAt;
      if (at == null ||
          DateTime.now().difference(at) < const Duration(minutes: 12)) {
        return;
      }
    }
    _installing = true;
    _installingAt = DateTime.now();
    pendingUpdate.value = info;
    try {
      await _install(info);
    } finally {
      _installing = false;
      _installingAt = null;
    }
  }

  bool _installing = false;
  DateTime? _installingAt;

  /// Возвращает баннер в шторку, если установка сорвалась.
  ///
  /// Кнопка «Обновить» закрывает уведомление до скачивания. Раньше при
  /// ошибке оно исчезало навсегда: человек видел, что «нажал — и ничего»,
  /// без баннера и без возможности повторить. Теперь неудача возвращает
  /// ту же строку с той же версией.
  void _restoreShade(UpdateInfo info) {
    if (!SettingsService.readUpdateNotificationsEnabled()) return;
    unawaited(
      NotificationService().showUpdateAvailable(
        info.versionName,
        notes: info.notes,
        releaseName: info.releaseName,
      ),
    );
  }

  /// Скачивает и ставит обновление по тапу на плашке.
  ///
  /// Загрузка и установка живут в [UpdateService] и переживают смену
  /// экрана: плашка лишь запускает их и показывает итог.
  Future<void> _install(UpdateInfo info) async {
    // Баннер «доступна свежая версия» уже врёт: версия ставится сейчас.
    // Действие «Обновить» в шторке закрывает его само, но не на всех
    // прошивках — а пока он висит, человек видит ДВЕ строки об одном
    // обновлении. Снимаем явно.
    unawaited(NotificationService().hideUpdateNotification());
    dismissBeautifulSnackBar(groupKey: 'update');
    // Контекст здесь больше НЕ условие запуска. Приложение, поднятое из
    // шторки, первые секунды живёт без готового оверлея (сплэш, PIN), и
    // прежний `return` на пустом контексте бросал нажатие «Обновить» молча:
    // ни загрузки, ни ошибки. Плашки — украшение, загрузка — работа.
    final context = navigatorKey.currentContext;
    // Кэш мог сохраниться от старой проверки без digest (или с пустым URL).
    // Раньше такой выпуск сразу отменялся, и кнопка «Обновить» молчала,
    // хотя свежий ответ API уже содержит SHA-256. Перечитываем выпуск один
    // раз, прежде чем показывать ошибку.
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
    if (!UpdateService.hasValidSha256(target.sha256)) {
      _restoreShade(target);
      if (context != null && context.mounted) {
        _toast(
          context,
          Translations.t(
            'updateHashMissing',
            context,
            'У релиза нет корректного SHA-256. Установка отменена.',
          ),
          icon: Icons.error_outline,
          iconColor: Colors.redAccent,
        );
      }
      return;
    }
    if (context != null && context.mounted) {
      _toast(
        context,
        Translations.t('updateDownloading', context, 'Скачиваю обновление…'),
        icon: Icons.downloading_rounded,
      );
    }
    // Живой прогресс: плашка в приложении и отдельная строка в шторке.
    // Шторка важна именно для запуска из уведомления — приложение может
    // уйти в фон, и тогда «ничего не происходит» читалось бы как сломанная
    // кнопка, хотя APK уже качается.
    final progress = UpdateService.downloadProgress;
    var lastPercent = -1;
    void onProgress() {
      final pct = (progress.value * 100).round();
      if (pct <= 0 || pct == lastPercent) return;
      lastPercent = pct;
      unawaited(
        NotificationService().showUpdateDownloadProgress(progress.value),
      );
      final ctx = navigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      updateBeautifulSnackBar(
        '${Translations.t('updateDownloading', ctx, 'Скачиваю обновление…')} $pct%',
        icon: Icons.downloading_rounded,
      );
    }

    progress.addListener(onProgress);
    unawaited(NotificationService().showUpdateDownloadProgress(progress.value));
    UpdateOutcome outcome;
    try {
      outcome = await UpdateService.instance.downloadAndInstall(target);
    } catch (_) {
      outcome = UpdateOutcome.downloadFailed;
    } finally {
      progress.removeListener(onProgress);
      unawaited(NotificationService().hideUpdateDownloadProgress());
    }
    final after = navigatorKey.currentContext;
    if (after == null || !after.mounted) return;
    switch (outcome) {
      case UpdateOutcome.installed:
        // Итог установки уже озвучивает общий слушатель в main.dart.
        break;
      case UpdateOutcome.downloadFailed:
        _restoreShade(target);
        _toast(
          after,
          Translations.t(
            'updateDownloadFailed',
            after,
            'Не удалось скачать обновление',
          ),
          icon: Icons.error_outline,
          iconColor: Colors.redAccent,
        );
      case UpdateOutcome.permissionNeeded:
        _restoreShade(target);
        _toast(
          after,
          Translations.t(
            'updateAllowSource',
            after,
            'Разрешите установку из этого источника и нажмите снова',
          ),
          icon: Icons.info_outline,
        );
      case UpdateOutcome.installFailed:
        _restoreShade(target);
        _toast(
          after,
          Translations.t(
            'updateInstallFailed',
            after,
            'Не удалось запустить установку',
          ),
          icon: Icons.error_outline,
          iconColor: Colors.redAccent,
        );
    }
  }

  void _toast(
    BuildContext context,
    String message, {
    IconData icon = Icons.downloading_rounded,
    Color? iconColor,
  }) {
    showBeautifulSnackBar(
      context,
      message: message,
      icon: icon,
      iconColor: iconColor,
      groupKey: 'update',
      duration: const Duration(seconds: 4),
    );
  }

  /// Контекст для оверлея: сразу после `runApp` его ещё нет.
  Future<BuildContext?> _waitForContext() async {
    final startedAt = DateTime.now();
    while (true) {
      final context = navigatorKey.currentContext;
      if (context != null && context.mounted) return context;
      if (DateTime.now().difference(startedAt) > _contextWait) return null;
      await Future<void>.delayed(_contextPoll);
    }
  }

  /// Забыть, о какой версии уже сообщали (для тестов).
  @visibleForTesting
  static Future<void> resetForTesting() async {
    await globalPrefs.remove(shownVersionKey);
  }
}
