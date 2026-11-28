import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Ровная частота кадров для окна приложения.
///
/// Замер владельца на Realme 14 5G: экран 120 Гц, темп кадров 8.3 мс,
/// бюджет кадра 8.4 мс, растр в среднем 5.6 мс — то есть кадр в бюджет не
/// влезает на каждом третьем (16.7% тормознувших при 8.4–11.4 мс растра).
/// При 60 Гц бюджет кадра 16.6 мс, и те же кадры укладываются с запасом:
/// провалов нет, движение читается ровным.
///
/// Поэтому на старте и после каждого возврата в приложение просим систему
/// отдать окну 60 Гц (`Surface.setFrameRate`, Android 11+). Это подсказка
/// компоновщику: где прошивка её не понимает, приложение работает как
/// раньше, ошибок не возникает.
class DisplayRate {
  DisplayRate._();

  static const MethodChannel _channel =
      MethodChannel('com.wetcorp.agysha/display');
  static bool _installed = false;

  /// Вешает обработчик жизненного цикла. Вызывать один раз из `main()`.
  static void install() {
    if (_installed) return;
    _installed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => holdSixty());
    WidgetsBinding.instance.addObserver(_LifecycleWatcher());
  }

  /// Просит ровные 60 кадров в секунду. Возвращает, приняла ли система
  /// подсказку; ошибки канала (не Android) глушим — там частота не наша.
  static Future<bool> holdSixty() async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'setFrameRate',
        <String, Object>{'fps': 60},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}

class _LifecycleWatcher extends WidgetsBindingObserver {

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Система сбрасывает подсказку частоты после сна/переключения
    // приложений — повторяем при каждом возврате на экран.
    if (state == AppLifecycleState.resumed) DisplayRate.holdSixty();
  }
}
