import 'dart:convert';
import 'package:agysha/services/bank_registry.dart';
import 'package:agysha/utils/bank_directory_data.dart';
import 'package:agysha/widgets/bank_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TestDirectory extends BankDirectoryController {
  int pulls = 0;
  @override
  Future<bool> refresh({bool force = false}) async {
    if (force) pulls++;
    await Future<void>.delayed(const Duration(milliseconds: 220));
    value = BankRegistry(value.names, '27.12.2026, 00:00 МСК');
    return true;
  }
}

void main() {
  test(
    'live registry excludes non-banks, inactive licences and broken pages',
    () {
      String row(int i, String type, String status) =>
          '<tr><td>$i</td><td>$type</td><td>42</td><td>$i</td>'
          '<td><a href="/finorg/foinfo/?ogrn=$i">Банк &amp; $i</a></td>'
          '<td>ООО</td><td>01.01.2012</td><td>$status</td><td></td></tr>';
      const heading =
          '<title>Реестр по состоянию на 26.12.2026 (00:00 МСК)</title>';
      final rows = [
        for (var i = 1; i <= 301; i++) row(i, '', 'Действующая'),
        row(302, 'НКО', 'Действующая'),
        row(303, '', 'Отозвана'),
      ].join();
      final live = BankRegistry.parse(
        utf8.encode('$heading<table>$rows</table>'),
      );
      expect(live.names, hasLength(301));
      expect(live.names.last, 'Банк & 301');
      expect(live.date, bankDirectoryAsOf);
      expect(
        () => BankRegistry.parse(utf8.encode('$heading<table></table>')),
        throwsFormatException,
      );
    },
  );

  test('official snapshot contains 301 distinct bank names', () {
    expect(licensedBankNames, hasLength(301));
    expect(licensedBankNames.toSet(), hasLength(301));
    expect(licensedBankNames.every((name) => name.trim().isNotEmpty), isTrue);
    expect(bankDirectoryAsOf, '26.12.2026, 00:00 МСК');
    expect(Uri.parse(bankDirectorySource).host, 'www.cbr.ru');
  });

  test('search is insensitive to case and surrounding whitespace', () {
    expect(searchLicensedBanks(''), hasLength(301));
    expect(searchLicensedBanks('  алтайкапиталбанк  '), [
      'ООО КБ "Алтайкапиталбанк"',
    ]);
    expect(searchLicensedBanks('Нет такого банка 847356'), isEmpty);
  });

  testWidgets(
    'directory opens with count and filters without payment actions',
    (tester) async {
      final controller = _TestDirectory();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: BankDirectorySection(controller: controller)),
        ),
      );
      expect(find.text('Действующих банков: 301'), findsOneWidget);
      await tester.tap(find.text('Действующих банков: 301'));
      await tester.pumpAndSettle();
      expect(find.text('Найдено: 301'), findsOneWidget);
      expect(find.byType(Scaffold), findsOneWidget);
      final list = find.byType(CustomScrollView);
      final scroll = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      for (final leading in [true, false]) {
        scroll.jumpTo(leading ? 0 : scroll.maxScrollExtent);
        await tester.pumpAndSettle();
        final drag = await tester.startGesture(tester.getCenter(list));
        await drag.moveBy(Offset(0, leading ? 30 : -30));
        await drag.moveBy(Offset(0, leading ? 95 : -95));
        await tester.pump();
        expect(scroll.outOfRange, isTrue);
        await drag.up();
        await tester.pumpAndSettle();
        expect(controller.pulls, 1);
        expect(find.byType(RefreshProgressIndicator), findsNothing);
        expect(find.text('ЦБ · 27.12.2026', skipOffstage: false), findsNWidgets(2));
        expect(scroll.outOfRange, isFalse);
      }
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      expect(
        tester.widget<TextField>(field).enableInteractiveSelection,
        isFalse,
      );
      await tester.enterText(field, 'а' * 40);
      expect(tester.widget<TextField>(field).controller!.text.length, 35);
      expect(find.textContaining('/35'), findsNothing);
      await tester.enterText(field, 'алта');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.enterText(field, 'алтайкапиталбанк');
      await tester.pumpAndSettle();
      expect(find.text('Найдено: 1'), findsOneWidget);
      expect(find.text('ООО КБ "Алтайкапиталбанк"'), findsOneWidget);
      expect(find.text('Пополнить'), findsNothing);
      expect(find.text('Вывести'), findsNothing);
      await tester.enterText(find.byType(TextField), 'нет такого банка 847356');
      await tester.pumpAndSettle();
      expect(find.text('Найдено: 0'), findsOneWidget);
      expect(find.text('Ничего не найдено'), findsOneWidget);
    },
  );
}
