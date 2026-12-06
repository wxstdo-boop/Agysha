import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/services/dynamic_color_service.dart';

/// После смены обоев `Resources` Android отдаёт цвет из кэша, и «системная»
/// тема остаётся прежней даже после перезапуска приложения. Перед повторным
/// чтением палитры Dart обязан попросить нативную сторону сбросить кэш —
/// иначе фикс на Dart-стороне ничего не меняет.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.wetcorp.agysha/dynamic_color');

  test('сброс кэша системной палитры идёт на нативный канал', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await DynamicColorService.invalidateCache();

    expect(calls.map((c) => c.method), contains('invalidate'));
  });

  test('на не-Android платформе канал не дёргается', () async {
    var called = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          called = true;
          return true;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });

    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await DynamicColorService.invalidateCache();

    expect(called, isFalse);
  });
}
