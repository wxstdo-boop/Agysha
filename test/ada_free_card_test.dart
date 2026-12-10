import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/l10n/translations.dart';
import 'package:agysha/screens/profile_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/profile_service.dart';
import 'package:agysha/widgets/ada_free_providers_card.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 11));
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    temp = await Directory.systemTemp.createTemp('agysha_card_test_');
    messenger.setMockMethodCallHandler(
      paths,
      (call) async =>
          call.method == 'getApplicationDocumentsDirectory' ? temp.path : null,
    );
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(paths, null);
    await temp.delete(recursive: true);
  });

  void usePhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> reveal(WidgetTester tester, Finder target, Finder list) async {
    for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
      final rect = tester.getRect(list);
      await tester.dragFrom(
        Offset(rect.left + 12, rect.center.dy),
        const Offset(0, -320),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 250));
  }

  testWidgets('бесплатный режим оформлен видимой карточкой', (tester) async {
    usePhoneViewport(tester);
    await tester.pumpWidget(
      const LocaleProvider(
        locale: Locale('ru'),
        child: MaterialApp(home: Center(child: AdaFreeProvidersCard())),
      ),
    );
    final card = find.byKey(const ValueKey('ada_free_card'));
    expect(card.hitTestable(), findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Бесплатно, без ключа')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.textContaining('Pollinations')),
      findsOneWidget,
    );
    expect(tester.widget<Container>(card).decoration, isA<BoxDecoration>());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  test('ключи бесплатных провайдеров есть во всех локалях', () {
    for (final code in ['ru', 'en', 'fr']) {
      final dictionary = Translations.rawData[code]!;
      expect(
        dictionary['adaFreeProviders'],
        isA<String>().having(
          (text) => text.trim(),
          'непустой заголовок',
          isNotEmpty,
        ),
        reason: code,
      );
      expect(
        dictionary['adaFreeProvidersDesc'],
        allOf(contains('Kilo'), contains('Pollinations'), contains('AI Horde')),
        reason: code,
      );
    }
  });

  testWidgets('полоса артефактов обрезается по границе вьюпорта', (
    tester,
  ) async {
    usePhoneViewport(tester);
    await tester.runAsync(() => ProfileService().load());
    await tester.pumpWidget(
      const LocaleProvider(
        locale: Locale('ru'),
        child: MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    final strip = find.byWidgetPredicate(
      (widget) =>
          widget is ListView && widget.scrollDirection == Axis.horizontal,
    );
    final profile = find.byType(Scrollable).first;
    await reveal(tester, strip, profile);
    final viewport = find.descendant(
      of: strip,
      matching: find.byType(Viewport),
    );
    expect(viewport, findsOneWidget);
    expect(tester.widget<Viewport>(viewport).clipBehavior, isNot(Clip.none));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
