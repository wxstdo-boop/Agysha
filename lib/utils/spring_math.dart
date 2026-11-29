import 'dart:math' as math;

/// Один шаг критически задемпфированной пружины.
///
/// Считается по точному решению x(t) = (x₀ + B·t)·e^(−ω·t), а не явной
/// схемой Эйлера. У Эйлера при просевшем кадре (dt в десятки миллисекунд)
/// множитель 2·ω·dt переваливает за 2, шаг разлетается: наклон и окна
/// начинали дрожать и улетать за кромку. Точное решение устойчиво при
/// любом dt, поэтому рывок кадра не превращается в рывок анимации.
///
/// [omega] — жёсткость, 1/с: покой наступает примерно за 3–4 / [omega].
({double value, double velocity}) criticallyDampedStep({
  required double value,
  required double velocity,
  required double target,
  required double omega,
  required double dt,
}) {
  if (dt <= 0 || omega <= 0) return (value: value, velocity: velocity);
  final x = value - target;
  final b = velocity + omega * x;
  final e = math.exp(-omega * dt);
  return (
    value: target + (x + b * dt) * e,
    velocity: (velocity - b * omega * dt) * e,
  );
}
