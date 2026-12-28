import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/main.dart';
import 'package:agysha/models/task.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/reality_check_service.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/services/timer_service.dart';

// The scheduler arms its ten-second timer only after all writes finish.
// Advance that timer explicitly, leaving real storage and other timers intact.
Future<void> _oneTick(FutureOr<void> Function() afterFirstWrite) async {
  final ready = Completer<void Function()>();
  final done = Completer<void>();
  runZoned(
    startAutoSave,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, callback) {
        final timer = parent.createTimer(zone, duration, callback);
        if (duration == const Duration(seconds: 10)) {
          if (!ready.isCompleted) {
            ready.complete(() {
              expect(timer.isActive, isTrue);
              timer.cancel();
              zone.runGuarded(callback);
            });
          } else if (!done.isCompleted) {
            done.complete();
          }
        }
        return timer;
      },
    ),
  );
  final tick = await ready.future;
  await afterFirstWrite();
  tick();
  await done.future;
}

void main() {
  late Directory dir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    dir = await Directory.systemTemp.createTemp('agysha_autosave');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? dir.path
              : null,
        );
    await TaskService().load();
    // Both constructors start asynchronous reads. Load from this test's
    // directory before registering listeners or measuring a write cycle.
    await RealityCheckService().load();
    await TimerService().load();
  });

  tearDown(() async {
    stopAutoSave();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await dir.delete(recursive: true);
  });

  test('autosave persists a new task within a tick', () async {
    await _oneTick(() => TaskService().add(Task(id: 'probe', title: 'probe')));
    final after = await JsonFile.read('tasks') ?? '';
    expect(after.contains('probe'), isTrue);
  });

  test('фоновая запись не трогает сторы без правок', () async {
    Map<String, DateTime> snapshot() => {
      for (final entity in dir.listSync().whereType<File>())
        entity.path: entity.lastModifiedSync(),
    };
    late Map<String, DateTime> before;
    await _oneTick(() {
      before = snapshot();
      expect(
        before.keys,
        containsAll([
          '${dir.path}/tasks.json',
          '${dir.path}/app_timers.json',
          '${dir.path}/reality_check_data.json',
        ]),
      );
    });
    final after = snapshot();
    expect(after, equals(before));
  });
}
