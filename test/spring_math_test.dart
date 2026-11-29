import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/utils/spring_math.dart';

/// Пружина наклона и окон: шаг обязан оставаться устойчивым при просевшем
/// кадре — раньше явная схема при dt = 33 мс разлеталась и окно улетало.
void main() {
  test('большой dt не разлетается и не даёт NaN', () {
    var value = 0.0;
    var velocity = 0.0;
    for (var i = 0; i < 40; i++) {
      final step = criticallyDampedStep(
        value: value,
        velocity: velocity,
        target: 500,
        omega: 34,
        dt: 0.1,
      );
      value = step.value;
      velocity = step.velocity;
      expect(value.isFinite, isTrue);
      expect(velocity.isFinite, isTrue);
      expect(value, lessThanOrEqualTo(500.5));
      expect(value, greaterThan(-0.5));
    }
    expect(value, closeTo(500, 1));
    expect(velocity.abs(), lessThan(1));
  });

  test('обычный кадр доходит до цели за ~3/omega без перелёта', () {
    var value = 0.0;
    var velocity = 0.0;
    var maxValue = 0.0;
    for (var i = 0; i < 60; i++) {
      final step = criticallyDampedStep(
        value: value,
        velocity: velocity,
        target: 100,
        omega: 16,
        dt: 1 / 120,
      );
      value = step.value;
      velocity = step.velocity;
      maxValue = math.max(maxValue, value);
    }
    expect(value, closeTo(100, 0.5));
    expect(maxValue, lessThanOrEqualTo(100.0001));
  });
}
