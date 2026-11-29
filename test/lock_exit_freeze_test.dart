import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/lock_screen.dart';
import 'package:agysha/services/pin_service.dart';
import 'package:agysha/services/prefs.dart';

/// Окно «Выйти» на время своего показа морозит фон ПИН-экрана (чтобы снимок
/// под размытой копией был статичным), а после закрытия обязан разморозить.
///
/// Раньше разморозка висела на успешном завершении маршрута, а сама заморозка
/// снималась не у всех путей выхода. Итог на телефоне: отмена окна оставляла
/// скважину медальона стоять, пока приложение не перезапустят. Тест держит
/// контракт: каким бы путём окно ни закрылось, флаг возвращается в `false`.
void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'app_pin': '1234'});
    await initPrefs();
    PinService.resetCacheForTesting();
    lockBackgroundFrozen.value = false;
  });

  testWidgets('отмена ПОСЛЕ заморозки возвращает фону движение', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const LocaleProvider(
        locale: Locale('ru'),
        child: MaterialApp(home: LockScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    await tester.tap(find.byIcon(Icons.logout_rounded));
    await tester.pump();
    // Заморозка ставится на конце въезда окна (380 мс).
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      lockBackgroundFrozen.value,
      isTrue,
      reason: 'под окном выходa фон обязан быть заморожен',
    );

    await tester.tap(find.text('Отмена'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(
      lockBackgroundFrozen.value,
      isFalse,
      reason: 'после отмены фон обязан снова жить',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('отмена ДО заморозки не оставляет флаг поднятым', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const LocaleProvider(
        locale: Locale('ru'),
        child: MaterialApp(home: LockScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    await tester.tap(find.byIcon(Icons.logout_rounded));
    await tester.pump();
    await tester.tap(find.text('Отмена'));
    await tester.pump();
    // Даём дожить таймеру заморозки, который уже отменён.
    await tester.pump(const Duration(milliseconds: 800));

    expect(
      lockBackgroundFrozen.value,
      isFalse,
      reason: 'закрыли раньше заморозки — поднимать флаг некому',
    );
    expect(tester.takeException(), isNull);
  });
}
