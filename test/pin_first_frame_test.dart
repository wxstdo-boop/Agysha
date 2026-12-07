import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/main.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/screens/lock_screen.dart';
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

    nav.currentState!.push(
      lockRoute(const Scaffold(body: Text('PIN')), coverContent: true),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(
      find.byKey(const ValueKey('lock_cover')),
      findsOneWidget,
      reason: 'под PIN обязана быть непрозрачная подложка уже на первом кадре',
    );
  });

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
