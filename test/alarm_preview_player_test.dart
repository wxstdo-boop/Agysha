import 'dart:async';

import 'package:agysha/services/alarm_preview_player.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.wetcorp.agysha/alarm_preview');
  final calls = <MethodCall>[];
  late Completer<bool> pending;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls.clear();
    pending = Completer<bool>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'play') return pending.future;
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('Android one-shot preview plays through native alarm channel', () async {
    final player = AlarmPreviewPlayer();
    final ready = player.onPlayerComplete.first;
    await player.setVolume(.6);
    final run = player.play(AssetSource('sounds/gentle.wav'));
    await Future<void>.delayed(Duration.zero);
    final owner = calls.first.arguments['owner'];
    expect(calls.map((call) => call.method), ['setVolume', 'play']);
    expect(calls.last.arguments, {
      'owner': owner,
      'loop': false,
      'volume': .6,
      'asset': 'sounds/gentle.wav',
    });
    pending.complete(true);
    await run;
    await ready;
    await player.dispose();
  });

  test(
    'looping test routes the custom file and stops its own player',
    () async {
      final player = AlarmPreviewPlayer();
      var completions = 0;
      final sub = player.onPlayerComplete.listen((_) => completions++);
      await player.setReleaseMode(ReleaseMode.loop);
      final run = player.play(DeviceFileSource('/tmp/selected.wav'));
      await Future<void>.delayed(Duration.zero);
      final owner = calls.single.arguments['owner'];
      expect(calls.single.arguments, {
        'owner': owner,
        'loop': true,
        'volume': 1.0,
        'path': '/tmp/selected.wav',
      });
      pending.complete(false);
      await run;
      await player.stop();
      expect(calls.last.arguments, {'owner': owner});
      expect(completions, 0);
      await sub.cancel();
      await player.dispose();
    },
  );
}
