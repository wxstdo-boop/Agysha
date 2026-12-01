import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/services/dnd.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.wetcorp.agysha/display'),
          null,
        );
    Dnd.resetForTesting();
  });

  test('читает режим «Не беспокоить» с нативного канала', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.wetcorp.agysha/display'),
          (call) async {
            calls++;
            expect(call.method, 'isDndEnabled');
            return true;
          },
        );
    Dnd.resetForTesting();

    expect(await Dnd.isEnabled, isTrue);
    // Повторный запрос в пределах кэша не дёргает платформу на каждую букву.
    expect(await Dnd.isEnabled, isTrue);
    expect(calls, 1);
  });

  test('ошибка канала не блокирует звук навсегда', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.wetcorp.agysha/display'),
          (call) async => throw PlatformException(code: 'NO_CHANNEL'),
        );
    Dnd.resetForTesting();
    expect(await Dnd.isEnabled, isFalse);
  });
}
