import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/changelog_entry.dart';
import 'package:agysha/screens/changelog_screen.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/update_service.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
  });
  // В flutter_test сетевые запросы по умолчанию отдают 400, prefs пустые:
  // ни API, ни Atom-лента, ни кэш не отвечают. Экран обязан показать честное
  // «нет связи» с повтором — а не октябрьские версии 1.6.70–1.6.72, которые
  // читались как «список изменений умер».
  testWidgets('ChangelogScreen: без сети — офлайн-экран, а не старый список', (
    tester,
  ) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: ChangelogScreen()),
      ),
    );
    // Пока идёт загрузка — скелет.
    expect(find.byKey(const ValueKey('changelog_loading')), findsOneWidget);

    // Загрузка завершается (все источники упали) — офлайн-карточка.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('changelog_offline')), findsOneWidget);
    expect(find.textContaining('Нет связи с GitHub'), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);
    // Встроенного старого списка больше нет.
    expect(find.text('1.6.72'), findsNothing);
    expect(find.text('1.6.71'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ChangelogScreen: кнопка «Повторить» снова идёт в сеть', (
    tester,
  ) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: ChangelogScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Повторить'), findsOneWidget);

    await tester.tap(find.text('Повторить'));
    await tester.pump();
    // Повтор уходит в сеть; она снова недоступна — остаётся офлайн-экран.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('changelog_offline')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ChangelogScreen: обновление не расплывает список в скелетон', (
    tester,
  ) async {
    // Кэш даёт живой список без сети. Дальше «потянуть вниз» уходит в сеть,
    // которой в тесте нет, — но экран обязан оставить старый список на месте,
    // а не кросс-фейдить его в пустой скелетон и обратно.
    UpdateService.instance.saveChangelogCache([
      const ChangelogEntry(
        version: '1.6.999',
        date: '2026-11-28',
        changes: ['Первый пункт', 'Второй пункт', 'Третий пункт', 'Четвёртый пункт'],
      ),
    ]);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: ChangelogScreen(detailed: true)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('changelog_list')), findsOneWidget);
    expect(find.text('1.6.999'), findsOneWidget);
    expect(find.text('patch'), findsOneWidget);
    expect(find.byKey(const ValueKey('changelog_developing_card')), findsNothing);
    expect(find.text('Четвёртый пункт'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(find.byKey(const ValueKey('changelog_list')), const Offset(0, 320));
    await tester.pump();
    expect(find.byKey(const ValueKey('changelog_loading')), findsNothing);
    expect(find.byKey(const ValueKey('changelog_list')), findsOneWidget);
    expect(find.text('1.6.999'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });
}
