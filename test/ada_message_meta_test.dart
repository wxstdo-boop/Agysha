import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/ada_message_meta.dart';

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

  test('дата отправки — только числа, год только у старых сообщений', () {
    expect(
      adaSentDateLabel(
        DateTime(2026, 12, 6, 16, 12).millisecondsSinceEpoch,
        now: DateTime(2026, 12, 6),
      ),
      '06.12',
    );
    expect(
      adaSentDateLabel(
        DateTime(2025, 1, 9).millisecondsSinceEpoch,
        now: DateTime(2026, 12, 6),
      ),
      '09.01.25',
    );
  });

  testWidgets('под ответом Ады «Отправлено» с числом', (tester) async {
    await tester.pumpWidget(
      host(
        AdaSentStamp(
          sentAt: DateTime(2026, 12, 6, 16, 12).millisecondsSinceEpoch,
          now: DateTime(2026, 12, 6),
        ),
      ),
    );
    expect(find.text('Отправлено 06.12'), findsOneWidget);
    expect(find.byIcon(Icons.done_rounded), findsOneWidget);
  });

  testWidgets('VIP-таблетка зелёная и полупрозрачная', (tester) async {
    await tester.pumpWidget(host(const AdaVipBadge()));
    expect(find.text('VIP'), findsOneWidget);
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
    expect(decoration.gradient, isNull);
    expect(decoration.color, isNotNull);
    expect(decoration.color!.a, lessThan(0.3));
    expect(decoration.border, isA<Border>());
  });
}
