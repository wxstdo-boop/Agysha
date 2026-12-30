import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/nutrition_screen.dart';
import 'package:agysha/services/nutrition_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/norm_sheet.dart';
import 'package:agysha/widgets/nutrition_trends.dart';
import 'package:agysha/widgets/number_pad.dart';
import 'package:agysha/widgets/rolling_counter.dart';

/// Ввод в питании: встроенная клавиатура, лист нормы и добавление приёма
/// пищи через экран. Тесты держат поведение, которое легко сломать при
/// «косметических» правках анимаций: цифры, потолок разрядов, автоповтор
/// стирания и шаг суточной нормы.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 1));
    tmpDir = await Directory.systemTemp.createTemp('agysha_nutrition_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async {
            if (call.method == 'getApplicationDocumentsDirectory') {
              return tmpDir.path;
            }
            return null;
          },
        );
    // Файловый ввод-вывод живёт в обычной зоне setUp: внутри testWidgets
    // время фейковое, и настоящие Futures там сами не завершаются.
    await JsonFile.write('nutrition_meals', jsonEncode(<Object>[]));
    await NutritionService().load();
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

  Widget wrap(Widget child) => MaterialApp(
    home: LocaleProvider(locale: const Locale('ru'), child: child),
  );

  testWidgets('клавиши питания наклоняются без сжатия цифр', (tester) async {
    final ctrl = TextEditingController();
    addTearDown(ctrl.dispose);
    await tester.pumpWidget(wrap(Scaffold(body: NumberPad(controller: ctrl))));
    for (var slot = 0; slot < 12; slot++) {
      final key = find.byKey(Key('numberpad_$slot'));
      final face = find.ancestor(
        of: key,
        matching: find.byKey(const ValueKey('press_scale_transform')),
      );
      Matrix4 pose() => tester.widget<Transform>(face).transform;
      final finger = await tester.startGesture(
        tester.getCenter(key) + const Offset(24, 7),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 205));
      expect(pose().entry(0, 0), lessThan(.95));
      expect(pose().entry(0, 2).abs(), greaterThan(.01));
      final digits = find.descendant(of: key, matching: find.byType(Text));
      if (digits.evaluate().isNotEmpty) {
        final ink = tester.renderObject(digits.first).getTransformTo(null);
        expect(
          Offset(ink.entry(0, 1), ink.entry(1, 1)).distance,
          closeTo(Offset(pose().entry(0,1),pose().entry(1,1)).distance, 1e-5),
        );
      }
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(pose().isIdentity(), isTrue);
    }
    expect(ctrl.text, isEmpty);
  });

  testWidgets('клавиатура: ведущий ноль и потолок разрядов', (tester) async {
    final ctrl = TextEditingController();
    var limits = 0;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: NumberPad(
            controller: ctrl,
            maxDigits: 3,
            onAppendLimit: () => limits++,
          ),
        ),
      ),
    );

    // Слот 9 — цифра «0»: в пустом поле она не должна остаться ведущей.
    await tester.tap(find.byKey(const Key('numberpad_9')));
    await tester.pump();
    expect(ctrl.text, '0');
    await tester.tap(find.byKey(const Key('numberpad_0'))); // «1»
    await tester.pump();
    expect(ctrl.text, '1', reason: 'ведущий ноль заменяется цифрой');
    await tester.tap(find.byKey(const Key('numberpad_9'))); // «0»
    await tester.tap(find.byKey(const Key('numberpad_2'))); // «3»
    await tester.pump();
    expect(ctrl.text, '103');

    // Четвёртая цифра не влезает и не молчит: счётчик упёрся в потолок.
    await tester.tap(find.byKey(const Key('numberpad_1'))); // «2»
    await tester.pump();
    expect(ctrl.text, '103');
    expect(limits, 1);

    // Очистка и стирание.
    await tester.tap(find.byKey(const Key('numberpad_10')));
    await tester.pump();
    expect(ctrl.text, isEmpty);
  });

  testWidgets('клавиатура: удержание «стереть» стирает подряд', (tester) async {
    final ctrl = TextEditingController(text: '12345');
    await tester.pumpWidget(
      wrap(Scaffold(body: NumberPad(controller: ctrl, maxDigits: 5))),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('numberpad_11'))),
    );
    await tester.pump(const Duration(milliseconds: 800));
    expect(
      ctrl.text.length,
      lessThan(4),
      reason: 'после паузы автоповтор стирает несколько цифр',
    );
    final lengthWhileHolding = ctrl.text.length;
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      ctrl.text.length,
      lengthWhileHolding,
      reason: 'отпускание не стирает лишнюю цифру после автоповтора',
    );
  });

  testWidgets('лист нормы: пресет и ±50 двигают значение плавно', (
    tester,
  ) async {
    final svc = NutritionService();
    await svc.setNorm(2000);
    await tester.pumpWidget(wrap(Scaffold(body: NormSheet(service: svc))));
    await tester.pumpAndSettle();

    double shown() =>
        tester.widget<RollingCounter>(find.byType(RollingCounter)).value;

    expect(shown(), closeTo(2000, 1));

    Slider slider() => tester.widget<Slider>(find.byType(Slider));
    double halo() =>
        (SliderTheme.of(tester.element(find.byType(Slider))).thumbShape
                as NormSliderThumb)
            .progress;
    expect(halo(), 0);
    slider().onChangeStart!(2000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(halo(), closeTo(.5, .01));
    await tester.pump(const Duration(milliseconds: 120));
    expect(halo(), 1);
    slider().onChanged!(4107);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(slider().value, inExclusiveRange(2000, 4107));
    expect(shown(), closeTo(slider().value, .01));
    slider().onChanged!(4308);
    await tester.pump(const Duration(milliseconds: 16));
    expect(slider().value, inExclusiveRange(2000, 4308));
    slider().onChangeEnd!(4308);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final fading = halo();
    expect(fading, inExclusiveRange(.5, 1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(halo(), inExclusiveRange(0, fading));
    await tester.pumpAndSettle();
    expect(halo(), 0);
    expect(shown(), 4300);
    expect(slider().value, 4300);
    await tester.tap(find.text('2500'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(slider().value, inExclusiveRange(2500, 4300));
    await tester.pumpAndSettle();
    expect(shown(), closeTo(2500, 1), reason: 'пресет ставит ровно 2500');

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(shown(), closeTo(2550, 1), reason: 'шаг кнопки — 50 ккал');

    await tester.tap(find.byIcon(Icons.remove_rounded));
    await tester.pumpAndSettle();
    expect(shown(), closeTo(2500, 1));
  });

  testWidgets('узкий экран: лист нормы, клавиатура и тренды без переполнений', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final svc = NutritionService();
    await svc.setNorm(2000);
    final ctrl = TextEditingController(text: '12345');

    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                NormSheet(service: svc),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: NumberPad(controller: ctrl, maxDigits: 5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('тренды: полное окно истории без переполнений', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final svc = NutritionService();
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: NutritionTrends(
              days: svc.days,
              norm: 2000,
              todayCalories: 2600,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Окно после подарка 12-го дня — 60 дней: подписи дат обязаны
    // проредиться, а не наехать друг на друга.
    final now = DateTime.now();
    final long = List.generate(
      60,
      (i) => NutritionDay(
        date: now.subtract(Duration(days: 59 - i)),
        calories: (i * 37) % 2500,
        water: 0,
        meals: i.isEven ? 2 : 0,
        macros: const MealMacros(),
      ),
    );
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: NutritionTrends(days: long, norm: 2000, todayCalories: 2400),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('экран: приём пищи добавляется набором на встроенной панели', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final svc = NutritionService();
    // Внутри `testWidgets` время фейковое, и настоящий файловый ввод-вывод
    // сам не завершается: первое чтение данных экрана отпускаем в реальный
    // цикл событий через runAsync, иначе кнопка добавления не появится.
    await tester.runAsync(() async {
      await tester.pumpWidget(wrap(const NutritionScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final name = find.byType(TextField).at(0);
    await tester.ensureVisible(name);
    await tester.enterText(name, 'Суп');
    await tester.pump();

    final calories = find.byType(TextField).at(1);
    await tester.ensureVisible(calories);
    final caloriesTop = Scrollable.of(tester.element(calories)).position.pixels;
    await tester.tap(calories);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    FloatingLabelBehavior? labelMode(Finder field) =>
        tester.widget<TextField>(field).decoration?.floatingLabelBehavior;
    expect(labelMode(calories), FloatingLabelBehavior.always);
    expect(Scrollable.of(tester.element(calories)).position.pixels, closeTo(caloriesTop, .01));
    final waterField = find.byType(TextField).at(2);
    await tester.ensureVisible(waterField);
    final waterFieldTop = Scrollable.of(tester.element(waterField)).position.pixels;
    await tester.tap(waterField);
    await tester.pumpAndSettle();
    expect(labelMode(waterField), FloatingLabelBehavior.always);
    expect(Scrollable.of(tester.element(waterField)).position.pixels, closeTo(waterFieldTop, .01));
    expect(labelMode(calories), FloatingLabelBehavior.auto);
    await tester.tap(waterField);
    await tester.pumpAndSettle();
    expect(labelMode(waterField), FloatingLabelBehavior.auto);
    await tester.ensureVisible(calories);
    await tester.tap(calories);
    await tester.pumpAndSettle();

    // 5 0 0 — слоты 4, 9, 9.
    for (final slot in [4, 9, 9]) {
      final key = find.byKey(Key('numberpad_$slot'));
      await tester.ensureVisible(key);
      await tester.tap(key);
      await tester.pump();
    }
    expect(svc.todayCalories, 0, reason: 'цифры ещё не сохранены');
    expect(
      tester.widget<TextField>(calories).controller?.text,
      '500',
      reason: 'встроенная панель пишет в поле калорий',
    );

    final add = find.byKey(const ValueKey('add_meal_loaded'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    // Сохранение — настоящая запись файла: отпускаем её в реальный цикл.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pumpAndSettle();

    expect(svc.todayCalories, 500);
    expect(find.text('Суп'), findsWidgets);
  });

  testWidgets('история: заголовок «Сегодня» тает плавно, а не гаснет кадром', (
    tester,
  ) async {
    // Узкое и высокое окно: история должна попасть в кадр целиком, а строка
    // БЖУ — не переполниться по ширине (раньше тут ловился overflow 14 px).
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final svc = NutritionService();
    await tester.runAsync(() async {
      await svc.add(
        Meal(id: 'm1', name: 'Суп', calories: 200, date: DateTime.now()),
      );
      await tester.pumpWidget(wrap(const NutritionScreen()));
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      final heading = find.text('Сегодня');
      while (heading.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
    // Ждём «въезд» экрана: раньше именно его смена структуры пересоздавала
    // заголовок дня и обнуляла его анимацию ухода.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Сегодня'), findsOneWidget);

    await tester.runAsync(() => svc.remove('m1'));
    await tester.pump();
    // Сразу после удаления заголовок ещё на месте (начинается уход).
    expect(find.text('Сегодня'), findsOneWidget);
    // Середина затухания: заголовок ещё виден — значит тает, а не гаснет
    // одним кадром.
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      find.text('Сегодня'),
      findsOneWidget,
      reason: 'заголовок дня обязан таять, а не исчезать кадром',
    );
    // К концу анимации он снят из дерева.
    await tester.pumpAndSettle();
    expect(find.text('Сегодня'), findsNothing);
  });
}
