import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
import '../utils/swallow.dart';

/// Информация о собственной сборке — версия из Android-манифеста.
class InstalledAppInfo {
  const InstalledAppInfo({
    required this.versionCode,
    required this.versionName,
  });

  final int versionCode;
  final String versionName;
}

/// Итог установки из нативного канала (значения `PackageInstaller.STATUS_*`).
///
/// Обновление ставит обычный системный установщик, поэтому натив этот итог
/// больше не присылает: поток [Installer.outcomes] оставлен ради формы
/// интерфейса и обычно пуст. Разбор статусов сохранён — старые сборки и
/// тестовые швы продолжают им пользоваться.
class InstallOutcome {
  const InstallOutcome({required this.status, this.message});

  final int status;
  final String? message;

  /// Установка прошла — приложение обновилось.
  bool get isSuccess => status == 0;

  /// Пользователь отказался от установки (закрыл системный экран).
  bool get isAborted => status == 3;

  /// Система заблокировала установку (политика, Play Protect и т. п.).
  bool get isBlocked => status == 2;

  /// Любой провал, кроме «пользователь передумал»: показываем как ошибку.
  bool get isFailure => !isSuccess && !isAborted;
}

/// Тонкая обёртка над нативным каналом `com.wetcorp.agysha/updater`.
///
/// Канал умеет ровно то, что нельзя сделать в Dart без лишних зависимостей:
///  * отдать versionCode/versionName установленного APK;
///  * отдать ABI устройства (какой APK качать из релиза);
///  * проверить и запустить установку скачанного APK обычным системным
///    установщиком (`Intent.ACTION_VIEW` через FileProvider — см.
///    MainActivity.installWithSystemInstaller);
///  * отдать придержанный итог установки, если он есть (`consumeInstallResult`;
///    при обычном системном установщике итог приходит от самой системы, так что
///    метод обычно отдаёт `null` — оставлен ради формы канала).
class Installer {
  Installer._();

  static const MethodChannel _channel = MethodChannel(
    'com.wetcorp.agysha/updater',
  );

  static bool get _supported =>
      debugForceSupported || (!kIsWeb && Platform.isAndroid);

  /// Тестовый шов: в юнит-тестах нет Android, поэтому `_supported` иначе
  /// всегда false, и весь путь приёма итога установки остаётся непокрытым.
  @visibleForTesting
  static bool debugForceSupported = false;

  /// Тестовый шов: сбрасывает состояние между тестами (слушатель, поток).
  @visibleForTesting
  static void resetForTesting() {
    _listening = false;
    debugForceSupported = false;
    _outcomes = StreamController<InstallOutcome>.broadcast();
  }

  /// Поток итогов установки. Натив отдаёт их двумя путями: push-вызовом
  /// `onInstallResult` (приложение на экране) и pull-методом
  /// `consumeInstallResult` (процесс перезапустился после установки) —
  /// здесь оба сливаются в один поток для интерфейса.
  static StreamController<InstallOutcome> _outcomes =
      StreamController<InstallOutcome>.broadcast();

  static bool _listening = false;

  static Stream<InstallOutcome> get outcomes => _outcomes.stream;

  /// Начинает слушать итоги установки. Идемпотентно: повторный вызов ничего
  /// не делает. Первым делом забирает придержанный результат — он мог
  /// появиться до подписки (см. UpdaterBridge.consume на нативной стороне).
  static void listen() {
    if (_listening || !_supported) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onInstallResult') {
        _emit(_parse(call.arguments));
      }
    });
    // Не ждём ответа — если он есть, придёт тем же потоком.
    unawaited(consumePending());
  }

  /// Забирает придержанный нативной стороной результат (если был).
  static Future<void> consumePending() async {
    if (!_supported) return;
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>(
        'consumeInstallResult',
      );
      if (map != null) _emit(_parse(map));
    } catch (error, stack) {
      // Итог установки неизвестен — не выдумываем «успех».
      swallow('installer: consume install result', error, stack);
    }
  }

  static InstallOutcome? _parse(dynamic raw) {
    if (raw is! Map) return null;
    final status = (raw['status'] as num?)?.toInt();
    if (status == null) return null;
    return InstallOutcome(status: status, message: raw['message'] as String?);
  }

  static void _emit(InstallOutcome? outcome) {
    if (outcome == null || _outcomes.isClosed) return;
    _outcomes.add(outcome);
  }

  /// Версия установленного приложения. На не-Android — null.
  static Future<InstalledAppInfo?> appInfo() async {
    if (!_supported) return null;
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('appInfo');
      if (map == null) return null;
      return InstalledAppInfo(
        versionCode: (map['versionCode'] as num?)?.toInt() ?? 0,
        versionName: map['versionName'] as String? ?? '0',
      );
    } catch (_) {
      return null;
    }
  }

  /// ABI устройства, например `arm64-v8a`. По нему выбирается APK релиза.
  static Future<String> supportedAbi() async {
    if (!_supported) return 'arm64-v8a';
    try {
      return await _channel.invokeMethod<String>('supportedAbi') ?? 'arm64-v8a';
    } catch (_) {
      return 'arm64-v8a';
    }
  }

  /// Разрешена ли установка приложений из этого источника (Android 8+).
  static Future<bool> canInstall() async {
    if (!_supported) return true;
    try {
      return await _channel.invokeMethod<bool>('canInstall') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Открывает системные настройки «Установка неизвестных приложений».
  static Future<void> openInstallSettings() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('openInstallSettings');
    } catch (_) {}
  }

  /// Открывает экран Play Protect / «Безопасность»: там пользователь видит
  /// вердикт по приложению и может его переопределить, когда система
  /// заблокировала самообновление.
  static Future<void> openPlayProtectSettings() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('openPlayProtectSettings');
    } catch (_) {}
  }

  /// Состояние фоновой загрузки обновления системным менеджером.
  ///
  /// `status`: `none` | `started` | `running` | `done` | `failed`;
  /// `progress` — доля 0..1 (для `running`), `path` — готовый APK,
  /// `sha256` — хеш, с которым загрузка начиналась.
  static Future<Map<String, dynamic>?> nativeDownloadStatus() async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMapMethod<String, dynamic>('downloadStatus')
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      return null;
    }
  }

  /// Начинает скачивание обновления системным DownloadManager.
  ///
  /// В отличие от загрузки внутри Dart-изолята, она продолжается, когда
  /// приложение свернули или система выгрузила процесс: менеджер загрузок
  /// работает в своей службе Android.
  static Future<Map<String, dynamic>?> startNativeDownload({
    required String url,
    required String fileName,
    required String title,
    String? sha256,
  }) async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMapMethod<String, dynamic>('startDownload', {
        'url': url,
        'fileName': fileName,
        'title': title,
        'sha256': sha256,
      }).timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  /// Останавливает фоновую загрузку обновления (если она была).
  static Future<void> cancelNativeDownload() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('cancelDownload')
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  /// Помечает фоновую загрузку обработанной: установка уже запущена, и
  /// при следующем старте приложение не должно снова открывать установщик.
  /// Сам скачанный файл остаётся на месте.
  static Future<void> ackNativeDownload() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('ackDownload');
    } catch (_) {}
  }

  /// Убирает скачанный APK, который так и не встал: менеджер загрузок
  /// считает его готовым и отдаёт при следующем «Обновить», установщик снова
  /// отказывает по хешу — и обновление не начинается никогда. После этого
  /// вызова следующий тап качает файл заново.
  static Future<void> discardDownload() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('discardDownload');
    } catch (_) {}
  }

  /// Удаляет APK, которым уже установлена текущая версия.
  ///
  /// Вызывается при старте: после автообновления скачанный файл оставался
  /// в папке обновлений навсегда и занимал память телефона. Имя файла
  /// содержит версию, поэтому удаляется только APK текущей версии — идущая
  /// загрузка следующего обновления не задевается.
  static Future<int> cleanupInstalledApk() async {
    if (!_supported) return 0;
    try {
      return await _channel.invokeMethod<int>('cleanupUpdates') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Запускает установку APK обычным системным установщиком.
  /// [expectedSha256] (hex) обязателен: нативная сторона сверяет хеш файла и
  /// отказывает при несовпадении. Итог установки (если система его пришлёт)
  /// попадает в [outcomes].
  static Future<bool> installApk(String path, {String? expectedSha256}) async {
    if (!_supported ||
        expectedSha256 == null ||
        !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(expectedSha256)) {
      return false;
    }
    try {
      return await _channel.invokeMethod<bool>('installApk', {
            'path': path,
            'sha256': expectedSha256,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
