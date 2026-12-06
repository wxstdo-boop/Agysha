import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/main.dart';

/// Свежий запуск Dart — это новое дерево, а не «возврат в живую задачу».
///
/// Метка `task_closed` выставляется, когда человек смахивает приложение из
/// недавних, но движок `audio_service` переживает это. На СВЕЖЕМ старте она
/// уже неактуальна: если её не погасить, первый `resumed` принимает обычный
/// запуск за «задачу снесли» и пересобирает дерево прямо во время сплэша —
/// отсюда мигание содержимого и пустой экран.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const launchChannel = MethodChannel('com.wetcorp.agysha/launch');

  testWidgets('свежий старт гасит метку task_closed до первого resumed', (
    tester,
  ) async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(launchChannel, (call) async {
          calls.add(call.method);
          return false;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(launchChannel, null);
    });
    SharedPreferences.setMockInitialValues({});

    await tester.runAsync(() async {
      unawaited(startAppForTesting().catchError((Object _) {}));
      final deadline = DateTime.now().add(const Duration(seconds: 12));
      while (!startupReachedApp() && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpWidget(const SizedBox.shrink());
    tester.takeException();

    expect(
      calls,
      contains('consumeTaskClosed'),
      reason:
          'старт обязан погасить остаточную метку «задачу снесли», иначе '
          'первый resumed пересоберёт дерево во время сплэша',
    );
  }, timeout: const Timeout(Duration(seconds: 60)));
}
