import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/services/display_mode.dart';
import 'package:agysha/utils/jank_probe.dart';

/// Частота окна под «Оптимизацию»: канал обязан передавать флаг как есть,
/// не падать на ошибке платформы и позволять собрать APK на Skia для A/B.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.wetcorp.agysha/display');

  setUp(DisplayMode.debugReset);

  testWidgets('повтор после сбоя не возвращает старый лимит 60 Гц', (tester) async {
    final caps = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'setRefreshCap') return null;
      caps.add((call.arguments as Map)['cap'] as bool);
      return caps.length != 1;
    });
    DisplayMode.configure(allowHighRefresh: false);
    await tester.idle();
    DisplayMode.configure(allowHighRefresh: true);
    await tester.pump();
    await tester.pump();
    expect(caps, [true, false]);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('просит 60 Гц и возвращает ответ платформы', () async {
    MethodCall? seen;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          seen = call;
          return true;
        });

    expect(await DisplayMode.setRefreshCap(true), isTrue);
    expect(seen?.method, 'setRefreshCap');
    expect(seen?.arguments, <String, Object?>{'cap': true});
  });

  test('выключение возвращает системный режим', () async {
    MethodCall? seen;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          seen = call;
          return true;
        });

    expect(await DisplayMode.setRefreshCap(false), isTrue);
    expect(seen?.arguments, <String, Object?>{'cap': false});
  });

  test('сбой платформы не всплывает наружу', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'boom');
        });

    // Прошивка может не знать такого режима — приложение обязано жить дальше.
    expect(await DisplayMode.setRefreshCap(true), isFalse);
  });

  test('по умолчанию приложение просит 60 Гц, а не системные 120', () async {
    // Политика старта: 120-герцовый кадр (8.3 мс) сцена не тянет — замер на
    // Realme 14 5G дал растровку 7.5 ср / 11.1 p90 и 29% рваных кадров.
    // 60-герцовый режим удваивает бюджет, вид и длительности не меняются.
    MethodCall? seen;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'setRefreshCap') seen = call;
          return true;
        });

    DisplayMode.configure(allowHighRefresh: false);
    await Future<void>.delayed(Duration.zero);
    expect(seen?.arguments, <String, Object?>{'cap': true});

    // «Разрешить высокую частоту» возвращает экран системе.
    DisplayMode.configure(allowHighRefresh: true);
    await Future<void>.delayed(Duration.zero);
    expect(seen?.arguments, <String, Object?>{'cap': false});
  });

  test(
    '«Оптимизация» держит 60 Гц даже при разрешённой высокой частоте',
    () async {
      MethodCall? seen;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'setRefreshCap') seen = call;
            return true;
          });

      DisplayMode.configure(allowHighRefresh: true, optimize: false);
      await Future<void>.delayed(Duration.zero);
      expect(seen?.arguments, <String, Object?>{'cap': false});

      DisplayMode.configure(optimize: true);
      await Future<void>.delayed(Duration.zero);
      expect(seen?.arguments, <String, Object?>{'cap': true});
    },
  );

  test('фактический режим окна важнее номинала Dart', () async {
    // `Displays.refreshRate` на адаптивных панелях отдаёт 120, даже когда
    // окно ограничено 60 — по нему бюджет кадра 8.3 мс и «45 % тормозов» на
    // ровном экране. Бюджет обязан считаться от режима ОКНА.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'displayState') {
            return <String, Object?>{
              'modeRate': 60.0,
              'maxRate': 120.0,
              'legacyRate': 120.0,
              'capped': true,
            };
          }
          return true;
        });

    final stats = await DisplayMode.readState();
    expect(stats?.modeRate, 60.0);
    expect(stats?.maxRate, 120.0);
    expect(DisplayMode.capped, isTrue);
    expect(DisplayMode.windowRate, 60.0);
    expect(JankProbe.summary.refreshRate, 60.0);
    expect(JankProbe.budgetMs, closeTo(16.67, 0.01));
  });

  test('без данных платформы бюджет откатывается на Dart', () async {
    DisplayMode.windowRate = 0;
    final hz = JankProbe.summary.refreshRate;
    expect(hz, greaterThan(1));
    expect(JankProbe.budgetMs, closeTo(1000 / hz, 0.01));
  });

  test('манифест берёт Impeller из плейсхолдера, а не из константы', () {
    // A/B на Mali-G57: `-PenableImpeller=false` должен собирать Skia-APK.
    // Если вернуть строку "true" в манифест, флаг молча перестанет работать.
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, contains(r'android:value="${enableImpeller}"'));

    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(
      gradle,
      contains('manifestPlaceholders["enableImpeller"]'),
      reason: 'плейсхолдер обязан задаваться в defaultConfig',
    );
    expect(gradle, contains('findProperty("enableImpeller")'));
  });
}
