import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';

/// Частота обновления окна приложения.
///
/// Зачем: на 120-герцовом экране бюджет кадра — 8.3 мс, а растровка сложной
/// сцены на Mali-G57 идёт 8–11 мс. Приложению нечем отдать 120 кадров в
/// секунду, и телефон показывает рваные 90–100 fps — это и читается как
/// «везде подлагивает». 60-герцовый режим удваивает бюджет (16.6 мс), а
/// анимации и вид не меняются: 60 ровных кадров плавнее, чем 120 пропущенных.
///
/// Вызывается из [PerfPrefs]: «Оптимизация» включает ограничение, выключение
/// возвращает системный выбор. На не-Android и при любой ошибке платформы —
/// тихий no-op: приложение обязано работать как обычно.
abstract final class DisplayMode {
  DisplayMode._();

  static const MethodChannel _channel = MethodChannel(
    'com.wetcorp.agysha/display',
  );

  /// true — просить 60-герцовый режим, false — вернуть системный выбор.
  ///
  /// Возвращает true, если платформа применила предпочтение. Не бросает:
  /// прошивка может проигнорировать режим, это не повод ронять вызывающего.
  static Future<bool> setRefreshCap(bool cap) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final applied = await _channel.invokeMethod<bool>('setRefreshCap', {
        'cap': cap,
      });
      return applied ?? false;
    } catch (_) {
      return false;
    }
  }
}
