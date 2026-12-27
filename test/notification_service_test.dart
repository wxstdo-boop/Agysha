import 'dart:async';
import 'package:agysha/main.dart' show navigatorKey;
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/installer.dart';
import 'package:agysha/services/update_notice.dart';
import 'package:agysha/services/update_service.dart';
import 'dart:ui' show Locale;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart'
    show TimeOfDay, MaterialApp, Scaffold;
import 'package:flutter/services.dart';
// Основной пакет плагина, а не `platform_interface`: класс
// `AndroidFlutterLocalNotificationsPlugin` экспортируется именно отсюда,
// а `FlutterLocalNotificationsPlatform` живёт в platform_interface, но
// реэкспортируется основным пакетом тоже.
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/models/alarm.dart';
import 'package:agysha/models/wake_task.dart';
import 'package:agysha/services/notification_service.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/update_pill.dart';

/// Тесты NotificationService — слоя, который будит пользователя.
///
/// Главное, что здесь ломается незаметно: будильник может выглядеть
/// включённым в интерфейсе, но не звонить. Причины бывают тихими —
/// снятое право на уведомления, сбой канала, неинициализированный плагин.
/// Поэтому проверяем не «звонит ли», а то, что слой:
///  * не бросает исключения при сбоях (иначе роняет весь запуск);
///  * отменяет уведомления, которые поставил;
///  * уважает переключатель пользователя и сохраняет его в prefs.
void main() {
  test(
    'кнопка обновления восстанавливается по типу действия, но не по тапу на баннер',
    () {
      String? action(
        NotificationResponseType type, {
        int? id,
        String? payload,
        String? actionId,
      }) => NotificationService.tapAction(
        NotificationResponse(
          notificationResponseType: type,
          id: id,
          actionId: actionId,
          payload: payload,
        ),
      );
      const button = NotificationResponseType.selectedNotificationAction;
      const body = NotificationResponseType.selectedNotification;
      const update = NotificationService.updateNotificationId;
      expect(action(button, id: update), 'update');
      expect(action(button, payload: 'update:1.6.558', actionId: ''), 'update');
      expect(action(button, actionId: 'update'), 'update');
      expect(action(button, actionId: 'dismiss', id: update), 'dismiss');
      expect(action(body, id: update, payload: 'update:1.6.558'), isNull);
      expect(action(button, payload: 'alarm:42'), isNull);
      expect(
        action(NotificationResponseType.notificationDismissed, id: update),
        isNull,
      );
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();

  const schedulerChannel = MethodChannel('com.wetcorp.agysha/alarm_scheduler');
  const fullscreenChannel = MethodChannel('com.wetcorp.agysha/fullscreen');
  // Канал самого плагина уведомлений. В юнит-тестах плагин не
  // регистрируется (нет настоящего Android), а его платформа объявлена
  // `late` — без подстановки любое обращение к ней падает с
  // LateInitializationError ещё до вызова канала. Поэтому подменяем
  // платформу на Android-реализацию плагина и мокаем её канал: так
  // проверяется настоящий путь вызовов, а не подделка.
  const pluginChannel = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  // Канал будильника (MainActivity): stopAlarmSoundFor глушит звонок
  // удалённого/выключенного будильника.
  const payloadChannel = MethodChannel('com.wetcorp.agysha/alarm_payload');

  final nativeCalls = <MethodCall>[];
  final pluginCalls = <MethodCall>[];
  final payloadCalls = <MethodCall>[];

  void mockChannels({bool schedulerFails = false}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(schedulerChannel, (call) async {
          nativeCalls.add(call);
          if (schedulerFails) throw PlatformException(code: 'FAIL');
          switch (call.method) {
            case 'canScheduleExactAlarms':
            case 'isIgnoringBatteryOptimizations':
            case 'isAlarmClockApiAvailable':
              return true;
            case 'nextAlarmTime':
              return 0;
            default:
              return true;
          }
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(fullscreenChannel, (call) async => true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(payloadChannel, (call) async {
          payloadCalls.add(call);
          return true;
        });
  }

  setUp(() async {
    nativeCalls.clear();
    pluginCalls.clear();
    payloadCalls.clear();
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    mockChannels();

    // Платформа плагина уведомлений: без неё любое обращение к
    // `resolvePlatformSpecificImplementation` падает с LateInitializationError
    // ещё до вызова канала.
    FlutterLocalNotificationsPlatform.instance =
        AndroidFlutterLocalNotificationsPlugin();

    // Канал плагина: отвечает «успех» на любой вызов и запоминает их.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pluginChannel, (call) async {
          pluginCalls.add(call);
          switch (call.method) {
            case 'initialize':
              // Плагин ждёт `Future<bool>` от initialize: `null` здесь роняет
              // инициализацию с «type 'Null' is not a subtype of type
              // 'FutureOr<bool>'» ещё в setUp.
              return true;
            case 'areNotificationsEnabled':
              return true;
            case 'getNotificationAppLaunchDetails':
              return null;
            default:
              return null;
          }
        });

    final service = NotificationService();
    await service.init();
    // Синглтон живёт между тестами, а состояние переключателя — в его
    // полях. Возвращаем к «включено», чтобы тест не зависел от порядка.
    await service.setEnabled(true, requestPermission: false);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(schedulerChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(fullscreenChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pluginChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(payloadChannel, null);
  });

  bool isAndroid() => defaultTargetPlatform == TargetPlatform.android;

  test(
    'баннер об обновлении не «удаётся», когда уведомления выключены',
    () async {
      // По этому признаку фоновая проверка решает, помечать ли выпуск как
      // сообщённый. Если бы здесь возвращался true, единственный запуск с
      // выключенными уведомлениями съедал бы новость о выпуске навсегда.
      final service = NotificationService();
      await service.setEnabled(false, requestPermission: false);
      expect(await service.showUpdateAvailable('9.9.9+99999'), isFalse);
      await service.setEnabled(true, requestPermission: false);
    },
  );

  test('баннер об обновлении несёт описание и действие «Обновить»', () async {
    final service = NotificationService();
    pluginCalls.clear();
    final shown = await service.showUpdateAvailable(
      '9.9.9+99999',
      releaseName: 'Осеннее обновление',
      notes:
          '### Что нового\n'
          '- Починен будильник\n'
          '- Ускорен старт\n'
          '- Мелочи ([PR](https://example.com/pr/1))',
    );
    expect(shown, isTrue);
    final call = pluginCalls.firstWhere((c) => c.method == 'show');
    final args = (call.arguments as Map).cast<Object?, Object?>();
    // Тот же payload, что разбирает main.dart: тап по баннеру и по действию
    // «Обновить» ведут в один обработчик.
    expect(args['payload'], 'update:9.9.9+99999');
    expect(args['title'], 'Доступна свежая версия');
    final body = args['body']! as String;
    expect(body, contains('9.9.9+99999'));
    expect(body, contains('Указанная версия'));
    expect(body, contains('Изменения можно посмотреть в списке изменений.'));
    // Пункты релиза и ссылки в шторку не выкладываются: их читают в
    // приложении, в «Что нового».
    expect(body, isNot(contains('Починен будильник')));
    expect(body, isNot(contains('###')));
    expect(body, isNot(contains('https://')));
    final specifics = (args['platformSpecifics']! as Map)
        .cast<Object?, Object?>();
    expect(specifics['channelId'], 'agysha_updates');
    expect(specifics['importance'], isNotNull);
    expect(specifics['largeIcon'], 'ic_notification_large');
    final actions = (specifics['actions']! as List)
        .cast<Map<Object?, Object?>>();
    expect(actions.map((a) => a['id']), contains('update'));
    final updateAction = actions.firstWhere((a) => a['id'] == 'update');
    expect(updateAction['showsUserInterface'], isTrue);
    expect(updateAction['cancelNotification'], isFalse);
    expect(updateAction['title'], isNotEmpty);
  });

  test(
    'Android получает данные выпуска и сам заменяет баннер на загрузку',
    () async {
      const channel = MethodChannel('com.wetcorp.agysha/updater');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final rows = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        rows.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final service = NotificationService();
      pluginCalls.clear();
      expect(
        await service.showUpdateAvailable(
          '9.9.9',
          release: {
            'versionName': '9.9.9',
            'downloadUrl':
                'https://github.com/wxstdo-boop/Agysha/releases/download/v9.9.9/app.apk',
            'sha256': 'a' * 64,
          },
        ),
        isTrue,
      );
      await service.showUpdateDownloadProgress();
      expect(rows.map((c) => c.method), [
        'showShadeUpdate',
        'showShadeProgress',
      ]);
      expect(rows.first.arguments['release'], contains('a' * 64));
      expect(pluginCalls.where((c) => c.method == 'show'), isEmpty);
      await service.hideUpdateDownloadProgress();
    },
  );

  test('фоновый баннер и ход обновления без открытого экрана', () async {
    final service = NotificationService();
    pluginCalls.clear();
    expect(
      await service.showUpdateAvailable('9.9.9', background: true),
      isTrue,
    );
    expect(pluginCalls.any((c) => c.method == 'initialize'), isTrue);
    await service.showUpdateDownloadProgress();
    expect(await service.showUpdateAvailable('9.9.9'), isFalse);
    await service.hideUpdateDownloadProgress();
    final shown = pluginCalls
        .where((c) => c.method == 'show')
        .map((c) => c.arguments as Map)
        .toList();
    expect(shown, hasLength(2));
    expect(shown[1]['id'], shown[0]['id']);
    expect(shown[1]['title'], 'Скачиваю обновление…');
    expect(
      shown[1]['platformSpecifics']['channelId'],
      shown[0]['platformSpecifics']['channelId'],
    );
    expect(shown[1]['body'], isNull);
    expect(shown[1]['platformSpecifics']['ongoing'], isTrue);
    expect(shown[1]['platformSpecifics']['showProgress'], isFalse);
    expect(pluginCalls.last.method, 'cancel');
    expect(pluginCalls.last.arguments['id'], shown[1]['id']);
  });

  test(
    'После разрешения установки APK подхватывается один раз без перезапуска',
    () async {
      const channel = MethodChannel('com.wetcorp.agysha/updater');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var allowed = false;
      var ready = true;
      final calls = <String>[];
      final hash = 'a' * 64;
      Installer.debugForceSupported = true;
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        Installer.debugForceSupported = false;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'downloadStatus') {
          return ready
              ? {'status': 'done', 'path': '/test.apk', 'sha256': hash}
              : null;
        }
        if (call.method == 'canInstall') return allowed;
        if (call.method == 'installApk') expect(call.arguments['sha256'], hash);
        if (call.method == 'ackDownload') ready = false;
        return true;
      });
      final service = UpdateService.instance;
      expect(
        await service.adoptBackgroundDownload(),
        UpdateOutcome.permissionNeeded,
      );
      expect(
        await service.adoptBackgroundDownload(resumed: true),
        UpdateOutcome.permissionNeeded,
      );
      allowed = true;
      final result = await Future.wait([
        service.adoptBackgroundDownload(resumed: true),
        service.adoptBackgroundDownload(resumed: true),
      ]);
      expect(result, [UpdateOutcome.installed, null]);
      expect(await service.adoptBackgroundDownload(resumed: true), isNull);
      expect(calls.where((m) => m == 'installApk'), hasLength(1));
      expect(calls.where((m) => m == 'openInstallSettings'), hasLength(1));
    },
  );

  testWidgets('Обновить закрывает плашку и не показывает проценты', (
    tester,
  ) async {
    const channel = MethodChannel('com.wetcorp.agysha/updater');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final download = Completer<Map<String, dynamic>>();
    var starts = 0;
    Installer.debugForceSupported = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'startDownload') {
        starts++;
        return download.future;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      Installer.debugForceSupported = false;
      pendingUpdate.value = null;
      UpdateService.downloadProgress.value = 0;
    });
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const LocaleProvider(locale: Locale('ru'), child: Scaffold()),
      ),
    );
    const release = UpdateInfo(
      versionCode: 99999,
      versionName: '9.9.9',
      downloadUrl: 'https://example.invalid/app.apk',
      sha256:
          '0000000000000000000000000000000000000000000000000000000000000000',
      size: 1024,
      notes: '',
    );
    UpdateNotice.instance.showOffer(
      tester.element(find.byType(Scaffold)),
      release,
      onAction: () =>
          unawaited(UpdateNotice.instance.installFromNotification(release)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Обновить'));
    await tester.pump();
    UpdateService.downloadProgress.value = .42;
    await tester.pump(const Duration(milliseconds: 500));
    expect(starts, 1);
    expect(find.text('Обновить'), findsNothing);
    expect(find.textContaining('Скачиваю'), findsNothing);
    expect(find.textContaining('42%'), findsNothing);
    download.complete({'status': 'done'});
    await tester.pumpAndSettle();
    expect(find.textContaining('Не удалось'), findsNothing);
  });

  testWidgets(
    'установка через настройки меняет статус в шторке до завершения загрузки',
    (tester) async {
      const channel = MethodChannel('com.wetcorp.agysha/updater');
      final messenger = tester.binding.defaultBinaryMessenger;
      final download = Completer<Map<String, dynamic>>();
      final calls = <String>[];
      Installer.debugForceSupported = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'appInfo' => {'versionName': '1.0.0', 'versionCode': 1},
          'supportedAbi' => 'arm64-v8a',
          'showShadeProgress' || 'showShadeUpdate' => true,
          'startDownload' => download.future,
          _ => null,
        };
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        Installer.debugForceSupported = false;
        pendingUpdate.value = null;
        UpdateService.downloadProgress.value = 0;
      });
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: LocaleProvider(
            locale: const Locale('ru'),
            child: Scaffold(
              body: UpdatePill(
                checkForUpdate: (_, _) async => UpdateInfo(
                  versionCode: 99999,
                  versionName: '9.9.8',
                  downloadUrl: 'https://example.invalid/app.apk',
                  sha256: 'a' * 64,
                  size: 1024,
                  notes: '',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(UpdatePill));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(calls, isNot(contains('showShadeProgress')));
      await tester.tap(find.text('Обновить'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls.where((m) => m == 'showShadeProgress'), hasLength(1));
      expect(calls.where((m) => m == 'startDownload'), hasLength(1));
      expect(await NotificationService().showUpdateAvailable('9.9.8'), isFalse);
      // A completed download with no path must restore the retry offer.
      download.complete({'status': 'done'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(calls, contains('showShadeUpdate'));
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    },
  );

  Alarm makeAlarm({
    int hour = 7,
    int minute = 30,
    String label = 'Будильник',
    List<int> repeatDays = const [],
    WakeUpTask taskType = WakeUpTask.none,
  }) {
    return Alarm(
      id: 'alarm-test-1',
      time: TimeOfDay(hour: hour, minute: minute),
      enabled: true,
      label: label,
      repeatDays: repeatDays,
      taskType: taskType,
    );
  }

  test('отмена будильника доходит до плагина уведомлений', () async {
    final service = NotificationService();

    await service.cancelAlarm('alarm-test-1');

    // Отмена по id идёт через плагин: `_plugin.cancel(id: ...)`.
    expect(
      pluginCalls.where((c) => c.method == 'cancel').isNotEmpty,
      isTrue,
      reason: 'Отмена будильника не дошла до плагина',
    );
  });

  test('отмена несуществующего будильника не бросает', () async {
    final service = NotificationService();

    // Отмена того, чего нет, — обычная ситуация (пользователь удалил
    // будильник, а уведомление осталось). Она не должна ронять приложение.
    await expectLater(service.cancelAlarm('missing-id'), completes);
  });

  test('отмена будильника глушит звонок, если он звонит сейчас', () async {
    final service = NotificationService();

    await service.cancelAlarm('alarm-test-1');

    if (!isAndroid()) {
      // Вне Android нативный сервис звонка не запускается.
      expect(payloadCalls, isEmpty);
      return;
    }
    // Отмена AlarmManager и уведомления звонок не гасит — его крутит
    // AlarmForegroundService. Без stopAlarmSoundFor будильник продолжал бы
    // звенеть до 5-минутного таймаута («удалил, а он всё равно звенит»).
    final stop = payloadCalls.where((c) => c.method == 'stopAlarmSoundFor');
    expect(
      stop.isNotEmpty,
      isTrue,
      reason: 'отмена будильника должна глушить нативный звонок',
    );
    expect(stop.first.arguments, {
      'id': 'alarm-test-1'.hashCode,
    }, reason: 'глушится звонок именно этого будильника');
  });

  test('сбой нативного канала не пробрасывается наружу', () async {
    mockChannels(schedulerFails: true);
    final service = NotificationService();

    // Любой вызов, касающийся нативного слоя, обязан пережить сбой.
    await expectLater(service.cancelAlarm('alarm-test-1'), completes);
    await expectLater(service.cancelAll(), completes);
  });

  test('выключенные уведомления отменяют всё, что было поставлено', () async {
    final service = NotificationService();
    await service.setEnabled(false, requestPermission: false);

    // После выключения будильников не должно остаться «зависших»
    // уведомлений, которые вдруг прозвонят посреди ночи.
    await service.cancelAll();

    expect(
      pluginCalls.where((c) => c.method == 'cancelAll').isNotEmpty,
      isTrue,
      reason: 'После выключения уведомлений ничего не отменено',
    );
  });

  test('переключатель уведомлений переживает перезапуск', () async {
    final service = NotificationService();
    expect(service.enabled, isTrue);

    await service.setEnabled(false, requestPermission: false);
    expect(service.enabled, isFalse);
    // Состояние лежит в prefs — после перезапуска приложения переключатель
    // должен остаться выключенным, а не включиться сам.
    expect(globalPrefs.getBool('notifications_enabled'), isFalse);

    await service.setEnabled(true, requestPermission: false);
    expect(service.enabled, isTrue);
    expect(globalPrefs.getBool('notifications_enabled'), isTrue);
  });

  test('сбой проверки права не выдаёт его за отозванное', () async {
    final service = NotificationService();
    // Система уже отвечала «право выдано» — это записано при прошлом старте.
    await globalPrefs.setBool('fullscreen_grant_last_seen', true);
    service.clearFullScreenRevoked();
    final wasGranted = service.fullScreenGranted;

    // Теперь канал недоступен, как при холодном старте. Раньше сбой
    // трактовался как «право отрублено», и приложение само снимало
    // полноэкранный показ.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(fullscreenChannel, (call) async {
          throw PlatformException(code: 'UNAVAILABLE');
        });

    final ok = await service.refreshFullScreenGrant();

    expect(service.fullScreenRevoked, isFalse, reason: 'сбой ≠ отзыв права');
    expect(ok, wasGranted);
    expect(globalPrefs.getBool('fullscreen_grant_last_seen'), isTrue);
  });

  test('повторяющийся будильник передаёт дни недели', () async {
    final service = NotificationService();
    final alarm = makeAlarm(repeatDays: const [1, 2, 3, 4, 5]);

    await expectLater(service.scheduleAlarm(alarm), completes);

    if (!isAndroid()) return;
    final schedule = nativeCalls
        .where((c) => c.method == 'scheduleAlarmClock')
        .toList();
    expect(schedule, isNotEmpty, reason: 'Будильник не поставлен нативно');
    final args = Map<Object?, Object?>.from(schedule.last.arguments as Map);
    expect(args['repeatDays'], '1,2,3,4,5');
    expect(args['payload'], 'alarm:alarm-test-1');
  });

  test('будильник с задачей пробуждения получает текст задачи', () async {
    final service = NotificationService();
    final alarm = makeAlarm(taskType: WakeUpTask.math);

    await expectLater(service.scheduleAlarm(alarm), completes);

    if (!isAndroid()) return;
    final schedule = nativeCalls
        .where((c) => c.method == 'scheduleAlarmClock')
        .toList();
    expect(schedule, isNotEmpty, reason: 'Будильник не поставлен нативно');
    final args = Map<Object?, Object?>.from(schedule.last.arguments as Map);
    // Текст задачи переводится на выбранный язык: 'Задача: Решить пример'
    // или 'Wake-up task: Solve math'. Проверяем подпись, не префикс.
    expect(
      args['body'],
      anyOf(contains('Решить пример'), contains('Solve math')),
    );
  });

  test(
    'одноразовый будильник в запасном пути не повторяется ежедневно',
    () async {
      // Нативный AlarmManager недоступен → идём запасным путём плагина
      // (zonedSchedule). Именно здесь одноразовый будильник раньше получал
      // повтор «каждый день» и превращался в ежедневный.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(schedulerChannel, (call) async {
            nativeCalls.add(call);
            switch (call.method) {
              case 'isAlarmClockApiAvailable':
                return false;
              case 'canScheduleExactAlarms':
              case 'isIgnoringBatteryOptimizations':
                return true;
              case 'nextAlarmTime':
                return 0;
              default:
                return true;
            }
          });

      final service = NotificationService();
      await service.scheduleAlarm(makeAlarm(repeatDays: const []));

      if (!isAndroid()) return;
      final zoned = pluginCalls
          .where((c) => c.method == 'zonedSchedule')
          .toList();
      expect(zoned, isNotEmpty, reason: 'Запасной путь не сработал');
      final args = Map<Object?, Object?>.from(zoned.first.arguments as Map);
      // Ключа повтора нет вовсе — будильник сработает ровно один раз.
      expect(args.containsKey('matchDateTimeComponents'), isFalse);
    },
  );

  test('повторяющийся будильник в запасном пути повторяется по дням', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(schedulerChannel, (call) async {
          nativeCalls.add(call);
          switch (call.method) {
            case 'isAlarmClockApiAvailable':
              return false;
            case 'canScheduleExactAlarms':
            case 'isIgnoringBatteryOptimizations':
              return true;
            case 'nextAlarmTime':
              return 0;
            default:
              return true;
          }
        });

    final service = NotificationService();
    await service.scheduleAlarm(makeAlarm(repeatDays: const [1, 2, 3, 4, 5]));

    if (!isAndroid()) return;
    final zoned = pluginCalls
        .where((c) => c.method == 'zonedSchedule')
        .toList();
    expect(zoned, isNotEmpty, reason: 'Запасной путь не сработал');
    final args = Map<Object?, Object?>.from(zoned.first.arguments as Map);
    // dayOfWeekAndTime — повтор по конкретным дням недели.
    expect(args['matchDateTimeComponents'], 1);
  });

  test('нативный путь гасит «хвост» запасного пути по тому же id', () async {
    // Если будильник когда-то был поставлен запасным путём (плагин), а потом
    // ставится нативно, старая запись в flutter_local_notifications должна
    // быть снята — иначе она прозвенит вместе с нативным («сработал дважды»).
    final service = NotificationService();
    await service.scheduleAlarm(makeAlarm());

    if (!isAndroid()) return;
    final cancels = pluginCalls.where((c) => c.method == 'cancel').toList();
    expect(
      cancels,
      isNotEmpty,
      reason: 'Нативная постановка не сняла запасную запись плагина',
    );
    final args = Map<Object?, Object?>.from(cancels.last.arguments as Map);
    expect(args['id'], 'alarm-test-1'.hashCode);
  });

  test('будильник ставится даже при выключенных уведомлениях', () async {
    final service = NotificationService();
    await service.setEnabled(false, requestPermission: false);
    final before = nativeCalls.length;

    final ok = await service.scheduleAlarm(makeAlarm());

    // РЕГРЕСС: раньше выключенный тумблер уведомлений (или снятое системой
    // разрешение после обновления APK) молча запрещал постановку будильника —
    // «включены, но не звонят». Звонок идёт через foreground-сервис по
    // AlarmManager и в уведомлениях не нуждается, поэтому будильник обязан
    // ставиться ВСЕГДА, а уведомление — лишь дополнительный слой.
    expect(ok, isTrue);
    expect(
      nativeCalls
          .skip(before)
          .where((c) => c.method == 'scheduleAlarmClock')
          .isNotEmpty,
      isTrue,
      reason: 'Будильник не поставлен, хотя звонок от уведомлений не зависит',
    );
  });
}
