import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';

/// Системная палитра обоев (Material You) живёт в `Resources` Android, но
/// приложение читает её через кэш `ColorStateList`. Процесс может пережить
/// активность (смахивание задачи, возврат из фона), и тогда `dynamic_color`
/// отдаёт цвет ПРОШЛЫХ обоев — «системная тема не меняется после перезапуска».
/// Перед повторным чтением палитры сбрасываем кэш нативно.
abstract final class DynamicColorService {
  DynamicColorService._();

  static const MethodChannel _channel = MethodChannel(
    'com.wetcorp.agysha/dynamic_color',
  );

  /// Сбрасывает кэш цветов Android. На других платформах и при ошибке канала
  /// тихо ничего не делает: палитра там приходит из другого источника.
  static Future<void> invalidateCache() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('invalidate');
    } catch (_) {}
  }
}
