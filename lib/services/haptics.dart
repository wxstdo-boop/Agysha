import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Надёжная тактильная отдача по всему приложению.
///
/// На Android используем нативный канал `com.wetcorp.agysha/haptics`,
/// который бьёт напрямую через системный Vibrator (VibrationEffect) — он
/// работает даже там, где системный `HapticFeedback` подавлен настройками
/// MIUI («обратная связь при касании»). На остальных платформах — фолбэк
/// на стандартный `HapticFeedback` из Flutter.
class Haptics {
  Haptics._();

  static const MethodChannel _channel = MethodChannel(
    'com.wetcorp.agysha/haptics',
  );

  /// Включена ли вибрация. Выключатель в настройках гасит ВСЕ отклики —
  /// и прямые вызовы, и плеск кнопок ([TapHapticsSplash]). По умолчанию
  /// включена: тактильная отдача — часть характера интерфейса.
  static bool enabled = true;

  static DateTime? _lastFire;

  // Alarm vibration has its own switch, independent of interface feedback.
  static Future<bool> alarmPreview() async {
    if (kIsWeb) return false;
    try {
      await _channel.invokeMethod<void>('alarmPreview');
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Лёгкий «клик» — выбор, отметка галочки.
  static Future<void> select() => _invoke('select');

  /// Лёгкий удар — обычная кнопка.
  static Future<void> light() => _invoke('light');

  /// Средний удар — переключения, ползунки.
  static Future<void> medium() => _invoke('medium');

  /// Сильный удар — ошибки, важные действия.
  static Future<void> heavy() => _invoke('heavy');

  /// Долгая вибрация конца таймера: две волны по ~0.5 с. Короткий
  /// «щелчок» `heavy()` человек в кармане не замечает.
  ///
  /// Идёт мимо [enabled]: выключатель в настройках гасит отклик
  /// ИНТЕРФЕЙСА, а завершение таймера — событие, которое надо заметить,
  /// как и звонок будильника.
  static Future<void> alert() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('alert');
    } catch (_) {
      try {
        await HapticFeedback.heavyImpact();
      } catch (_) {}
    }
  }

  static Future<void> _invoke(String kind) async {
    if (kIsWeb || !enabled) return;
    // Глобальный троттл: TapHapticsSplash бьёт на появлении плеска (tap-down),
    // а виджеты зовут Haptics сами на tap-up — без окна подавления один тап
    // давал бы двойную вибрацию.
    final now = DateTime.now();
    if (_lastFire != null &&
        now.difference(_lastFire!) < const Duration(milliseconds: 90)) {
      return;
    }
    _lastFire = now;
    try {
      await _channel.invokeMethod<void>(kind);
    } catch (_) {
      // Канал не зарегистрирован (например, на iOS) — системный фолбэк.
      try {
        switch (kind) {
          case 'select':
            await HapticFeedback.selectionClick();
          case 'medium':
            await HapticFeedback.mediumImpact();
          case 'heavy':
            await HapticFeedback.heavyImpact();
          case 'alert':
            await HapticFeedback.heavyImpact();
          default:
            await HapticFeedback.lightImpact();
        }
      } catch (_) {}
    }
  }
}

/// Тактильный отклик на тап по ЛЮБОМУ [InkResponse] (кнопки, плитки, вкладки):
/// Flutter сам по себе не вибрирует на кнопках, а на HyperOS системная
/// «обратная связь при касании» подавлена. Оборачивает штатный splashFactory
/// темы: плеск создаётся только при целевом нажатии, на скролл не реагирует.
///
/// Фаbrika реализована ПРЯМЫМ переопределением [create] с ПОЛНОЙ сигнатурой
/// и пробросом всех аргументов в вложенную фабрику. Прежний путь через
/// `noSuchMethod` + `Function.apply` молча падал (не совпадала сигнатура),
/// и отдача кнопок терялась целиком — «хаптика не работает вовсе».
class TapHapticsSplash implements InteractiveInkFeatureFactory {
  const TapHapticsSplash(this._inner);

  final InteractiveInkFeatureFactory _inner;

  @override
  InteractiveInkFeature create({
    required Offset position,
    required RenderBox referenceBox,
    required MaterialInkController controller,
    required Color color,
    required TextDirection textDirection,
    double? radius,
    bool containedInkWell = false,
    ShapeBorder? customBorder,
    BorderRadius? borderRadius,
    VoidCallback? onRemoved,
    RectCallback? rectCallback,
  }) {
    // Бьём лёгкую вибрацию ТОЛЬКО на целевом тапе: создаётся Feature
    // (вместе с плеском) и сразу идёт Haptics.light(), сам плеск рисует
    // штатная фабрика темы.
    unawaited(Haptics.light());
    return _inner.create(
      position: position,
      referenceBox: referenceBox,
      controller: controller,
      color: color,
      textDirection: textDirection,
      radius: radius,
      containedInkWell: containedInkWell,
      customBorder: customBorder,
      borderRadius: borderRadius,
      onRemoved: onRemoved,
      rectCallback: rectCallback,
    );
  }
}
