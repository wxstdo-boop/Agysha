import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/main.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/screens/lock_screen.dart';
import 'package:agysha/screens/splash_screen.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/utils/page_transitions.dart';

/// Содержимое не должно мелькать до PIN и уж тем более не должно остаться
/// вместо него. Обе половины держим тестом: первый кадр заблокированного
/// приложения — это PIN, а маршрут блокировки закрывает контент под собой
/// непрозрачной подложкой с самого первого кадра перехода.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('заблокированное приложение строит PIN, а не Home', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({'app_pin': 'verifier'});
    await initPrefs();

    await tester.pumpWidget(
      const AgyshaApp(initialLocked: true, initialLanguageCode: 'en'),
    );
    await tester.pump();

    expect(find.byType(LockScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    // Unlock just before the cold-start watchdog deadline.
    await tester.pump(const Duration(milliseconds: 11800));
    // Drive the same callback as an accepted PIN. Changing MaterialApp.home
    // mid-unlock used to build a second splash on the outgoing route.
    tester.widget<LockScreen>(find.byType(LockScreen)).onUnlock!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byType(LockScreen), findsOneWidget);
    expect(find.byType(SplashScreen, skipOffstage: false), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(HomeScreen, skipOffstage: false), findsNothing);
    await tester.pump();
    expect(find.byType(LockScreen), findsNothing);
    expect(find.byType(SplashScreen, skipOffstage: false), findsOneWidget);
  });

  testWidgets('маршрут блокировки закрывает контент с первого кадра', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: const ColoredBox(color: Color(0xFF00FF00)),
      ),
    );

    nav.currentState!.push(lockRoute(const Scaffold(body: Text('PIN'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(
      find.byKey(const ValueKey('lock_cover')),
      findsOneWidget,
      reason: 'под PIN обязана быть непрозрачная подложка уже на первом кадре',
    );
  });

  testWidgets('PIN остаётся видимым под проявляющейся заставкой', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: const Scaffold(body: Text('PIN')),
      ),
    );
    nav.currentState!.pushAndRemoveUntil(
      unlockSplashRoute(const Scaffold(body: Text('SPLASH'))),
      (route) => false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('PIN'), findsOneWidget);
    expect(find.text('SPLASH'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('PIN'), findsNothing);
    expect(find.text('SPLASH'), findsOneWidget);
  });

  testWidgets('PIN и сплэш держат один стиль верхней строки', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.resetPadding);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        navigatorKey: nav,
        home: const BootScreenSystemBars(child: Scaffold(body: Text('PIN'))),
      ),
    );
    await tester.pump();
    final initialStyle = SystemChrome.latestStyle;
    expect(initialStyle?.statusBarIconBrightness, Brightness.light);
    expect(initialStyle?.systemStatusBarContrastEnforced, isFalse);
    nav.currentState!.pushAndRemoveUntil(
      unlockSplashRoute(const SplashScreen()),
      (route) => false,
    );
    await tester.pump();
    for (final ms in [90, 120, 330, 700]) {
      await tester.pump(Duration(milliseconds: ms));
      expect(SystemChrome.latestStyle, initialStyle);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('быстрые касания у края клавиши ПИН не теряются', (tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: LockScreen(isSetting: true)),
    );
    final third = find.byKey(const ValueKey('pin_digit_3'));
    final label = find.descendant(of: third, matching: find.text('3'));
    final plate = find.descendant(
      of: third,
      matching: find.bySubtype<Transform>(),
    );
    final initial = tester.renderObject(label).getTransformTo(null);
    final finger = await tester.startGesture(
      tester.getCenter(third) + const Offset(23, 16),
    );
    await tester.pump();
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final pose = tester.widget<Transform>(plate.first).transform;
      final digit = tester.renderObject(label).getTransformTo(null);
      expect(
        Offset(digit.entry(0, 1), digit.entry(1, 1)),
        Offset(pose.entry(0, 1), pose.entry(1, 1)),
      );
      expect(digit.entry(0, 2), closeTo(pose.entry(0, 2), .00001));
      expect(digit.entry(3, 0), 0);
      expect(digit.entry(3, 1), 0);
    }
    final held = tester.renderObject(label).getTransformTo(null);
    expect(held.entry(1, 1), lessThan(.87));
    expect(held.entry(0, 2).abs(), greaterThan(.20));
    expect(held.entry(1, 0).abs(), greaterThan(.05));
    // A single movement must continue across frames after input stops.
    // The digit should cross the centre with the cap, without an instant flip.
    await finger.moveBy(const Offset(-46, 0));
    await tester.pump();
    var previousYaw = held.entry(2, 0);
    expect(previousYaw, lessThan(-.2));
    for (final ms in [8, 8, 16, 16, 16, 16]) {
      await tester.pump(Duration(milliseconds: ms));
      final digit = tester.renderObject(label).getTransformTo(null);
      final cap = tester.widget<Transform>(plate.first).transform;
      final yaw = digit.entry(2, 0);
      expect(yaw, closeTo(cap.entry(2, 0), .00001));
      expect(yaw - previousYaw, inExclusiveRange(0, .18));
      previousYaw = yaw;
    }
    expect(previousYaw, greaterThan(.15));
    await finger.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.renderObject(label).getTransformTo(null).storage,
      orderedEquals(initial.storage),
    );
    final key = find.byKey(const ValueKey('pin_digit_2'));
    final rect = tester.getRect(key);
    // Outer corner is inside the 80dp tile, but outside its 26dp rounding.
    final corner = rect.topLeft + const Offset(4, 4);
    for (var i = 0; i < 4; i++) {
      await tester.tapAt(corner);
      await tester.pump(const Duration(milliseconds: 12));
    }
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('confirm')), findsOneWidget);
  });

  testWidgets(
    'Перекрывающиеся касания одной цифры и отмена учитываются отдельно',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: LockScreen(isSetting: true)),
      );
      final key = tester.getCenter(find.byKey(const ValueKey('pin_digit_2')));
      final canceled = await tester.startGesture(key, pointer: 42);
      await canceled.cancel();
      for (final pointer in [43, 45]) {
        final first = await tester.startGesture(key, pointer: pointer);
        final next = await tester.startGesture(
          key + const Offset(12, 0),
          pointer: pointer + 1,
        );
        await next.up();
        await tester.pump(const Duration(milliseconds: 8));
        await first.up();
      }
      await tester.pump(const Duration(milliseconds: 170));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('confirm')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('вход на Home не показывает пустой кадр после PIN', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: const ColoredBox(color: Color(0xFF00FF00)),
      ),
    );

    nav.currentState!.pushAndRemoveUntil(
      homeEntryRoute(const Scaffold(body: Text('HOME'))),
      (route) => false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(
      find.byKey(const ValueKey('home_cover')),
      findsOneWidget,
      reason:
          'под проявляющимся Home обязана быть непрозрачная подложка, '
          'иначе после PIN виден пустой навигатор',
    );
  });
}
