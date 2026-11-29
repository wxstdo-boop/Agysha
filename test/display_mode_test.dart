import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/services/display_mode.dart';

/// Частота окна под «Оптимизацию»: канал обязан передавать флаг как есть,
/// не падать на ошибке платформы и позволять собрать APK на Skia для A/B.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.wetcorp.agysha/display');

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
