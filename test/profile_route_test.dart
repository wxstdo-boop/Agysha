import 'dart:io';

import 'package:agysha/screens/wallet_screen.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/tilt_surface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('профиль открывается лёгкой проявкой, а не полным слайдом', () {
    final home = File('lib/screens/home_screen.dart').readAsStringSync();
    final routes = File('lib/utils/page_transitions.dart').readAsStringSync();
    expect(home, contains('profileRoute(const ProfileScreen())'));
    expect(routes, contains('Route<T> profileRoute<T>(Widget page)'));
    expect(routes, contains('FadeTransition('));
    expect(routes, contains('reverseTransitionDuration'));
  });

  test('список изменений открывается тем же переходом, что и настройки', () {
    final links = File('lib/screens/settings_links.dart').readAsStringSync();
    expect(links, contains('profileRoute(const ChangelogScreen())'));
    expect(links, isNot(contains('MaterialPageRoute')));
  });

  test(
    'статистика и питание открываются тем же переходом, что и настройки',
    () {
      final home = File('lib/screens/home_screen.dart').readAsStringSync();
      expect(home, contains('profileRoute(const RealityCheckStatsScreen())'));
      expect(home, contains('profileRoute(const NutritionScreen())'));
      expect(home, isNot(contains('MaterialPageRoute')));
    },
  );

  test('профиль содержит кнопку кошелька для P2P', () {
    final profile = File('lib/screens/profile_screen.dart').readAsStringSync();
    expect(profile, contains('profile_wallet_button'));
    expect(profile, contains('AGYЛЁК для P2P'));
    expect(profile, contains('profileRoute<void>(const WalletScreen())'));
  });

  testWidgets('кошелёк явно разделяет демо и реальное подключение провайдера', (
    tester,
  ) async {
    final wallet = File('lib/screens/wallet_screen.dart').readAsStringSync();
    expect(wallet, contains('Баланс кошелька'));
    expect(wallet, contains('Подключить СБП'));
    // The preview must not create/register/sign or move money on entry or tap.
    expect(wallet, isNot(contains('openOrCreate(')));
    expect(wallet, isNot(contains('TonWalletScreen(')));
    expect(wallet, isNot(contains('.getWallet(')));
    expect(wallet, isNot(contains('.payout(')));
    expect(wallet, isNot(contains('.topUp(')));
    expect(wallet, isNot(contains('Powered by')));
    expect(wallet, isNot(contains('https://sbp.nspk.ru/')));
    expect(wallet, isNot(contains('https://www.nspk.ru/sbp/')));

    await tester.pumpWidget(const MaterialApp(home: WalletScreen()));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('AGYЛЁК🦊'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('TON'), findsNothing);
    expect(find.text('— ₽'), findsOneWidget);
    final originalLeft = tester.getTopLeft(find.text('— ₽')).dx;
    await tester.tap(find.text('USDT'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('— USDT'), findsOneWidget);
    expect(tester.getTopLeft(find.text('— USDT')).dx, closeTo(originalLeft, .01));
    expect(find.text('USDT: кошелёк не подключён'), findsOneWidget);
    await tester.tap(find.text('₽'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('— ₽'), findsOneWidget);
    expect(tester.getTopLeft(find.text('— ₽')).dx, closeTo(originalLeft, .01));
    final settings = find.byIcon(Icons.settings_rounded);
    expect(find.ancestor(of: settings, matching: find.byType(Tooltip)), findsNothing);
    await tester.tap(settings);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.text('Настройки кошелька'), findsOneWidget);
    expect(find.textContaining('Режим просмотра'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    // The bank route can still be mounted during its reverse transition.
    // Always drive the wallet's own list, never a global Scrollable finder.
    final walletScroll = find
        .descendant(
          of: find.byType(WalletScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final label in [
      'Пополнить',
      'Как снять 115 и 161?',
      'Вывести',
      'Подключить СБП',
    ]) {
      final text = find.text(label);
      await tester.ensureVisible(text);
      expect(
        find.ancestor(of: text, matching: find.byType(TiltLabel)),
        findsOneWidget,
      );
      final press = tester.widget<PressScale>(
        find.ancestor(of: text, matching: find.byType(PressScale)),
      );
      expect(press.enableTilt, isTrue);
      expect(press.pressedScale, .90);
      final deep = label == 'Подключить СБП';
      expect(press.duration, Duration(milliseconds: deep ? 520 : 430));
      expect(press.releaseDuration, Duration(milliseconds: deep ? 760 : 680));
    }

    final help = find.text('Как снять 115 и 161?');
    await tester.ensureVisible(help);
    await tester.pump();
    expect(
      tester.getCenter(help).dx,
      inExclusiveRange(
        tester.getCenter(find.text('Пополнить')).dx,
        tester.getCenter(find.text('Вывести')).dx,
      ),
    );
    await tester.tap(help);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.text('Если вы торговали на криптобирже'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pump();
    for (final (label, message) in [
      ('Пополнить', 'Платёж не создан.'),
      ('Вывести', 'Средства не списаны.'),
    ]) {
      final action = find.text(label);
      await tester.ensureVisible(action);
      await tester.pump();
      await tester.tap(action);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.textContaining(message), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tapAt(const Offset(4, 4));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
    }
    expect(find.textContaining('Powered by'), findsNothing);
    expect(find.textContaining('интеграция планируется'), findsNothing);

    final banks = find.text('Всего: 323');
    await tester.scrollUntilVisible(banks, 200, scrollable: walletScroll);
    expect(banks, findsOneWidget);
    await tester.pump();
    await tester.ensureVisible(banks);
    await tester.pump();
    await tester.tap(banks);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Поиск по названию'), findsOneWidget);
    expect(find.text('Найдено: 323'), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(); // Dispose the outgoing MaterialPageRoute.
    expect(find.text('Поиск по названию'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Подключить СБП'),
      -200,
      scrollable: walletScroll,
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Подключить СБП'));
    await tester.pump();
    await tester.tap(find.text('Подключить СБП'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('О СБП'), findsNothing);
    expect(find.textContaining('СБП пока недоступна'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Понятно'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
