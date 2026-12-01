import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform, visibleForTesting;
import 'package:flutter/services.dart';

/// Режим «Не беспокоить» (Android interruption filter).
///
/// Звук клавиш и системные клики — «sonification», они не должны пробиваться
/// через DND. Вибрацию не трогаем: она не мешает окружающим.
class Dnd {
  Dnd._();

  static const _channel = MethodChannel('com.wetcorp.agysha/display');
  static const _cache = Duration(milliseconds: 350);

  static bool _last = false;
  static DateTime? _at;

  static Future<bool> get isEnabled async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    final now = DateTime.now();
    if (_at != null && now.difference(_at!) < _cache) return _last;
    try {
      _last = await _channel.invokeMethod<bool>('isDndEnabled') ?? false;
    } catch (_) {
      // Канал ещё не поднят или старая прошивка — считаем, что DND выключен.
      _last = false;
    }
    _at = now;
    return _last;
  }

  @visibleForTesting
  static void resetForTesting() {
    _last = false;
    _at = null;
  }
}
