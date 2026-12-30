import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/l10n/translations.dart';
import 'package:agysha/models/alarm.dart';
import 'package:agysha/models/habit.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/services/timer_service.dart';
import 'package:agysha/widgets/animated_fab_row.dart';
import 'package:agysha/widgets/section_pill.dart';
import 'package:agysha/widgets/ada_winter.dart';

void main() {
  late Directory tmpDir;

  const double fullPill = 56;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    sectionPillSnapByPage.clear();
    sectionPillSnapTarget.value = null;
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    SharedPreferences.setMockInitialValues(<String, Object>{
      'welcome_dismissed': true,
      'popup_warning_shown': true,
      'last_home_tab': 0,
    });
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_pill_transition');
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
    await TimerService().load();
    await AlarmService().load();
    for (final a in AlarmService().alarms.toList()) {
      await AlarmService().remove(a.id);
    }
    for (var i = 0; i < 20; i++) {
      await AlarmService().add(
        Alarm(
          id: 'a$i',
          time: TimeOfDay(hour: 6, minute: i % 60),
        ),
      );
    }
    await HabitService().load();
    for (final h in HabitService().habits.toList()) {
      await HabitService().remove(h.id);
    }
    for (var i = 0; i < 10; i++) {
      await HabitService().add(
        Habit(
          id: 'h$i',
          name: 'Привычка $i',
          iconCodePoint: 57690,
          activeDays: const [1, 2, 3, 4, 5, 6, 7],
        ),
      );
    }
    await TaskService().load();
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

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 600));
  }

  double pillHeight(WidgetTester tester) {
    final finder = find.byType(SectionPill);
    if (finder.evaluate().isEmpty) return 0;
    return tester.getSize(finder.first).height;
  }

  Future<void> swipePage(WidgetTester tester, {required bool left}) async {
    final g = await tester.startGesture(
      left ? const Offset(385, 62) : const Offset(26, 62),
    );
    await tester.pump(const Duration(milliseconds: 40));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(Offset(left ? -30 : 30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));
  }

  testWidgets('прокрутка синхронно убирает и возвращает панель и кнопки', (
    tester,
  ) async {
    await boot(tester);
    final pill = find.byType(SectionPill);
    final fab = find.byType(AnimatedFabRow);
    double opacity(Finder host) => tester
        .widget<Opacity>(
          find.descendant(of: host, matching: find.byType(Opacity)).first,
        )
        .opacity;
    double checkSync() {
      final progress = tester
          .widget<SectionPillHost>(find.byType(SectionPillHost))
          .progress
          .value;
      expect(opacity(fab), progress);
      final count = sectionCount.value;
      double reveal(int i) => tester
          .widget<Opacity>(find.byKey(ValueKey('section_reveal_$i')))
          .opacity;
      final visible = List.generate(count, reveal);
      if (progress > .15 && progress < .85) {
        expect(visible.first, greaterThan(visible.last));
      }
      final background = find.byKey(const ValueKey('section_background'));
      final dock = tester.getRect(pill);
      expect(dock.left, greaterThanOrEqualTo(12));
      expect(dock.right, lessThanOrEqualTo(411 - 88));
      expect(dock.center.dx, closeTo((12 + 411 - 88) / 2, .01));
      expect(tester.getRect(background).left, closeTo(dock.left, .01));
      final width = tester.getSize(background).width;
      final cap = find.ancestor(of: background, matching: find.byType(AdaSnow));
      expect(tester.getRect(cap), tester.getRect(background));
      final fullWidth = tester.getSize(pill).width;
      if (progress == 0 || progress == 1) {
        expect(width, closeTo(fullWidth * progress, .01));
      } else {
        expect(width, inExclusiveRange(0, fullWidth));
        for (var i = 0; i < count; i++) {
          if (visible[i] > .5) {
            final icon = find.byKey(ValueKey('section_icon_$i'));
            expect(tester.getRect(icon).right, lessThan(dock.left + width));
          }
        }
      }
      expect(pillHeight(tester), fullPill);
      return progress;
    }

    expect(checkSync(), 1);
    Future<void> scroll(double dy) async {
      await tester.drag(find.byType(HomeScreen), Offset(0, dy));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(checkSync(), inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 330));
      expect(checkSync(), inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 350));
    }

    await scroll(-160);
    expect(checkSync(), 0);
    expect(pill.hitTestable(), findsNothing);
    await scroll(220);
    expect(checkSync(), 1);
    expect(pill.hitTestable(), findsOneWidget);

    // Reversing mid-flight must continue from the same visible width.
    sectionPillVisible.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    final halfway = checkSync();
    sectionPillVisible.value = true;
    await tester.pump();
    expect(checkSync(), closeTo(halfway, .001));
    await tester.pump(const Duration(milliseconds: 80));
    expect(checkSync(), inExclusiveRange(halfway, 1));
    await tester.pump(const Duration(milliseconds: 450));
    expect(checkSync(), 1);
  });

  testWidgets('быстрый свайп гасит скорость без перелёта и скачка в конце', (
    tester,
  ) async {
    await boot(tester);
    final ctrl = tester.widget<PageView>(find.byType(PageView)).controller!;
    final drag = await tester.startGesture(const Offset(390, 400));
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(-37, 0));
      await tester.pump(const Duration(milliseconds: 10));
    }
    await drag.up();
    await tester.pump();
    var last = ctrl.offset;
    expect(last, inExclusiveRange(260, 410));
    var lastStep = 0.0;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 8));
      final x = ctrl.offset;
      expect(x, inInclusiveRange(last, 411.00001));
      if (x != last) lastStep = x - last;
      last = x;
    }
    expect(last, closeTo(411, .0001));
    expect(lastStep, lessThan(.08));
    expect(ctrl.position.isScrollingNotifier.value, isFalse);
  });

  testWidgets('свайп между разделами: таблетка остаётся полной', (
    tester,
  ) async {
    await boot(tester);
    expect(pillHeight(tester), fullPill);
    final cells = find.descendant(
      of: find.byType(SectionPill),
      matching: find.byType(InkWell),
    );
    final original = tester.widgetList<InkWell>(cells).toList();
    expect(original.length, sectionCount.value);

    await swipePage(tester, left: true);
    expect(
      tester.widgetList<InkWell>(cells),
      orderedEquals(original),
      reason: 'смена выделения не пересобирает все кнопки разделов',
    );
    expect(sectionCurrentIndex.value, 1);
    expect(pillHeight(tester), fullPill);

    await swipePage(tester, left: false);
    expect(sectionCurrentIndex.value, 0);
    expect(pillHeight(tester), fullPill);
  });

  testWidgets('тап по разделу: переключает страницу, таблетка полная', (
    tester,
  ) async {
    await boot(tester);
    await swipePage(tester, left: true);
    expect(sectionCurrentIndex.value, 1);

    final pill = find.byType(SectionPill).first;
    final alarmsLabel = Translations.alarmsOf(tester.element(pill));
    await tester.tap(
      find.descendant(
        of: pill,
        matching: find.widgetWithText(InkWell, alarmsLabel),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));

    expect(sectionCurrentIndex.value, 0);
    expect(pillHeight(tester), fullPill);
  });

  testWidgets(
    'удержание показывает раздел, короткая тяга и разворот идут без паузы',
    (tester) async {
      await boot(tester);
      final target = tester.getCenter(
        find.byKey(const ValueKey('section_icon_1')),
      );
      final finger = await tester.startGesture(target);
      await tester.pump();
      Future<void> frames(int n) async {
        for (var i = 0; i < n; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      await frames(24);
      expect(
        sectionRailPage.value,
        inExclusiveRange(.20, .80),
        reason: 'после зажатия соседняя страница едет постепенно',
      );
      await frames(20);
      expect(sectionRailPage.value, closeTo(1, .005));
      expect(sectionCurrentIndex.value, 0);
      for (var i = 0; i < 14; i++) {
        await finger.moveBy(const Offset(1, 0));
        await frames(1);
      }
      final right = sectionRailPage.value;
      expect(right, greaterThan(1.05));
      for (var i = 0; i < 14; i++) {
        await finger.moveBy(const Offset(-1, 0));
        await frames(1);
      }
      expect(sectionRailPage.value, lessThan(right));
      await finger.up();
      await frames(40);
      expect(sectionCurrentIndex.value, 1);
      expect(sectionRailPage.value, closeTo(1, .001));
    },
  );

  testWidgets('тяга таблетки ведёт экраны плавно: карусель догоняет палец, '
      'не прыгает 1:1, и доводится на отпускании', (tester) async {
    await boot(tester);
    expect(sectionRailPage.value, 0);

    final center = tester.getCenter(find.byType(SectionPill).first);
    final g = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 20));

    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final selection = find.byKey(const ValueKey('section_selection'));
    var previous = tester.getCenter(selection).dx;
    void checkForward() {
      final x = tester.getCenter(selection).dx;
      expect(
        x,
        greaterThanOrEqualTo(previous - .2),
        reason: 'выделение не должно отскакивать к предыдущей странице',
      );
      previous = x;
    }

    // Первый сдвиг лишь распознаёт жест (touch-slop) — камень ещё стоит.
    await g.moveBy(const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 16));
    // Осознанный сдвиг вправо: палец задаёт цель таблетки.
    await g.moveBy(const Offset(80, 0));
    await tester.pump(const Duration(milliseconds: 16));
    final target = sectionDragPage.value;
    expect(target, isNotNull, reason: 'палец ведёт камень');
    expect(target!, greaterThan(0));

    // ОДИН кадр спустя карусель ещё НЕ на цели: экран догоняет палец
    // пружиной (плавно), а не телепортируется 1:1.
    await tester.pump(const Duration(milliseconds: 16));
    final justAfter = sectionRailPage.value;
    expect(
      justAfter,
      lessThan(target),
      reason: 'экран не должен прыгать на цель в первом же кадре',
    );

    // A long press across three pages must not race through a whole
    // page in two frames. Check every step as well as the final position.
    var lastPage = justAfter;
    for (var i = 0; i < 55; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      checkForward();
      final page = sectionRailPage.value;
      expect(page - lastPage, inInclusiveRange(0, .095));
      lastPage = page;
      if (i == 51) {
        expect(sectionRailPage.value, closeTo(target, .04));
        expect(
          sectionCurrentIndex.value,
          0,
          reason: 'во время ведения не переключаем содержимое заголовков',
        );
      }
    }
    double scale(String key) => tester
        .renderObject(find.byKey(ValueKey(key)))
        .getTransformTo(null)
        .entry(0, 0);
    final icon = 'section_icon_${sectionRailPage.value.round()}';
    expect(scale('section_selection'), lessThan(.96));
    expect(scale(icon), lessThan(.96));
    expect(scale('section_icon_0'), 1);

    // Отпускаем: пружина доводит раздел до ближайшего.
    await g.up();
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scale('section_selection'), closeTo(1, .001));
    expect(scale(icon), 1);
    final settled = sectionRailPage.value;
    expect(
      (settled - settled.round()).abs(),
      lessThan(0.05),
      reason: 'после отпускания карусель успокаивается на целом разделе',
    );
    expect(sectionCurrentIndex.value, settled.round());
  });
}
