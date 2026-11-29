import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Баннер обновления в шторке: «Обновить» обязан СКАЧИВАТЬ APK, а не
/// открывать список изменений, «Позже» — только закрывать баннер.
/// Проверяем по исходникам: сама загрузка живёт в Android-сервисе и в
/// юнит-тесте не запускается.
void main() {
  String read(String path) {
    final f = File(path);
    expect(
      f.existsSync(),
      isTrue,
      reason: '$path не найден — тест не из корня',
    );
    return f.readAsStringSync();
  }

  test('«Обновить» из шторки стартует загрузку, а не экран изменений', () {
    final main = read('lib/main.dart');
    expect(
      main.contains(
        '_handleNotificationTap(String? payload, [String? actionId])',
      ),
      isTrue,
      reason: 'обработчик обязан знать, какой кнопкой открыли приложение',
    );
    expect(
      main.contains("if (actionId == 'update') {"),
      isTrue,
      reason: 'действие «Обновить» должно уходить в загрузку APK',
    );
    expect(
      main.contains('_openSettingsForUpdate'),
      isFalse,
      reason:
          '«Обновить» не должно просто уводить в Настройки: установка '
          'начинается сразу и показывает прогресс',
    );
    expect(
      main.contains('UpdateNotice.instance.announce(info, force: true)'),
      isTrue,
      reason: 'поверх приложения встаёт плашка «Доступна свежая версия»',
    );
    expect(
      main.contains('silentDailyCheck(force: true)'),
      isTrue,
      reason: 'суточный интервал не должен блокировать скачивание по кнопке',
    );
    expect(
      main.contains('UpdateNotice.instance.installFromNotification(info)'),
      isTrue,
      reason: 'загрузка обязана запускаться тем же путём, что и плашка',
    );

    final mainActivity = read(
      'android/app/src/main/kotlin/com/wetcorp/agysha/MainActivity.kt',
    );
    expect(
      mainActivity.contains('onNewNotificationAction'),
      isTrue,
      reason: 'живое приложение получает actionId через нативный канал',
    );
    expect(
      mainActivity.contains('val actionId = intent.getStringExtra("actionId")'),
      isTrue,
      reason: 'MainActivity обязан прочитать actionId из intent',
    );
    expect(
      main.contains("call.method == 'onNewNotificationAction'"),
      isTrue,
      reason: 'Dart должен принять payload и actionId вместе',
    );
    expect(
      main.contains('_lastUpdateActionAt'),
      isTrue,
      reason: 'два пути одного тапа не должны запускать две загрузки',
    );

    final notice = read('lib/services/update_notice.dart');
    expect(
      notice.contains('Future<void> installFromNotification(UpdateInfo info)'),
      isTrue,
      reason: 'сервис должен уметь начать установку без плашки',
    );
  });

  test('«Позже» не открывает приложение и не трогает загрузку', () {
    final src = read('lib/services/notification_service.dart');
    expect(
      src.contains("static const String _laterActionId = 'dismiss';"),
      isTrue,
    );
    expect(
      src.contains('if (actionId == _laterActionId) return;'),
      isTrue,
      reason: 'кнопка «Позже» не должна уводить в экран обновления',
    );
  });

  test('тексты окна и баннера совпадают с заданием', () {
    final ru = read('lib/l10n/translations_ru.dart');
    expect(ru.contains("'updateAvailable': 'Доступна свежая версия'"), isTrue);
    expect(
      ru.contains("'updateAvailableBody': 'Указанная версия: v{v}'"),
      isTrue,
    );
    expect(
      ru.contains(
        "'updateAvailableHint': 'Изменения можно посмотреть в списке изменений.'",
      ),
      isTrue,
    );
  });

  test('после установки баннер шторки и плашка процентов стираются', () {
    final service = read('lib/services/update_service.dart');
    expect(
      service.contains('_clearUpdateTraces()'),
      isTrue,
      reason: 'установка обязана убирать следы обновления',
    );
    expect(
      service.contains("dismissBeautifulSnackBar(groupKey: 'update')"),
      isTrue,
      reason: 'плашка «Скачиваю обновление… 100%» не должна застывать',
    );
    final notifications = read('lib/services/notification_service.dart');
    expect(
      notifications.contains('Future<void> hideUpdateNotification()'),
      isTrue,
    );
    expect(
      notifications.contains('await _plugin.cancel(id: updateNotificationId)'),
      isTrue,
      reason: 'баннер «доступна версия» снимается после установки',
    );
  });

  test('музыка гаснет только при удалении трека и полном закрытии', () {
    final main = read('lib/main.dart');
    final pausedAt = main.indexOf('AppLifecycleState.paused ||');
    final detachedAt = main.indexOf('if (state == AppLifecycleState.detached)');
    final resumedAt = main.indexOf('if (state == AppLifecycleState.resumed)');
    expect(pausedAt, greaterThan(-1));
    expect(detachedAt, greaterThan(pausedAt));
    expect(resumedAt, greaterThan(detachedAt));

    final background = main.substring(pausedAt, detachedAt);
    expect(
      background.contains('MusicService().stop('),
      isFalse,
      reason: 'сворачивание и погасший экран не должны останавливать музыку',
    );

    final closing = main.substring(detachedAt, resumedAt);
    expect(
      closing.contains('MusicService().stop(fade: false)'),
      isTrue,
      reason: 'полное закрытие приложения гасит музыку и медиауведомление',
    );
  });
}
