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
}
