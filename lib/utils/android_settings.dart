import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';

import '../services/prefs.dart';

const _package = 'com.wetcorp.agysha';

// Канал проверки полноэкранных уведомлений (поверх блокировки).
const _fullscreenChannel = MethodChannel('com.wetcorp.agysha/fullscreen');

// Системные экраны (батарея) — нативная цепочка интентов, см. MainActivity.
const _systemSettingsChannel = MethodChannel(
  'com.wetcorp.agysha/system_settings',
);

/// Проверяет, выдано ли уже разрешение полноэкранных уведомлений
/// (full-screen notifications / поверх блокировки).
/// API 34+: NotificationManager.canUseFullScreenIntent().
/// Старые API / MIUI: Settings.canDrawOverlays() (SYSTEM_ALERT_WINDOW).
/// Если проверить не удалось — возвращаем false, чтобы настройки
/// открылись (консервативное поведение, как раньше).
Future<bool> canUseFullScreenIntent() async {
  if (!_isAndroid) return true;
  try {
    final ok = await _fullscreenChannel.invokeMethod<bool>(
      'canUseFullScreenIntent',
    );
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

/// То же самое, но с честным «не знаю»: `null` означает, что спросить ОС
/// не удалось (канал ещё не готов, плагин не ответил). Такой ответ нельзя
/// трактовать как «право отозвано» — иначе одно неудачное чтение на старте
/// навсегда записывало приложению «разрешение отрублено», хотя в системе оно
/// выдано.
Future<bool?> probeFullScreenIntent() async {
  if (!_isAndroid) return true;
  try {
    return await _fullscreenChannel.invokeMethod<bool>(
      'canUseFullScreenIntent',
    );
  } catch (_) {
    return null;
  }
}

/// Историческая заглушка: раньше по PIN включалось размытие содержимого
/// в «недавных» (снимок + оверлей на стороне Flutter, FLAG_SECURE не
/// ставился). Размытие удалено — функция оставлена пустой, чтобы вызовы
/// из settings_screen не ломались.
Future<void> setSecureWindow(bool secure) async {}

/// defaultTargetPlatform не бросает на web, в отличие от dart:io Platform,
/// поэтому проверка безопасна на всех платформах.
bool get _isAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Открывает НАСТРОЙКИ УВЕДОМЛЕНИЙ именно этого приложения
/// (НЕ батарею!). Используется, когда пользователю нужно включить
/// уведомления — например из диагностики «Тест уведомления».
Future<bool> openNotificationSettingsAndroid() async {
  if (!_isAndroid) return false;
  // Системный экран открыт — PIN-размытие в «недавних» не показываем,
  // чтобы оно не «прыгало» при переходе к системным настройкам.
  systemUiActive = true;
  final n = [Flag.FLAG_ACTIVITY_NEW_TASK];

  try {
    await AndroidIntent(
      action: 'android.settings.APP_NOTIFICATION_SETTINGS',
      arguments: <String, dynamic>{
        'android.provider.extra.APP_PACKAGE': _package,
      },
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  try {
    await AndroidIntent(
      action: 'android.settings.APPLICATION_DETAILS_SETTINGS',
      data: 'package:$_package',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  systemUiActive = false; // ни один интент не открылся — снимаем пометку
  return false;
}

/// Opens battery optimization settings.
///
/// Сначала нативная цепочка (`system_settings`): системный диалог → родные
/// страницы realme/ColorOS → общий список «Оптимизация батареи» → карточка
/// приложения. `android_intent_plus` остаётся фолбэком на случай, если канал
/// не зарегистрирован (например, старая сборка).
Future<bool> openAppSettingsAndroid() async {
  if (!_isAndroid) return false;
  systemUiActive = true;
  try {
    final opened = await _systemSettingsChannel.invokeMethod<String>(
      'openBatterySettings',
    );
    if (opened != null && opened != 'failed') return true;
  } catch (_) {}

  final n = [Flag.FLAG_ACTIVITY_NEW_TASK];

  try {
    await AndroidIntent(
      action: 'android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  try {
    await AndroidIntent(
      action: 'android.settings.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
      data: 'package:$_package',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  try {
    await AndroidIntent(
      action: 'android.settings.APP_NOTIFICATION_SETTINGS',
      arguments: <String, dynamic>{
        'android.provider.extra.APP_PACKAGE': _package,
      },
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  try {
    await AndroidIntent(
      action: 'android.settings.APPLICATION_DETAILS_SETTINGS',
      data: 'package:$_package',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  systemUiActive = false;
  return false;
}

/// Try vendor launch managers. The generic app info page has no such switch.
Future<bool> openAutostartSettings() async {
  if (!_isAndroid) return false;
  systemUiActive = true;
  final n = [Flag.FLAG_ACTIVITY_NEW_TASK];

  for (final (package, component) in const [
    ('com.oplus.battery', 'com.oplus.startupapp.view.StartupAppListActivity'),
    (
      'com.coloros.safecenter',
      'com.coloros.safecenter.permission.startup.StartupAppListActivity',
    ),
    (
      'com.coloros.safecenter',
      'com.coloros.safecenter.startupapp.StartupAppListActivity',
    ),
    (
      'com.oppo.safe',
      'com.oppo.safe.permission.startup.StartupAppListActivity',
    ),
    (
      'com.vivo.permissionmanager',
      'com.vivo.permissionmanager.activity.BgStartUpManagerActivity',
    ),
  ]) {
    try {
      await AndroidIntent(
        action: 'android.intent.action.MAIN',
        package: package,
        componentName: component,
        flags: n,
      ).launch();
      return true;
    } catch (_) {
      // Vendor activity missing or private on this firmware.
    }
  }

  try {
    await AndroidIntent(
      action: 'miui.intent.action.OP_AUTO_START',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  try {
    await AndroidIntent(
      action: 'android.intent.action.MAIN',
      package: 'com.miui.securitycenter',
      componentName:
          'com.miui.permcenter.autostart.AutoStartManagementActivity',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  try {
    await AndroidIntent(
      action: 'android.intent.action.MAIN',
      package: 'com.huawei.systemmanager',
      componentName:
          'com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  systemUiActive = false;
  return false;
}

/// Opens "Full-screen notifications" settings for MIUI / HyperOS.
/// This is the key setting that allows fullScreenIntent to work.
///
/// С Android 14 (API 34) это право (app-op USE_FULL_SCREEN_INTENT) переехало
/// на ОТДЕЛЬНЫЙ системный экран «Специальный доступ → Уведомления с
/// полноэкранным показом»: ни в MIUI-редакторе разрешений, ни на обычном
/// экране уведомлений его тумблера больше нет. Поэтому первым шагом просим
/// нативный код открыть именно его, а цепочку ниже оставляем как fallback.
Future<bool> openFullScreenNotifSettings() async {
  if (!_isAndroid) return false;
  systemUiActive = true;
  final n = [Flag.FLAG_ACTIVITY_NEW_TASK];

  // 0. Android 14+: прямой экран выдачи USE_FULL_SCREEN_INTENT.
  try {
    final opened = await _fullscreenChannel.invokeMethod<bool>(
      'openGrantSettings',
    );
    if (opened ?? false) return true;
  } catch (_) {}

  // MIUI: Settings → Apps → [App] → Permissions → Full-screen notifications.
  try {
    await AndroidIntent(
      action: 'miui.intent.action.APP_PERM_EDITOR',
      package: 'com.miui.securitycenter',
      componentName:
          'com.miui.permcenter.permissions.PermissionsEditorActivity',
      arguments: <String, dynamic>{'extra_pkgname': _package},
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  // MIUI: Settings → Apps → [App] → Permissions → Show pop-up windows.
  try {
    await AndroidIntent(
      action: 'miui.intent.action.APP_PERM_EDITOR',
      package: 'com.miui.securitycenter',
      componentName:
          'com.miui.permcenter.permissions.PermissionsEditorActivity',
      arguments: <String, dynamic>{
        'extra_pkgname': _package,
        'extra_permission': 'android.permission.SYSTEM_ALERT_WINDOW',
      },
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  // Standard Android: notification settings.
  try {
    await AndroidIntent(
      action: 'android.settings.APP_NOTIFICATION_SETTINGS',
      arguments: <String, dynamic>{
        'android.provider.extra.APP_PACKAGE': _package,
      },
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  // Fallback: app info → notifications.
  try {
    await AndroidIntent(
      action: 'android.settings.APPLICATION_DETAILS_SETTINGS',
      data: 'package:$_package',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  systemUiActive = false;
  return false;
}

/// Opens "Display over other apps" permission.
Future<bool> openOverlaySettings() async {
  if (!_isAndroid) return false;
  systemUiActive = true;
  final n = [Flag.FLAG_ACTIVITY_NEW_TASK];

  try {
    await AndroidIntent(
      action: 'android.settings.MANAGE_OVERLAY_PERMISSION',
      data: 'package:$_package',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  systemUiActive = false;
  return false;
}

/// Открывает настройки точных будильников ДЛЯ ЭТОГО ПРИЛОЖЕНИЯ.
///
/// Цепочка fallback (по приоритету):
///   1. android.settings.REQUEST_SCHEDULE_EXACT_ALARM (API 31+) с
///      data: 'package:com.wetcorp.agysha' — системный экран
///      «Будильники и напоминания» именно для нашего приложения.
///      Если пользователь уже отказал и permission denied — система
///      молча не откроет диалог; в этом случае идём дальше.
///   2. android.settings.APP_NOTIFICATION_SETTINGS с
///      android.provider.extra.APP_PACKAGE = наш пакет — это экран
///      уведомлений именно нашего приложения (там есть отдельный
///      подраздел «Будильники и напоминания»). Открывается НА Android
///      8+ надёжно, даже если первый шаг провалился.
///   3. android.settings.APPLICATION_DETAILS_SETTINGS с
///      data: 'package:com.wetcorp.agysha' — ГАРАНТИРОВАННЫЙ финальный
///      fallback: открывает детали именно нашего приложения, не общий
///      список. Если ни один из верхних шагов не сработал — пользователь
///      хотя бы увидит карточку приложения в системных настройках.
///
/// Возвращает true, если удалось запустить хотя бы один из интентов —
/// тогда _askedAtKey можно безопасно проставлять. false — если всё
/// провалилось (тогда НЕ ставим метку, чтобы следующая попытка снова
/// попробовала открыть настройки).
Future<bool> openExactAlarmSettings() async {
  if (!_isAndroid) return false;
  systemUiActive = true;
  final n = [Flag.FLAG_ACTIVITY_NEW_TASK];

  // 1. Системный экран точных будильников именно для нашего пакета.
  //    Пробуем с data package — на Xiaomi/Redmi/HyperOS это часто
  //    единственный способ открыть переключатель для конкретного приложения.
  try {
    await AndroidIntent(
      action: 'android.settings.REQUEST_SCHEDULE_EXACT_ALARM',
      data: 'package:$_package',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  // 1b. Без data (AOSP), если с data не сработало.
  try {
    await AndroidIntent(
      action: 'android.settings.REQUEST_SCHEDULE_EXACT_ALARM',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  // 1c. Xiaomi/HyperOS: редактор разрешений приложения.
  try {
    await AndroidIntent(
      action: 'miui.intent.action.APP_PERM_EDITOR',
      package: 'com.miui.securitycenter',
      componentName:
          'com.miui.permcenter.permissions.PermissionsEditorActivity',
      arguments: <String, dynamic>{
        'extra_pkgname': _package,
        'extra_permission': 'android.permission.SCHEDULE_EXACT_ALARM',
      },
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  // 2. Настройки уведомлений именно нашего приложения.
  //    Здесь по Android 8+ всегда корректно открывается per-app экран,
  //    в котором есть подраздел «Будильники и напоминания».
  try {
    await AndroidIntent(
      action: 'android.settings.APP_NOTIFICATION_SETTINGS',
      arguments: <String, dynamic>{
        'android.provider.extra.APP_PACKAGE': _package,
      },
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  // 3. Детальные настройки приложения — ГАРАНТИРОВАННЫЙ fallback: точно
  //    откроется наша карточка приложения в системных настройках, а не
  //    какой-либо общий список.
  try {
    await AndroidIntent(
      action: 'android.settings.APPLICATION_DETAILS_SETTINGS',
      data: 'package:$_package',
      flags: n,
    ).launch();
    return true;
  } catch (_) {}

  systemUiActive = false;
  return false;
}

/// Добавляет плитку «Ада» в быстрые настройки Android 13+.
///
/// Система показывает свой диалог добавления; возвращаем `true`, только
/// если плитка действительно появилась (или уже была). На старых версиях
/// и прошивках без поддержки — `false`: пользователь добавит вручную.
Future<bool> requestAdaQuickTile() async {
  if (!_isAndroid) return false;
  try {
    return await const MethodChannel('com.wetcorp.agysha/alarm_payload')
            .invokeMethod<bool>('requestAdaQuickTile') ??
        false;
  } catch (_) {
    return false;
  }
}
