import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

/// Частота обновления окна приложения.
///
/// Зачем: на 120-герцовом экране бюджет кадра — 8.3 мс, а растровка сложной
/// сцены на Mali-G57 идёт 8–11 мс. Приложению нечем отдать 120 кадров в
/// секунду, и телефон показывает рваные 90–100 fps — это и читается как
/// «везде подлагивает». 60-герцовый режим удваивает бюджет (16.6 мс), а
/// анимации и вид не меняются: 60 ровных кадров плавнее, чем 120 пропущенных.
///
/// Решение принимает [configure] (одна точка правды):
///  * по умолчанию приложение просит 60 Гц — сцена растеризуется 7–11 мс, а
///    120-герцовому кадру нужно 8.3, и телефон показывает рваные ~90 fps;
///  * «Оптимизация» держит 60 Гц принудительно;
///  * «разрешить высокую частоту» (уголок разработчика) запрашивает до 120 Гц.
/// На не-Android и при любой ошибке платформы — тихий no-op.
/// Что платформа говорит про частоту окна прямо сейчас.
class DisplayStats {
  const DisplayStats({
    required this.modeRate,
    required this.maxRate,
    required this.legacyRate,
    required this.capped,
  });

  /// Частота текущего режима панели (`Display.getMode()`).
  final double modeRate;

  /// Максимальная частота панели (номинал «120 Гц» в настройках экрана).
  final double maxRate;

  /// Что отдаёт устаревший `Display.getRefreshRate()`: на адаптивных экранах
  /// это номинал, поэтому бюджет кадра по нему считать нельзя.
  final double legacyRate;

  /// Применён ли запрошенный 60-герцовый режим.
  final bool capped;
}

abstract final class DisplayMode {
  DisplayMode._();

  static const MethodChannel _channel = MethodChannel(
    'com.wetcorp.agysha/display',
  );

  static bool _allowHighRefresh = false;
  static bool _optimize = false;
  static bool _applied = false;

  /// Единственное место, где решается, просить ли 60-герцовый режим.
  ///
  /// Вызывается со старта (до первого кадра) и из «Оптимизации». Повторный
  /// вызов с тем же итогом платформу не дёргает: смена режима экрана — это
  /// перерисовка панели, её нельзя слать на каждое перестроение.
  static void configure({bool? allowHighRefresh, bool? optimize}) {
    final allow = allowHighRefresh ?? _allowHighRefresh;
    final opt = optimize ?? _optimize;
    if (_applied && allow == _allowHighRefresh && opt == _optimize) return;
    _allowHighRefresh = allow;
    _optimize = opt;
    _applied = true;
    unawaited(_applyCap(_optimize || !_allowHighRefresh));
  }

  static int _request = 0;

  /// Ставит режим и один раз повторяет попытку после первого кадра.
  ///
  /// На самом старте платформенный канал может быть ещё не готов (движок
  /// прикрепил изолят раньше, чем активити отдала окно), и тогда запрос
  /// молча терялся — приложение оставалось на 120 Гц. Один повтор после
  /// первого кадра это закрывает и больше ничего не стоит.
  static Future<void> _applyCap(bool cap) async {
    final request = ++_request;
    final applied = await setRefreshCap(cap);
    if (request != _request) return;
    // Логируем фактические числа сразу: если прошивка предпочтение
    // проигнорировала, в кадре останется 120 — и это видно в панели.
    unawaited(readState());
    if (applied) return;
    try {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (request == _request) unawaited(setRefreshCap(cap));
      });
    } catch (_) {
      // Биндинга ещё нет (вызов до runApp) — повтор не нужен: следующий
      // configure из UI придёт уже после первого кадра.
    }
  }

  /// Сброс к состоянию старта. Только для тестов: статика живёт между
  /// тестами одного файла, и «тот же итог» съедал вызов платформы.
  static void debugReset() {
    _allowHighRefresh = false;
    _optimize = false;
    _request++;
    _applied = false;
  }

  /// true — просить 60-герцовый режим, false — предпочесть до 120 Гц.
  ///
  /// Возвращает true, если платформа применила предпочтение. Не бросает:
  /// прошивка может проигнорировать режим, это не повод ронять вызывающего.
  /// Фактическая частота режима окна (Гц), как её видит платформа.
  ///
  /// `Displays.refreshRate` из Dart на адаптивных панелях отдаёт НОМИНАЛ
  /// (120), даже когда окно ограничено 60 — по нему нельзя считать бюджет
  /// кадра. Здесь живёт значение из `Display.getMode()`, обновляемое при
  /// каждом опросе и после каждого запроса режима.
  static double windowRate = 0;

  /// Максимальная частота панели (номинал) — для строки «экран: 120 Гц».
  static double maxRate = 0;

  /// Применён ли сейчас 60-герцовый режим (по мнению платформы).
  static bool capped = false;

  /// Движок отрисовки этого APK: true — Impeller, false — Skia.
  /// Берётся из манифеста (`EnableImpeller`), а не из константы сборки.
  static bool impeller = true;

  /// Перечитывает фактическую частоту окна. Возвращает свежие числа или
  /// `null`, если платформа их не отдала (не Android, ошибка канала).
  static Future<DisplayStats?> readState() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'displayState',
      );
      if (raw == null) return null;
      final mode = _asDouble(raw['modeRate']);
      final max = _asDouble(raw['maxRate']);
      if (mode > 1) windowRate = mode;
      if (max > 1) maxRate = max;
      capped = raw['capped'] == true;
      if (raw['impeller'] is bool) impeller = raw['impeller'] == true;
      return DisplayStats(
        modeRate: mode,
        maxRate: max,
        legacyRate: _asDouble(raw['legacyRate']),
        capped: capped,
      );
    } catch (_) {
      return null;
    }
  }

  static double _asDouble(Object? v) => v is num ? v.toDouble() : 0;

  /// Повторяет текущее решение без смены входа: систему могла вернуть панель
  /// на 120 Гц после сворачивания приложения, и просить режим надо заново.
  static void reapply() {
    if (!_applied) return;
    unawaited(_applyCap(_optimize || !_allowHighRefresh));
  }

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
