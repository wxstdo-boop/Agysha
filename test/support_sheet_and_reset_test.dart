import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/main.dart';
import 'package:agysha/screens/settings_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';

/// Окно «Угостить кофе» на своём маршруте: маркер двигает окно сам, пружина
/// сглаживает касания, а последние две плашки такие же полупрозрачные, как
/// первые две. Плюс плашка «Сбросить всё» под экспортом — только с
/// подтверждением.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 11));
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_support_sheet');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? tmpDir.path
              : null,
        );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  Widget harness({required VoidCallback onOpen}) {
    return MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showSupportSheet(
                context,
                boostyUrl: 'https://boosty.to/larafut',
                onOpenLink: (_) async {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('маркер ведёт окно, бросок вниз закрывает его', (tester) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(harness(onOpen: () {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Boosty'), findsOneWidget);
    expect(find.text('Ozon'), findsOneWidget);

    // Маркер — верхняя полоска окна. Тянем вниз и отпускаем: окно должно
    // сместиться (не остаться на месте) и затем закрыться.
    final marker = find.byWidgetPredicate((w) {
      if (w is! Container) return false;
      final c = (w.decoration as BoxDecoration?)?.color;
      return c == const Color(0xFFE23B4E).withValues(alpha: 0.70);
    });
    expect(marker, findsOneWidget);
    final before = tester.getTopLeft(find.text('Boosty')).dy;

    // Ведём маркер вручную, кадр за кадром: пружина догоняет палец, и окно
    // должно ехать вместе с ним.
    final gesture = await tester.startGesture(tester.getCenter(marker));
    await gesture.moveBy(const Offset(0, 60));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.moveBy(const Offset(0, 60));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final during = tester.getTopLeft(find.text('Boosty')).dy;
    expect(during, greaterThan(before + 40), reason: 'маркер не двигает окно');

    // Дотягиваем дальше порога и отпускаем — окно уходит и маршрут снимается.
    await gesture.moveBy(const Offset(0, 240));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Boosty'), findsNothing);
  });

  testWidgets('выход окна укладывается в четверть секунды', (tester) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(harness(onOpen: () {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.close_rounded));
    // Прежний выход ждал пружину (~0.6 с) и только потом снимал маршрут.
    // Теперь окно уезжает 170 мс, а затемнение гаснет параллельно.
    await tester.pump(); // кадр, на котором уходит pop
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Boosty'),
      findsNothing,
      reason: 'окно должно закрыться заметно быстрее прежнего',
    );
  });

  testWidgets('последние две плашки полупрозрачные, как первые две', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(harness(onOpen: () {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    double alphaOf(String label) {
      final tile = find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate(
          (w) => w is AnimatedContainer
              ? (w.decoration as BoxDecoration?)?.gradient is LinearGradient
              : false,
        ),
      );
      final deco =
          tester.widget<AnimatedContainer>(tile.first).decoration
              as BoxDecoration;
      return ((deco.gradient as LinearGradient).colors.first).a;
    }

    for (final label in ['Ozon', 'Boosty', 'T-Bank', 'Telegram']) {
      expect(
        alphaOf(label),
        lessThan(1.0),
        reason: 'плашка $label непрозрачная',
      );
    }
  });

  testWidgets('тексты окна не получают жёлтое подчёркивание', (tester) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(harness(onOpen: () {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // У маршрута showGeneralDialog нет предка Material, поэтому Text
    // наследовал фолбэк-стиль с жёлтым двойным подчёркиванием.
    final paragraphs = tester.widgetList<RichText>(find.byType(RichText));
    expect(paragraphs, isNotEmpty);
    for (final p in paragraphs) {
      final style = p.text.style;
      expect(
        style?.decoration,
        isNot(TextDecoration.underline),
        reason: 'текст «${p.text.toPlainText()}» подчёркнут',
      );
    }
  });

  testWidgets('«Сбросить всё» под экспортом требует подтверждения', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const AgyshaApp(initialLanguageCode: 'ru'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 2500));
    navigatorKey.currentState!.push(
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));

    final plate = find.text('Сбросить всё');
    final scrollable = find.byType(Scrollable).first;
    final rect = tester.getRect(scrollable);
    for (var i = 0; i < 40 && plate.evaluate().isEmpty; i++) {
      await tester.dragFrom(
        Offset(rect.left + 12, rect.center.dy),
        const Offset(0, -320),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(plate, findsOneWidget, reason: 'плашки сброса нет в настройках');

    await tester.ensureVisible(plate.first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(plate.first);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Сбросить всё?'), findsOneWidget);
    // Отмена ничего не удаляет и закрывает окно.
    await tester.tap(find.text('Отмена'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Сбросить всё?'), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });
}
