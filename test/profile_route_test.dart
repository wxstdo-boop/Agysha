import 'dart:io';
import 'package:agysha/utils/page_transitions.dart' show routeSurface;
import 'package:agysha/widgets/wallet_card.dart';

import 'package:agysha/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agysha/screens/wallet_screen.dart';
import 'package:agysha/utils/bank_directory_data.dart';
import 'package:agysha/widgets/bank_directory.dart';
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
    expect(profile, contains('profile_ataraxia_button'));
    expect(profile, contains('Бесполезная Атараксия'));
    expect(profile, contains('AGYЛЁК для P2P'));
    expect(profile, contains('profileRoute<void>(const DiaryScreen())'));
    expect(profile, contains('profileRoute<void>(const WalletScreen())'));
  });

  testWidgets('кошелёк явно разделяет демо и реальное подключение провайдера', (
    tester,
  ) async {
    final wallet = File('lib/screens/wallet_screen.dart').readAsStringSync();
    expect(wallet, contains('Баланс кошелька'));
    expect(wallet, contains('Сканировать QR для оплаты'));
    expect(wallet, contains('Лимит вывода '));
    expect(wallet, contains('Серверная часть приложения'));
    expect(wallet, contains('Ключи не входят в APK.'));
    expect(wallet, isNot(contains('https://sbp.nspk.ru/')));
    expect(wallet, isNot(contains('https://www.nspk.ru/sbp/')));

    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    await tester.pumpWidget(const MaterialApp(home: WalletScreen()));
    void shake() =>
        tester.widget<WalletFlipCard>(find.byType(WalletFlipCard)).onShake!();
    double mask() => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.text('******').first,
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    expect(
      routeSurface.value,
      tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
    );
    expect(routeSurface.value, isNotNull);
    expect(mask(), 0);
    shake();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    expect(mask(), 1);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(routeSurface.value, isNull);
    await tester.pumpWidget(const MaterialApp(home: WalletScreen()));
    expect(mask(), 1, reason: 'нет раскрытия суммы на первом кадре');
    shake();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    expect(mask(), 0);
    expect(globalPrefs.getBool('wallet_balance_concealed'), isFalse);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('AGYЛЁК🦊'), findsNothing);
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
      'Сканировать QR для оплаты',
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
      final deep = label == 'Сканировать QR для оплаты';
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
    expect(find.textContaining('в реестре ЦБ'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pump();
    final footer = find.text('Powered by MetaMask Embedded Wallets🫶');
    await tester.scrollUntilVisible(footer, 200, scrollable: walletScroll);
    expect(footer, findsOneWidget);
    expect(find.textContaining('интеграция планируется'), findsNothing);
    final hint = find.text(
      'Отдельная карта, до 15000₽, 5 отправителей в день и 50 в месяц, в один платёж. Оборот до 1 миллиона в месяц и 100k в день, не выводи сразу — будь холоден всегда.',
    );
    expect(hint, findsOneWidget);
    expect(tester.getTopLeft(hint).dy, lessThan(tester.getTopLeft(footer).dy));
    expect(find.textContaining('Это не обещание'), findsNothing);
    final server = find.text('Серверная часть приложения');
    await tester.scrollUntilVisible(server, 120, scrollable: walletScroll);
    expect(
      tester.getTopLeft(server).dy,
      greaterThan(tester.getBottomLeft(footer).dy),
    );
    final fade = find
        .ancestor(of: server, matching: find.byType(Opacity))
        .first;
    final space = find.ancestor(of: fade, matching: find.byType(Align)).first;
    final fullHeight = tester.getSize(space).height;
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<Opacity>(fade).opacity, inExclusiveRange(0, 1));
    expect(tester.getSize(space).height, fullHeight);
    await tester.pump(const Duration(milliseconds: 560));
    expect(tester.widget<Opacity>(fade).opacity, 0);
    final middle = tester.getSize(space).height;
    expect(middle, inExclusiveRange(0, fullHeight));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getSize(space).height, inExclusiveRange(0, middle));
    await tester.pump(const Duration(milliseconds: 200));
    expect(hint, findsNothing);
    expect(footer, findsOneWidget);
    expect(server, findsNothing);
    expect(find.textContaining('(<15 000'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);

    final total =
        licensedBankNames.length +
        walletOperators.length +
        telegramWallets.length;
    await tester.pump(const Duration(milliseconds: 800));
    final banks = find.descendant(
      of: find.byKey(const ValueKey('count-Всего')),
      matching: find.text('$total'),
    );
    await tester.scrollUntilVisible(banks, -200, scrollable: walletScroll);
    expect(banks, findsOneWidget);
    await tester.pump();
    await tester.ensureVisible(banks);
    await tester.pump();
    await tester.tap(banks);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Поиск по названию'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 800));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('count-Найдено')),
        matching: find.text('$total'),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(); // Dispose the outgoing MaterialPageRoute.
    expect(find.text('Поиск по названию'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Сканировать QR для оплаты'),
      -200,
      scrollable: walletScroll,
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Сканировать QR для оплаты'));
    await tester.pump();
    await tester.tap(find.text('Сканировать QR для оплаты'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('О СБП'), findsNothing);
    expect(
      find.textContaining('Сканирование QR пока недоступно'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
