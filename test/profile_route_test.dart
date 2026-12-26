import 'dart:io';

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
    expect(profile, contains('Кошелёк для P2P'));
    expect(profile, contains('profileRoute<void>(const WalletScreen())'));
  });

  test('кошелёк явно разделяет демо и реальное подключение провайдера', () {
    final wallet = File('lib/screens/wallet_screen.dart').readAsStringSync();
    expect(wallet, contains('Демо-средства: реальные платежи не проходят'));
    expect(wallet, contains('Подключить приём рублей'));
    expect(wallet, contains('Для реальных переводов нужен сервер и API-ключ провайдера.'));
    expect(wallet, contains('Серверная часть приложения'));
    expect(wallet, contains('Ключи не входят в APK.'));
  });
}
