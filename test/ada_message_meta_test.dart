import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/ada_message_meta.dart';
import 'package:agysha/widgets/ai_guide.dart';

/// Подписи под ответами Ады: дата отправки только числами и зелёная
/// VIP-таблетка для своего ключа Agnes.
void main() {
  Widget host(Widget child, {Locale locale = const Locale('ru')}) {
    return LocaleProvider(
      locale: locale,
      child: MaterialApp(
        home: Scaffold(body: Center(child: child)),
      ),
    );
  }

  test('дата отправки — только числа, полный год всегда', () {
    expect(
      adaSentDateLabel(DateTime(2026, 12, 6, 16, 12).millisecondsSinceEpoch),
      '06.12.2026',
    );
    expect(
      adaSentDateLabel(DateTime(2025, 1, 9).millisecondsSinceEpoch),
      '09.01.2025',
    );
  });

  testWidgets('под ответом Ады «Отправлено» с числом', (tester) async {
    await tester.pumpWidget(
      host(
        AdaSentStamp(
          sentAt: DateTime(2026, 12, 6, 16, 12).millisecondsSinceEpoch,
        ),
      ),
    );
    expect(
      find.text('Доставлено голубиной почтой 🕊️ 06.12.2026'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.done_rounded), findsOneWidget);
  });

  testWidgets('отметка раскрывает высоту без скачка', (tester) async {
    const receipt = ValueKey('receipt');
    Widget build(bool visible) => host(
      AdaReceiptReveal(
        key: receipt,
        visible: visible,
        child: SizedBox(
          width: 100,
          height: 24,
          child: Text(visible ? "12:45" : ""),
        ),
      ),
    );
    final finder = find.byKey(receipt);
    await tester.pumpWidget(build(false));
    expect(tester.getSize(finder).height, 0);
    await tester.pumpWidget(build(true));
    expect(tester.getSize(finder).height, 0);
    await tester.pump(const Duration(milliseconds: 160));
    expect(tester.getSize(finder).height, inExclusiveRange(0, 24));
    await tester.pumpAndSettle();
    expect(tester.getSize(finder).height, 24);
    await tester.pumpWidget(build(false));
    expect(tester.getSize(finder).height, 24);
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.text("12:45"), findsOneWidget);
    expect(tester.getSize(finder).height, inExclusiveRange(0, 24));
    await tester.pumpAndSettle();
    expect(tester.getSize(finder).height, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('VIP стоит вплотную к модели даже в широкой строке', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const SizedBox(
          width: 400,
          child: AdaStatusLine(
            busy: false,
            model: 'Agnes • flash',
            vip: true,
            style: TextStyle(),
          ),
        ),
      ),
    );
    final gap =
        tester.getTopLeft(find.byType(AdaVipBadge)).dx -
        tester.getTopRight(find.text('Agnes • flash')).dx;
    expect(gap, closeTo(4, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('модель, VIP и статус не скачут при смене ширины', (
    tester,
  ) async {
    final busy = ValueNotifier(false);
    addTearDown(busy.dispose);
    const model = 'Agnes • mini';
    await tester.pumpWidget(
      host(
        SizedBox(
          width: 230,
          child: Align(
            alignment: Alignment.centerLeft,
            child: ValueListenableBuilder<bool>(
              valueListenable: busy,
              builder: (context, active, _) => AdaStatusLine(
                busy: active,
                model: model,
                vip: true,
                style: const TextStyle(),
              ),
            ),
          ),
        ),
      ),
    );
    final modelLabel = find.text(model);
    final busyLabel = find.text('Ада отвечает…');
    final badge = find.byType(AdaVipBadge);
    final start = tester.getTopLeft(modelLabel).dx;
    final badgeStart = tester.getTopLeft(badge).dx;

    for (final active in [true, false]) {
      busy.value = active;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 170));
      expect(tester.getTopLeft(modelLabel).dx, closeTo(start, 0.1));
      expect(tester.getTopLeft(busyLabel).dx, closeTo(start, 0.1));
      expect(tester.getTopLeft(badge).dx, closeTo(badgeStart, 0.1));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(active ? busyLabel : modelLabel).dx,
        closeTo(start, 0.1),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('VIP-таблетка зелёная и полупрозрачная', (tester) async {
    await tester.pumpWidget(host(const AdaVipBadge()));
    final label = find.text('VIP');
    expect(label, findsOneWidget);
    expect(
      tester.widget<Text>(label).style!.color!.a,
      inExclusiveRange(0.65, 0.80),
    );
    final decoration =
        tester
                .widget<Container>(
                  find.descendant(
                    of: find.byType(AdaVipBadge),
                    matching: find.byType(Container),
                  ),
                )
                .decoration!
            as BoxDecoration;
    expect(decoration.gradient, isA<LinearGradient>());
    expect(decoration.color!.a, lessThan(0.04));
    final gradient = decoration.gradient! as LinearGradient;
    expect(gradient.colors.first.a, greaterThan(gradient.colors.last.a));
    expect(decoration.boxShadow, isNotEmpty);
    expect(decoration.border, isA<Border>());
  });
}
