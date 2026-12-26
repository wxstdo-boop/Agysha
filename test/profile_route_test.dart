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

  test('статистика и питание открываются тем же переходом, что и настройки', () {
    final home = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(home, contains('profileRoute(const RealityCheckStatsScreen())'));
    expect(home, contains('profileRoute(const NutritionScreen())'));
    expect(home, isNot(contains('MaterialPageRoute')));
  });

  test('профиль содержит кнопку кошелька для P2P', () {
    final profile = File('lib/screens/profile_screen.dart').readAsStringSync();
    expect(profile, contains('profile_wallet_button'));
    expect(profile, contains('AGYЛЁК для P2P'));
    expect(profile, contains('profileRoute<void>(const WalletScreen())'));
  });

  testWidgets('кошелёк явно разделяет демо и реальное подключение провайдера',
      (tester) async {
    final wallet = File('lib/screens/wallet_screen.dart').readAsStringSync();
    expect(wallet, contains('Баланс кошелька'));
    expect(wallet, contains('Подключить СБП'));
    expect(wallet, contains('Лимит вывода '));
    expect(wallet, contains('Серверная часть приложения'));
    expect(wallet, contains('Ключи не входят в APK.'));
    expect(wallet, contains('https://sbp.nspk.ru/'));
    expect(wallet, isNot(contains('https://www.nspk.ru/sbp/')));

    await tester.pumpWidget(const MaterialApp(home: WalletScreen()));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('AGYЛЁК🦊'), findsOneWidget);
    // The bank route can still be mounted during its reverse transition.
    // Always drive the wallet's own list, never a global Scrollable finder.
    final walletScroll = find.descendant(
      of: find.byType(WalletScreen),
      matching: find.byType(Scrollable),
    ).first;
    for (final label in ['Пополнить', 'Вывести', 'Подключить СБП']) {
      final text = find.text(label);
      await tester.ensureVisible(text);
      expect(find.ancestor(of: text, matching: find.byType(TiltLabel)),
          findsOneWidget);
      final press = tester.widget<PressScale>(
        find.ancestor(of: text, matching: find.byType(PressScale)),
      );
      expect(press.enableTilt, isTrue);
      expect(press.duration, const Duration(milliseconds: 300));
      expect(press.releaseDuration, const Duration(milliseconds: 500));
    }

    final footer = find.text('Soon · TalkBank (planned) · P2P not connected');
    await tester.scrollUntilVisible(footer, 200, scrollable: walletScroll);
    expect(footer, findsOneWidget);
    expect(find.text('Soon by TalkBank and P2P'), findsNothing);

    final banks = find.text('Действующих банков: 301');
    await tester.scrollUntilVisible(banks, -200, scrollable: walletScroll);
    expect(banks, findsOneWidget);
    await tester.tap(banks);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Поиск по названию'), findsOneWidget);
    expect(find.text('Найдено: 301'), findsOneWidget);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(); // Dispose the outgoing MaterialPageRoute.
    expect(find.text('Поиск по названию'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Подключить СБП'),
      -200,
      scrollable: walletScroll,
    );
    await tester.tap(find.text('Подключить СБП'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    final info = find.text('О СБП');
    expect(info, findsOneWidget);
    expect(find.ancestor(of: info, matching: find.byType(TiltLabel)),
        findsOneWidget);
    expect(find.ancestor(of: info, matching: find.byType(PressScale)),
        findsOneWidget);
    expect(find.textContaining('не подключает кошелёк'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
