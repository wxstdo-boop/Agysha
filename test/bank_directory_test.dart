import 'package:agysha/utils/bank_directory_data.dart';
import 'package:agysha/widgets/bank_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('official snapshot contains 301 distinct bank names', () {
    expect(licensedBankNames, hasLength(301));
    expect(licensedBankNames.toSet(), hasLength(301));
    expect(licensedBankNames.every((name) => name.trim().isNotEmpty), isTrue);
    expect(bankDirectoryAsOf, '26.12.2026, 00:00 МСК');
    expect(Uri.parse(bankDirectorySource).host, 'www.cbr.ru');
  });

  test('search is insensitive to case and surrounding whitespace', () {
    expect(searchLicensedBanks(''), hasLength(301));
    expect(
      searchLicensedBanks('  алтайкапиталбанк  '),
      ['ООО КБ "Алтайкапиталбанк"'],
    );
    expect(searchLicensedBanks('Нет такого банка 847356'), isEmpty);
  });

  testWidgets('directory opens with count and filters without payment actions',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: BankDirectorySection()),
      ),
    );
    expect(find.text('Действующих банков: 301'), findsOneWidget);
    await tester.tap(find.text('Действующих банков: 301'));
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 301'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      'алтайкапиталбанк',
    );
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 1'), findsOneWidget);
    expect(find.text('ООО КБ "Алтайкапиталбанк"'), findsOneWidget);
    expect(find.text('Пополнить'), findsNothing);
    expect(find.text('Вывести'), findsNothing);
    await tester.enterText(find.byType(TextField), 'нет такого банка 847356');
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 0'), findsOneWidget);
    expect(find.text('Ничего не найдено'), findsOneWidget);
  });
}
