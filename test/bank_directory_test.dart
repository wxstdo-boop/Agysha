import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agysha/services/bank_registry.dart';
import 'package:agysha/utils/bank_directory_data.dart';
import 'package:agysha/widgets/bank_directory.dart';
import 'package:agysha/widgets/tilt_surface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TestDirectory extends BankDirectoryController {
  int pulls = 0;
  @override
  Future<bool> refresh({bool force = false}) async {
    if (force) pulls++;
    await Future<void>.delayed(const Duration(milliseconds: 220));
    value = BankRegistry(
      value.names,
      '27.12.2026, 00:00 МСК',
      identityCodes: value.identityCodes,
    );
    return true;
  }
}

void main() {
  test('Условия выпуска отделены от прямых заявок', () {
    for (final entry in cardGuides.entries) {
      expect(virtualCards, contains(entry.key));
      expect(virtualCardApplications.containsKey(entry.key), isFalse);
      expect(Uri.parse(entry.value.url).scheme, 'https');
      expect(
        licensedBankNames,
        contains(directoryResults(entry.key, licensedBankNames).single),
      );
    }
  });
  test('Оформление привязано к точному имени и странице продукта', () {
    final entries = directoryResults('', licensedBankNames);
    for (final entry in virtualCardApplications.entries) {
      if (virtualCards.containsKey(entry.key)) {
        final issuer = directoryResults(entry.key, licensedBankNames).single;
        expect(entries, contains(issuer));
        expect(entries, isNot(contains(entry.key)));
      } else {
        expect(entries, contains(entry.key));
      }
      final uri = Uri.parse(entry.value);
      expect(uri.scheme, 'https');
      expect(uri.pathSegments.first, isNotEmpty);
      expect(uri.hasQuery, isFalse);
      expect(uri.host, isIn(['mtsdengi.ru', 'yoomoney.ru', 'bank.ozon.ru']));
    }
    expect(
      virtualCardApplications['ООО "ОЗОН Банк"'],
      'https://bank.ozon.ru/promo/cards/',
    );
    expect(
      virtualCardApplications['ПАО "МТС-Банк"'],
      'https://mtsdengi.ru/karti/debet-mts-dengi-virtual/',
    );
    expect(virtualCardApplications['Цифровая карта Райффайзенбанка'], isNull);
    expect(virtualCards.containsKey('Скидка везде Mir Digital'), isFalse);
    expect(
      virtualCardApplications['Карта ЮMoney для онлайн-шопинга'],
      'https://yoomoney.ru/cards/onlinevirtual',
    );
  });

  testWidgets(
    'окно движется постепенно в обе стороны при изменении клавиатуры',
    (tester) async {
      const panel = ValueKey('inset-card');
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showWalletCard(context, const SizedBox.expand(key: panel)),
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();
      double y() => tester.getTopLeft(find.byKey(panel)).dy;
      final start = y();
      tester.view.viewInsets = FakeViewPadding(
        bottom: 230 * tester.view.devicePixelRatio,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final rising = y();
      await tester.pumpAndSettle();
      final high = y();
      expect(rising, inExclusiveRange(high, start));
      tester.view.resetViewInsets();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(y(), inExclusiveRange(high, start));
      await tester.pumpAndSettle();
      expect(y(), closeTo(start, .01));
    },
  );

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
        '<tr><td>1</td><td></td><td>1326</td><td>1027700067328</td>'
            '<td><a href="/finorg/foinfo/?ogrn=1027700067328">АО "АЛЬФА-БАНК"</a></td>'
            '<td>АО</td><td>03.01.1991</td><td>Действующая</td><td></td></tr>',
        for (var i = 2; i <= 301; i++) row(i, '', 'Действующая'),
        row(1027700067328, '', 'Действующая'),
        row(302, 'НКО', 'Действующая'),
        row(303, '', 'Отозвана'),
      ].join();
      final live = BankRegistry.parse(
        utf8.encode('$heading<table>$rows</table>'),
      );
      expect(live.names, hasLength(301));
      expect(live.names.last, 'Банк & 301');
      expect(live.identityCodes['АО "АЛЬФА-БАНК"'], '1326:1027700067328');
      expect(live.creditRatingFor('АО "АЛЬФА-БАНК"')?.value, 'AAA(RU)');
      expect(live.creditRatingFor('ПАО Сбербанк'), isNull);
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
    expect(bankCreditRatings.length, greaterThanOrEqualTo(16));
    expect(
      bankCreditRatings.values.map((r) => r.identity).toSet(),
      hasLength(bankCreditRatings.length),
    );
    expect(bankCreditRatings['АО "Райффайзенбанк"']?.value, 'AAA(RU)');
    expect(bankCreditRatings['АО «ТелеПорт Банк»']?.value, 'BB-(RU)');
    expect(licensedBankNames, containsAll(bankCreditRatings.keys));
    for (final entry in bankCreditRatings.entries) {
      expect(BankRegistry.bundled.creditRatingFor(entry.key), entry.value);
      expect(Uri.parse(entry.value.disclosure).scheme, 'https');
      expect(Uri.parse(entry.value.registry).host, 'www.cbr.ru');
    }
    const wrongIdentity = BankRegistry(
      ['АО "АЛЬФА-БАНК"'],
      bankDirectoryAsOf,
      identityCodes: {'АО "АЛЬФА-БАНК"': '1234:0000000000000'},
    );
    expect(wrongIdentity.creditRatingFor('АО "АЛЬФА-БАНК"'), isNull);
  });

  test('search is insensitive to case and surrounding whitespace', () {
    expect(searchLicensedBanks(''), hasLength(301));
    expect(
      directoryResults('ТестБанк', ['АО «ТестБанк»', 'АО "ТестБанк"']),
      hasLength(1),
    );
    expect(searchLicensedBanks('  алтайкапиталбанк  '), [
      'ООО КБ "Алтайкапиталбанк"',
    ]);
    expect(searchLicensedBanks('Нет такого банка 847356'), isEmpty);
  });

  test('wallet aliases, clean bank labels and alphabetical ordering', () {
    final money = directoryResults('YooMoney', licensedBankNames).single;
    expect(shortBankName(money), 'ЮМани');
    for (final name in [
      money,
      'Карта ЮMoney для онлайн-шопинга',
      'Виртуальная карта ЮМани',
    ]) {
      expect(p2pPersonFriendly(name), isFalse);
    }
    // В 2026-м ни один банк не заявляет лояльности к P2P: отметка
    // ставится только по отзывам, а не тем, кого фиксируют на 161-ФЗ.
    for (final name in [
      'Т-Банк',
      'Тинькофф Банк',
      'Виртуальная Black',
      'Виртуальная Платинум Т-Банка',
      'Сбербанк',
      'Цифровая СберКарта',
      'ВТБ',
      'Цифровая карта ВТБ',
      'Альфа-Банк',
      'Цифровая Альфа-Карта',
      'Озон Банк',
    ]) {
      expect(p2pPersonFriendly(name), isFalse, reason: name);
    }
    for (final name in [
      'Райффайзенбанк',
      'Цифровая карта Райффайзенбанка',
      'МТС Банк',
      'Виртуальная МТС Деньги',
      'Wallet в Telegram',
      'CryptoBot',
    ]) {
      expect(p2pPersonFriendly(name), isTrue, reason: name);
    }
    expect(directoryResults('юмани', licensedBankNames), [money]);
    for (final product in virtualCards.keys) {
      expect(
        directoryResults(product, licensedBankNames),
        hasLength(1),
        reason: product,
      );
    }
    expect(directoryResults('виртуальная', licensedBankNames), hasLength(24));
    final banks = directoryResults('', licensedBankNames);
    final total =
        licensedBankNames.length +
        walletOperators.length +
        telegramWallets.length;
    expect(banks.toSet().length, total);
    expect(
      shortBankName('ООО КБ "Алтайкапиталбанк"'),
      'ООО КБ Алтайкапиталбанк',
    );
    expect(shortBankName('"Банк "МБА-МОСКВА" ООО'), 'Банк МБА-МОСКВА ООО');
    expect(directoryResults('«алтайкапиталбанк»', licensedBankNames), [
      'ООО КБ "Алтайкапиталбанк"',
    ]);
    expect(
      banks
          .map(shortBankName)
          .every((name) => !RegExp(r'["«»„“”]').hasMatch(name)),
      isTrue,
    );
    final sorted = banks
        .map((name) => shortBankName(name).toLowerCase().replaceAll('ё', 'е'))
        .toList();
    expect(sorted, orderedEquals([...sorted]..sort()));
  });

  testWidgets('МТС Банк показывает действие и отметку в одной строке', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = _TestDirectory()
      ..value = BankRegistry(['ПАО "МТС-Банк"'], '31.12.2026');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BankDirectorySection(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Всего:').first);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('ПАО "МТС-Банк"'));
    final scroll = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(row, 180, scrollable: scroll);
    await tester.pumpAndSettle();
    Offset center(String label) =>
        tester.getCenter(find.descendant(of: row, matching: find.text(label)));
    final apply = center('Оформить');
    final badge = center('Реже блокируют');
    expect(apply.dy, closeTo(badge.dy, 2));
    expect(apply.dx, lessThan(badge.dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline ratings stay readable on narrow screens without stars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'wallet.personal.p2p.v1': '{"ООО НКО ЮМани":5}',
    });
    final controller = _TestDirectory();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BankDirectorySection(controller: controller)),
      ),
    );
    final total =
        licensedBankNames.length +
        walletOperators.length +
        telegramWallets.length;
    await tester.pump(const Duration(milliseconds: 180));
    final slot = find.byKey(const ValueKey('count-Всего'));
    final partial = find.descendant(
      of: slot,
      matching: find.textContaining(RegExp(r'^[0-9]{2}$')),
    );
    final anchor = tester.getCenter(partial.first);
    expect(anchor.dx, closeTo(tester.getCenter(slot).dx, .01));
    await tester.pumpAndSettle();
    final button = find.descendant(
      of: find.byKey(const ValueKey('count-Всего')),
      matching: find.text('$total'),
    );
    expect(tester.getCenter(button), anchor);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Кредитные рейтинги АКРА • выборочно'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    expect(find.textContaining('Мои оценки P2P'), findsNothing);
    expect(find.text('Нет данных АКРА'), findsNothing);
    final caption = find.text('Только с рейтингом');
    double width() =>
        tester.getTopRight(caption).dx - tester.getTopLeft(caption).dx;
    final texture = find
        .ancestor(of: caption, matching: find.byType(TiltLabel))
        .first;
    Object? ink() => TiltLabel.debugInk(tester.renderObject(texture));
    final originalColor = tester.widget<Text>(caption).style!.color;
    final initialInk = ink();
    expect(initialInk, isNotNull);
    final originalWidth = width();
    final layoutWidth = tester.getSize(caption).width;
    final start = tester.getTopLeft(caption).dx;
    await tester.tap(find.byType(FilterChip));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('count-Найдено')),
        matching: find.text('$total'),
      ),
      findsOneWidget,
    );
    final moving = tester.getTopLeft(caption).dx;
    expect(width(), lessThan(originalWidth));
    expect(tester.getSize(caption).width, closeTo(layoutWidth, .01));
    final glass = find
        .ancestor(of: find.byType(FilterChip), matching: find.byType(Stack))
        .first;
    final surface = find.descendant(
      of: glass,
      matching: find.byKey(const ValueKey('key_glass')),
    );
    final plane = tester.renderObject<RenderBox>(surface).getTransformTo(null);
    final label = tester.renderObject<RenderBox>(caption).getTransformTo(null);
    // The full label fits on a narrow phone via a uniform scale.
    // Compare the actual tilt after removing that constant fit factor.
    final fit = originalWidth / layoutWidth;
    expect(plane.entry(2, 1), closeTo(label.entry(2, 1) / fit, .00001));
    expect(plane.entry(2, 1).abs(), greaterThan(.001));
    for (var i = 0; i < 24; i++) {
      expect(tester.widget<Text>(caption).style!.color, originalColor);
      expect(
        ink(),
        same(initialInk),
        reason: 'glyph texture changed on frame $i',
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(moving, inExclusiveRange(start, tester.getTopLeft(caption).dx));
    final ratedOrLoyal = directoryResults('', licensedBankNames)
        .where(
          (name) =>
              BankRegistry.bundled.creditRatingFor(name) != null ||
              p2pPersonFriendly(name) ||
              virtualCardApplications.containsKey(name),
        )
        .length;
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('count-Найдено')),
        matching: find.text('$ratedOrLoyal'),
      ),
      findsOneWidget,
    );
    final filteredSlot = find.byKey(const ValueKey('count-Найдено'));
    final countInk = find.descendant(
      of: filteredSlot,
      matching: find.byType(Text),
    );
    expect(
      tester.getCenter(countInk).dx,
      closeTo(tester.getCenter(filteredSlot).dx, .01),
    );
    await tester.tap(find.byType(FilterChip));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(caption).dx, closeTo(start, .1));
    expect(find.byType(PopupMenuButton<int>), findsNothing);
    final field = find.byType(TextField);
    await tester.enterText(field, 'московский кредитный банк');
    await tester.pumpAndSettle();
    expect(find.text('A+(RU)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.enterText(field, 'альфа-банк');
    await tester.pumpAndSettle();
    expect(find.text('AAA(RU)'), findsOneWidget);
    await tester.enterText(field, 'Юмани');
    await tester.pumpAndSettle();
    expect(find.text('ЮМани'), findsOneWidget);
    expect(find.text('Оформить'), findsWidgets);
    expect(find.text('Оператор ЭДС'), findsOneWidget);
    expect(find.byIcon(Icons.star_border_rounded), findsNothing);
    expect(find.text('AAA(RU)'), findsNothing);
    expect(find.text('A+(RU)'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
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
      final total =
          licensedBankNames.length +
          walletOperators.length +
          telegramWallets.length;
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('count-Всего')),
          matching: find.text('$total'),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('count-Всего')),
          matching: find.text('$total'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('count-Найдено')),
          matching: find.text('$total'),
        ),
        findsOneWidget,
      );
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
        expect(
          find.text('Реестр ЦБ • 27.12.2026', skipOffstage: false),
          findsNWidgets(2),
        );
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
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('count-Найдено')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(find.text('ООО КБ Алтайкапиталбанк'), findsOneWidget);
      expect(find.text('Нет рейтинга'), findsNothing);
      expect(find.text('Без рейтинга'), findsNothing);
      expect(find.text('Пополнить'), findsNothing);
      expect(find.text('Вывести'), findsNothing);
      await tester.enterText(find.byType(TextField), 'нет такого банка 847356');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('count-Найдено')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
      expect(find.text('Ничего не найдено 🎃'), findsOneWidget);
    },
  );
}
