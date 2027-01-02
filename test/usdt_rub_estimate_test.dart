import 'package:agysha/services/ton_service.dart';
import 'package:agysha/widgets/usdt_rub_estimate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Рублёвая подпись баланса: живой курс остаётся как есть, а в скобках
/// показываем ориентир по 96 ₽ (середина коридора 95–97 ₽).
void main() {
  test('ориентир по 96 ₽ считает целые рубли и округляет', () {
    expect(usdtReferenceRubRateLow, 95);
    expect(usdtReferenceRubRate, 96);
    expect(usdtReferenceRubRateHigh, 97);

    expect(usdtRubles(BigInt.from(40 * 1000000)), 3840);
    expect(usdtRubles(BigInt.zero), 0);
    expect(usdtRubles(BigInt.from(500000)), 48);
    // 0,0052 USDT × 96 = 0,4992 ₽ → 0; 0,0053 × 96 = 0,5088 ₽ → 1.
    expect(usdtRubles(BigInt.from(5200)), 0);
    expect(usdtRubles(BigInt.from(5300)), 1);
  });

  testWidgets('живой курс и ориентир в скобках соседствуют', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UsdtRubEstimate(
          amount: BigInt.from(40 * 1000000),
          rate: 8171,
          owner: 'addr-1',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('≈ 3 268,40'), findsOneWidget);
    expect(find.text(' (3 840 по 96)'), findsOneWidget);
    expect(find.text(' / 50 000 ₽'), findsOneWidget);
  });

  testWidgets('без живого курса остаётся «—» и ориентир по 96', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UsdtRubEstimate(
          amount: BigInt.from(40 * 1000000),
          rate: null,
          owner: 'addr-1',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('—'), findsOneWidget);
    expect(find.text(' (3 840 по 96)'), findsOneWidget);
  });

  testWidgets('до загрузки баланса скобок нет', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UsdtRubEstimate(amount: null, rate: null),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('—'), findsOneWidget);
    expect(find.textContaining('по 96'), findsNothing);
  });
}
