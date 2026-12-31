import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Раунд «оптимизация под 120 Гц + закрытие чата Ады».
///
/// Замер кадров считал бюджет по константе 16.6 мс даже на 120-герцовом
/// экране: кадры в 12 мс проходили как нормальные, «торможение» декора
/// никогда не включалось, и на Realme 14 5G приложение лагало «иногда».
void main() {
  final probe = File('lib/utils/jank_probe.dart').readAsStringSync();
  final press = File('lib/widgets/press_scale.dart').readAsStringSync();
  final chat = File('lib/widgets/ai_guide.dart').readAsStringSync();

  test('бюджет кадра считается от частоты экрана', () {
    expect(
      probe.contains('static const double budgetMs = 16.6;'),
      isFalse,
      reason: 'константа 16.6 мс врёт на 120 Гц',
    );
    // Бюджет обязан считаться в момент чтения: кэш оставлял на панели
    // бюджет старта 8.3 мс рядом с темпом 20 мс.
    expect(
      probe.contains('static double get budgetMs => _computeBudget();'),
      isTrue,
    );
    expect(
      probe.contains('1000.0 / hz'),
      isTrue,
      reason: 'бюджет = период кадра экрана',
    );
  });

  test('нагрузка и торможение декора считаются от бюджета', () {
    expect(probe.contains('final over = _load - b * 0.62;'), isTrue);
    expect(
      probe.contains('(over / (b * 1.10)).clamp(0.0, 1.0)'),
      isTrue,
      reason: 'порог должен ехать вместе с бюджетом, а не с 6 мс',
    );
  });

  test('«Оптимизация» не выключает 3D-наклон', () {
    // Наклон — прямой отклик на палец, а не декоративный цикл: перспектива
    // живёт только пока касание. Выключать её в «Оптимизации» значило
    // ломать ощущение интерфейса на слабых устройствах.
    expect(
      press.contains('!PerfPrefs.active'),
      isFalse,
      reason: 'наклон не должен зависеть от режима оптимизации',
    );
    expect(
      press.contains('!widget.enableTilt ||'),
      isTrue,
      reason: 'выключает наклон только системное «уменьшение движения»',
    );
    expect(
      press.contains('MotionPrefs.shouldReduceMotion'),
      isTrue,
      reason: 'системное «уменьшение движения» обязано выключать наклон',
    );
  });

  test('чат Ады закрывается без остатка затемнения', () {
    expect(chat.contains('barrierColor: Colors.transparent'), isTrue);
    expect(
      chat.contains('reverseDuration: const Duration(milliseconds: 150)'),
      isTrue,
      reason: 'длинный reverse держал полупрозрачный хвост после складки',
    );
    expect(
      chat.contains('if (!mounted || _popped) return;'),
      isTrue,
      reason: 'двойной pop уносил экран под листом',
    );
  });

  test('закрытие жестом не перезапускает складку', () {
    final fold = chat.indexOf('void _onFoldEnd(');
    final cancel = chat.indexOf('void _onFoldCancel(', fold);
    expect(fold, greaterThanOrEqualTo(0));
    expect(cancel, greaterThan(fold));
    expect(
      chat.substring(fold, cancel),
      contains('_requestClose(fromDrag: true);'),
    );

    final close = chat.indexOf('void _requestClose(');
    final dispose = chat.indexOf('void dispose(', close);
    expect(close, greaterThanOrEqualTo(0));
    expect(dispose, greaterThan(close));
    final body = chat.substring(close, dispose);
    final guard = body.indexOf('if (_closing || !mounted) return;');
    final mark = body.indexOf('_closing = true;');
    final animate = body.indexOf('_animateFold(');
    expect(guard, greaterThanOrEqualTo(0));
    expect(mark, greaterThan(guard));
    expect(animate, greaterThan(mark));
  });
}
