import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/reality_check.dart';
import 'package:agysha/screens/reality_checks_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/reality_check_service.dart';
import 'package:agysha/widgets/animated_strike_text.dart';
import 'package:agysha/widgets/norm_sheet.dart' show NormSliderThumb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Строка времени проверок не выпирает за карточку.
///
/// Регресс: счётчик «N по расписанию» стоял в `Row` обычным `Text` — такой
/// ребёнок получает НЕОГРАНИЧЕННУЮ ширину и не переносится, поэтому строка
/// («С 09:00» → «До 21:00» + счётчик) требовала 501 px при 339 доступных и
/// уезжала за карточку полосатой плашкой переполнения. Теперь остаток ширины
/// достаётся счётчику через `Expanded`, хвост ужимается многоточием.
/// Глобальная физика приложения (main.dart) — BouncingScrollPhysics.
class _Bouncing extends MaterialScrollBehavior {
  const _Bouncing();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics();
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

void main() {
  late Directory tmpDir;
  late RealityCheckService testService;
  const question = 'Длинный вопрос, чтобы проверить, что ты сейчас не спишь';

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 4));
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_rc_layout');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? tmpDir.path
              : null,
        );
    testService = RealityCheckService.inMemory();
    await testService.add(RealityCheck(id: 'layout-long', question: question));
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

  Future<void> pumpScreen(
    WidgetTester tester, {
    required double width,
    required Locale locale,
  }) async {
    tester.view.physicalSize = Size(width, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      LocaleProvider(
        locale: locale,
        child: MaterialApp(
          scrollBehavior: const _Bouncing(),
          home: RealityChecksScreen(service: testService),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        tester.takeException(),
        isNull,
        reason: 'переполнения раскладки быть не должно',
      );
    }
  }

  test(
    'быстрые правки расписания последовательно сохраняются на диск',
    () async {
      final service = RealityCheckService();
      await service.load();
      service.setExactTimes(const [
        TimeOfDay(hour: 7, minute: 5),
        TimeOfDay(hour: 9, minute: 12),
        TimeOfDay(hour: 11, minute: 24),
      ]);
      service.setUseExactTimes(true);
      service.removeExactTime(0);
      service.removeExactTime(0);
      await service.forceSave();
      await service.load();
      expect(service.useExactTimes, isTrue);
      expect(service.exactTimes, const [TimeOfDay(hour: 11, minute: 24)]);
    },
  );

  testWidgets('411dp, русский', (tester) async {
    await pumpScreen(tester, width: 411, locale: const Locale('ru'));
    expect(find.byKey(const ValueKey('rc_time_range')), findsOneWidget);
    final titleRect = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is AnimatedStrikeText && w.text == question,
      ),
    );
    final iconRect = tester.getRect(find.byKey(const ValueKey('rc_icon')));
    expect(iconRect.width, 19);
    expect(iconRect.right, lessThan(titleRect.left));
    expect(
      iconRect.center.dy,
      inExclusiveRange(titleRect.top, titleRect.bottom),
    );
  });

  testWidgets('пустое состояние проверок входит и уходит в том же скролле', (
    tester,
  ) async {
    await pumpScreen(tester, width: 411, locale: const Locale('ru'));
    final scroll = find.byKey(const ValueKey('rc_scroll'));
    final settings = find.byKey(const ValueKey('rc_per_day_card_press'));
    final empty = find.byKey(const ValueKey('rc_empty_state'));
    expect(find.text('Попробуй дневник сновидений в профиле🍬'), findsOneWidget);
    final controller = tester.widget<CustomScrollView>(scroll).controller!;
    final scrollPosition = controller.position;
    final settingsElement = tester.element(settings);
    final settingsRect = tester.getRect(settings);
    double opacity() => tester
        .widget<Opacity>(
          find.ancestor(of: empty, matching: find.byType(Opacity)).first,
        )
        .opacity;
    void stable() {
      expect(controller.positions.single, same(scrollPosition));
      expect(tester.element(settings), same(settingsElement));
      expect(tester.getRect(settings), settingsRect);
      expect(tester.takeException(), isNull);
    }

    expect(empty, findsNothing);
    await testService.remove('layout-long');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(opacity(), closeTo(.5, .04));
    stable();
    await tester.pump(const Duration(milliseconds: 260));
    expect(opacity(), 1);
    stable();

    await testService.add(RealityCheck(id: 'layout-new', question: question));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(opacity(), closeTo(.5, .04));
    stable();
    await tester.pump(const Duration(milliseconds: 260));
    expect(empty, findsNothing);
    expect(find.byKey(const ValueKey('layout-new')), findsOneWidget);
    stable();
  });

  testWidgets('лимит фиксируется на отпускании, бегунок и отсвет затухают', (
    tester,
  ) async {
    await pumpScreen(tester, width: 411, locale: const Locale('ru'));
    final slider = find.byKey(const ValueKey('rc_per_day_slider'));
    final service = testService;
    double shown() => tester.widget<Slider>(slider).value;
    double halo() {
      final theme = tester.widget<SliderTheme>(
        find.ancestor(of: slider, matching: find.byType(SliderTheme)).first,
      );
      return (theme.data.thumbShape! as NormSliderThumb).progress;
    }

    expect(shown(), 10);
    final finger = await tester.startGesture(tester.getCenter(slider));
    await finger.moveBy(const Offset(38, 0));
    await finger.moveBy(const Offset(30, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 95));
    expect(shown(), greaterThan(10));
    expect(shown(), lessThan(15));
    expect(service.checksPerDay, 10);
    expect(halo(), inExclusiveRange(0, 1));
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(service.checksPerDay, greaterThan(10));
    expect(halo(), greaterThan(0));
    for (var i = 0; i < 40; ++i) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(shown(), service.checksPerDay);
    expect(halo(), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('режим времени меняет высоту только одной плавной анимацией', (
    tester,
  ) async {
    await pumpScreen(tester, width: 411, locale: const Locale('ru'));
    final card = find.byKey(const ValueKey('rc_per_day_card_press'));
    final slot = find.byKey(
      const ValueKey('rc_generated_time_slot'),
      skipOffstage: false,
    );
    final footer = find.byKey(
      const ValueKey('rc_made_with_love_pill'),
      skipOffstage: false,
    );
    expect(footer, findsOneWidget);
    expect(tester.getSize(slot).height, 38);
    for (final exact in [true, false]) {
      final start = tester.getSize(card).height;
      testService.setUseExactTimes(exact);
      await tester.pump();
      expect(tester.getSize(card).height, closeTo(start, .1));
      final heights = <double>[start];
      for (var i = 0; i < 32; ++i) {
        await tester.pump(const Duration(milliseconds: 16));
        heights.add(tester.getSize(card).height);
        expect(tester.getSize(slot).height, 38);
      }
      final end = heights.last;
      expect((end - start).abs(), greaterThan(1));
      for (var i = 1; i < heights.length; ++i) {
        expect((heights[i] - heights[i - 1]).abs(), lessThan(8));
        expect(
          heights[i],
          inInclusiveRange(
            (start < end ? start : end) - .1,
            (start < end ? end : start) + .1,
          ),
        );
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('быстрое удаление двух точных времён не удаляет третье', (
    tester,
  ) async {
    final service = testService;
    service.setExactTimes(const [
      TimeOfDay(hour: 7, minute: 5),
      TimeOfDay(hour: 9, minute: 12),
      TimeOfDay(hour: 11, minute: 24),
    ]);
    service.setUseExactTimes(true);
    await pumpScreen(tester, width: 411, locale: const Locale('ru'));
    final strip = find.byKey(const ValueKey('rc_exact_times'));
    Chip chip(String name) => tester.widget<Chip>(
      find.ancestor(
        of: find.descendant(of: strip, matching: find.text(name)),
        matching: find.byType(Chip),
      ),
    );

    chip('07:05').onDeleted!.call();
    // Two taps can arrive before AnimatedList gets another render frame.
    chip('09:12').onDeleted!.call();
    await tester.pump();
    expect(service.exactTimes, const [TimeOfDay(hour: 11, minute: 24)]);
    expect(
      find.descendant(of: strip, matching: find.text('07:05')),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 540));
    expect(
      find.descendant(of: strip, matching: find.text('07:05')),
      findsNothing,
    );
    expect(
      find.descendant(of: strip, matching: find.text('09:12')),
      findsNothing,
    );
    expect(
      find.descendant(of: strip, matching: find.text('11:24')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('карточка и сброс вдавливаются раздельно, с живым наклоном', (
    tester,
  ) async {
    await pumpScreen(tester, width: 411, locale: const Locale('ru'));
    final card = find.byKey(const ValueKey('rc_per_day_card_press'));
    final reset = find.byKey(const ValueKey('rc_reset_stats_press'));
    final transform = find.byKey(const ValueKey('press_scale_transform'));
    Transform cardTransform() => tester.widget<Transform>(
      find.descendant(of: card, matching: transform).first,
    );
    Transform resetTransform() => tester.widget<Transform>(
      find.descendant(of: reset, matching: transform).first,
    );

    final resetFinger = await tester.startGesture(
      tester.getCenter(reset) + const Offset(8, -8),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 135));
    expect(resetTransform().transform.entry(0, 0), lessThan(1));
    expect(resetTransform().transform.entry(0, 2).abs(), greaterThan(.001));
    expect(cardTransform().transform.isIdentity(), isTrue);
    await resetFinger.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 520));

    final cardFinger = await tester.startGesture(
      tester.getCenter(find.text('Проверок в день')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 155));
    expect(cardTransform().transform.entry(0, 0), lessThan(1));
    expect(cardTransform().transform.entry(0, 2).abs(), greaterThan(.001));
    await cardFinger.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 540));
    expect(cardTransform().transform.isIdentity(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('счётчик прокручивает 9→10 и плавно возвращается при сбросе', (
    tester,
  ) async {
    final service = testService;
    Future<void> put(int count) => service.update(
      RealityCheck(
        id: 'layout-long',
        question: question,
        doneToday: count,
        lastDoneDate: RealityCheck.todayKey(),
      ),
    );
    await put(9);
    await pumpScreen(tester, width: 411, locale: const Locale('ru'));
    final count = find.byKey(const ValueKey('rc_done_count_layout-long'));
    await tester.scrollUntilVisible(
      count,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    Finder number(String value) =>
        find.descendant(of: count, matching: find.text(value));
    final size = tester.getSize(count);
    bool struck() => tester
        .widget<AnimatedStrikeText>(find.byType(AnimatedStrikeText).first)
        .struck;
    expect(struck(), isFalse);
    expect(number('9'), findsOneWidget);

    await put(10);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(number('9'), findsOneWidget);
    expect(number('10'), findsOneWidget);
    expect(tester.getSize(count), size);
    await tester.pump(const Duration(milliseconds: 260));
    expect(struck(), isTrue);
    expect(number('9'), findsNothing);
    expect(number('10'), findsOneWidget);

    service.resetAllStats();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 230));
    expect(number('0'), findsNothing);
    expect(number('5'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(number('0'), findsOneWidget);
    expect(tester.getSize(count), size);
  });

  // Уже 411dp не проверяем: `flutter test` рисует шрифтом Ahem, где каждый
  // глиф — квадрат кегля, то есть текст вдвое шире настоящего. На 360dp такой
  // «шрифт» переполняет даже те строки, которые на телефоне помещаются, и
  // тест ловил бы артефакт стенда, а не баг. Настоящая защита от узкого окна
  // и увеличенного системного шрифта — `Expanded`/`Flexible` + многоточие.

  testWidgets('лента проверок натягивает верхний край вместе с обновлением', (
    tester,
  ) async {
    await pumpScreen(tester, width: 411, locale: const Locale('ru'));
    final list = find.byKey(const ValueKey('rc_scroll'));
    final pos = tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(pos.physics, isA<AlwaysScrollableScrollPhysics>());
    expect(pos.physics.parent, isA<BouncingScrollPhysics>());
    expect(
      find.descendant(
        of: list,
        matching: find.byWidgetPredicate(
          (w) => w is StretchingOverscrollIndicator,
        ),
      ),
      findsNothing,
    );

    final finger = await tester.startGesture(tester.getCenter(list));
    for (var i = 0; i < 8; i++) {
      await finger.moveBy(const Offset(0, 14));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(pos.pixels, lessThan(0));
    await finger.up();
    await tester.pumpAndSettle();
    expect(pos.pixels, closeTo(pos.minScrollExtent, .01));
    expect(tester.takeException(), isNull);
  });
}
