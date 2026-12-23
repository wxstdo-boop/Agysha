import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/main.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/screens/lock_screen.dart';
import 'package:agysha/screens/splash_screen.dart';
import 'package:agysha/services/pin_service.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/utils/page_transitions.dart';

void main() {
  Future<void> waitForHome(WidgetTester tester) async {
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(HomeScreen).hitTestable().evaluate().isNotEmpty) {
        await tester.pump(const Duration(milliseconds: 500));
        return;
      }
    }
    fail('The app did not return to Home.');
  }

  Future<void> boot(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.view.physicalSize = const Size(1233, 2673);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    PinService.resetCacheForTesting();
    addTearDown(PinService.resetCacheForTesting);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'welcome_dismissed': true,
      'popup_warning_shown': true,
    });
    await initPrefs();
    await tester.pumpWidget(
      const AgyshaApp(initialLanguageCode: 'ru', initialTheme: 'light'),
    );
    await waitForHome(tester);
  }

  Future<void> tapRefresh(WidgetTester tester) async {
    final control = find
        .descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.refresh_outlined),
        )
        .hitTestable();
    expect(control, findsOneWidget);
    await tester.tap(control);
    await tester.pump();
  }

  Future<void> waitForRoute(
    WidgetTester tester,
    Finder route, {
    Finder? forbidden,
  }) async {
    for (var frame = 0; frame < 20; frame++) {
      if (forbidden != null) expect(forbidden, findsNothing);
      if (route.evaluate().isNotEmpty) return;
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(route, findsWidgets);
  }

  double opacity(WidgetTester tester, String key) =>
      tester.widget<FadeTransition>(find.byKey(ValueKey(key))).opacity.value;

  testWidgets('обычный тап обновляет приложение через заставку', (
    tester,
  ) async {
    await boot(tester);
    for (final icon in [
      Icons.refresh_outlined,
      Icons.bar_chart_outlined,
      Icons.restaurant_outlined,
      Icons.settings_outlined,
    ]) {
      final feedback = find.byKey(ValueKey('toolbar_press_${icon.codePoint}'));
      BoxDecoration surface() =>
          tester.widget<DecoratedBox>(feedback).decoration as BoxDecoration;
      expect(surface().shape, BoxShape.circle);
      expect(surface().color!.a, 0);
      final hold = await tester.startGesture(tester.getCenter(feedback));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(surface().color!.a, greaterThan(.08));
      await hold.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(surface().color!.a, 0);
    }
    final before = tester.element(find.byType(HomeScreen));
    await tapRefresh(tester);
    await waitForRoute(tester, find.byType(SplashScreen));
    expect(find.byType(LockScreen), findsNothing);
    await tester.pump(const Duration(milliseconds: 80));
    expect(opacity(tester, 'refresh_cover'), inExclusiveRange(0, 1));
    expect(opacity(tester, 'refresh_reveal'), 0);
    await tester.pump(const Duration(milliseconds: 180));
    expect(opacity(tester, 'refresh_cover'), 1);
    expect(opacity(tester, 'refresh_reveal'), inExclusiveRange(0, 1));
    await waitForHome(tester);
    expect(tester.element(find.byType(HomeScreen)), isNot(same(before)));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('обычный тап сразу открывает экран PIN, если он включён', (
    tester,
  ) async {
    await boot(tester);
    await globalPrefs.setString('app_pin', 'test-pin-marker');
    expect(await PinService.hasPin(), isTrue);
    await tapRefresh(tester);
    await waitForRoute(
      tester,
      find.byType(LockScreen),
      forbidden: find.byType(SplashScreen),
    );
    expect(find.byType(LockScreen), findsOneWidget);
    expect(find.byType(SplashScreen), findsNothing);
    expect(find.byType(HomeScreen).hitTestable(), findsNothing);
    expect(find.byKey(const ValueKey('refresh_cover')), findsNothing);
    expect(find.byKey(const ValueKey('lock_cover')), findsNothing);
    final route = ModalRoute.of(tester.element(find.byType(LockScreen)))!;
    expect(route, isA<HomePinRoute>());
    expect(route.transitionDuration, const Duration(milliseconds: 300));
    final fade = find
        .ancestor(
          of: find.byType(LockScreen),
          matching: find.byType(FadeTransition),
        )
        .first;
    final start = route.animation!.value;
    expect(start, lessThan(0.1));
    for (var step = 1; step <= 3; step++) {
      await tester.pump(const Duration(milliseconds: 75));
      expect(
        tester.widget<FadeTransition>(fade).opacity.value,
        closeTo(Curves.easeInOutCubic.transform(start + step / 4), 0.001),
      );
    }
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(HomeScreen).hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.byType(LockScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('сворачивание во время перехода сразу скрывает главный экран', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: nav, home: const Text('Home')),
    );
    var entered = 0;
    final route = HomePinRoute(
      const Scaffold(body: Text('PIN')),
      onEntered: () => entered++,
    );
    nav.currentState!.pushAndRemoveUntil<void>(route, (_) => false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(route.animation!.value, inExclusiveRange(0, 1));
    expect(entered, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    try {
      expect(route.animation!.value, 1);
    } finally {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await tester.pumpAndSettle();
    expect(entered, 1);
    expect(find.text('Home'), findsNothing);
    expect(find.text('PIN'), findsOneWidget);
  });
}
