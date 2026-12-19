import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Plays the editor/whole-alarm tests without changing a global audio mode.
/// Android's native player uses the same alarm-volume route as real alarms.
class AlarmPreviewPlayer {
  AlarmPreviewPlayer()
    : _portable = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? null
          : AudioPlayer(),
      _owner = '${++_nextOwner}';

  static const _platform = MethodChannel('com.wetcorp.agysha/alarm_preview');
  static int _nextOwner = 0;
  final AudioPlayer? _portable;
  final String _owner;
  final _complete = StreamController<void>.broadcast();
  var _loop = false;
  var _disposed = false;
  var _serial = 0;
  var _volume = 1.0;

  Stream<void> get onPlayerComplete =>
      _portable?.onPlayerComplete ?? _complete.stream;

  Future<void> setReleaseMode(ReleaseMode mode) async {
    _loop = mode == ReleaseMode.loop;
    await _portable?.setReleaseMode(mode);
  }

  Future<void> setVolume(double volume) async {
    _volume = volume;
    final portable = _portable;
    if (portable != null) return portable.setVolume(volume);
    if (_disposed) return;
    await _platform.invokeMethod<void>('setVolume', {
      'owner': _owner,
      'volume': volume,
    });
  }

  Future<void> play(Source source) async {
    final portable = _portable;
    if (portable != null) return portable.play(source);
    if (_disposed) return;
    final serial = ++_serial;
    final completed = await _platform.invokeMethod<bool>('play', {
      'owner': _owner,
      'loop': _loop,
      'volume': _volume,
      switch (source) {
        AssetSource() => 'asset',
        DeviceFileSource() => 'path',
        _ => throw ArgumentError('Unsupported alarm preview source'),
      }: switch (source) {
        AssetSource(:final path) || DeviceFileSource(:final path) => path,
        _ => throw ArgumentError('Unsupported alarm preview source'),
      },
    });
    if (completed == true && !_disposed && serial == _serial) {
      _complete.add(null);
    }
  }

  Future<void> stop() async {
    ++_serial;
    final portable = _portable;
    if (portable != null) return portable.stop();
    if (!_disposed) {
      await _platform.invokeMethod<void>('stop', {'owner': _owner});
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    ++_serial;
    try {
      final portable = _portable;
      if (portable != null) {
        await portable.dispose();
      } else {
        await _platform.invokeMethod<void>('stop', {'owner': _owner});
      }
    } on MissingPluginException {
      // Flutter widget tests and engines without an Android activity.
    } finally {
      await _complete.close();
    }
  }
}
