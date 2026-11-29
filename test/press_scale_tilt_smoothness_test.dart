import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/wake_task.dart';
import 'package:agysha/screens/wake_task_screen.dart';
import 'package:agysha/utils/perf_prefs.dart';
import 'package:agysha/widgets/press_scale.dart';

/// Регрессы 3D-наклона: он должен появляться уже на коротком тапе, не
/// «щёлкать» на первом касании, не скакать в момент отпускания и работать
/// у квадратов «Запомнить паттерн» так же, как у карточек и кнопок.
void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );

  Widget card() => PressScale(
    child: Container(
      width: 220,
      height: 120,
      decoration: const BoxDecoration(color: Color(0xFF3366AA)),
    ),
  );

  /// Сила наклона по матрице: sin угла вокруг X и Y. В покое — 0.
  double tiltOf(WidgetTester tester) {
    final transform = tester.widget<Transform>(
      find.byKey(const ValueKey('press_scale_transform')),
    );
    final m = transform.transform;
    return math.max(m.entry(1, 2).abs(), m.entry(0, 2).abs());
  }

  Future<TestGesture> pressOffCenter(WidgetTester tester, Finder target) async {
    final rect = tester.getRect(target);
    return tester.startGesture(
      Offset(rect.left + rect.width * 0.78, rect.top + rect.height * 0.72),
    );
  }

  testWidgets('первое касание наклоняется кривой, а не кадром', (tester) async {
    await tester.pumpWidget(host(card()));
    await tester.pump();

    final gesture = await pressOffCenter(tester, find.byType(PressScale));
    await tester.pump();
    final atStart = tiltOf(tester);

    await tester.pump(const Duration(milliseconds: 80));
    final at80 = tiltOf(tester);

    expect(atStart, lessThan(0.02), reason: 'на первом кадре ещё нет угла');
    expect(at80, greaterThan(0.03), reason: 'через 80 мс наклон уже виден');

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('наклон виден на коротком тапе', (tester) async {
    await tester.pumpWidget(host(card()));
    await tester.pump();

    final gesture = await pressOffCenter(tester, find.byType(PressScale));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final beforeRelease = tiltOf(tester);

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 16));
    final afterRelease = tiltOf(tester);

    expect(beforeRelease, greaterThan(0.03));
    expect(
      afterRelease,
      greaterThan(beforeRelease * 0.8),
      reason: 'отпускание не должно обнулять наклон кадром',
    );

    await tester.pumpAndSettle();
  });

  testWidgets('отпускание гасит наклон плавно, без скачка', (tester) async {
    await tester.pumpWidget(host(card()));
    await tester.pump();

    final gesture = await pressOffCenter(tester, find.byType(PressScale));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    final peak = tiltOf(tester);
    expect(peak, greaterThan(0.04));

    await gesture.up();
    var previous = peak;
    var maxStep = 0.0;
    for (var i = 0; i < 22; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final current = tiltOf(tester);
      expect(
        current,
        lessThanOrEqualTo(previous + 0.002),
        reason: 'угол только убывает',
      );
      maxStep = math.max(maxStep, (previous - current).abs());
      previous = current;
    }

    expect(
      maxStep,
      lessThan(peak * 0.5),
      reason: 'ни один кадр не должен сбрасывать больше половины угла',
    );
    expect(previous, lessThan(0.01), reason: 'к концу наклон погашен');
  });

  testWidgets('режим «Оптимизация» не выключает наклон', (tester) async {
    PerfPrefs.enabled.value = true;
    addTearDown(() => PerfPrefs.enabled.value = false);

    await tester.pumpWidget(host(card()));
    await tester.pump();

    final gesture = await pressOffCenter(tester, find.byType(PressScale));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(tiltOf(tester), greaterThan(0.03));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('мелкий элемент наклоняется сильнее крупного', (tester) async {
    Future<double> peak(Widget child) async {
      await tester.pumpWidget(host(child));
      await tester.pump();
      final rect = tester.getRect(find.byType(PressScale));
      final gesture = await tester.startGesture(
        Offset(rect.left + rect.width * 0.8, rect.top + rect.height * 0.75),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      final value = tiltOf(tester);
      await gesture.up();
      await tester.pumpAndSettle();
      return value;
    }

    final small = await peak(
      PressScale(
        child: Container(
          width: 80,
          height: 80,
          decoration: const BoxDecoration(color: Color(0xFF3366AA)),
        ),
      ),
    );
    final large = await peak(card());

    // Квадрат «Запомнить паттерн» — 56–96 px: тот же угол на нём сдвигает
    // углы на пару пикселей и «3D» не читается. Мелкие элементы получают
    // надбавку (до 1.35), крупные остаются как были.
    expect(
      small,
      greaterThan(large * 1.2),
      reason: 'мелкий элемент должен наклоняться заметнее крупного',
    );
  });

  testWidgets('квадраты «Запомнить паттерн» наклоняются в 3D', (tester) async {
    tester.view.physicalSize = const Size(420, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: const WakeTaskScreen(
            taskType: WakeUpTask.pattern,
            isTest: true,
          ),
        ),
      ),
    );
    // Последовательность: 500 мс паузы + 3 × 700 мс показа.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 3200));

    final cell = find.byKey(const ValueKey('pattern_cell_0'));
    expect(cell, findsOneWidget);

    final rect = tester.getRect(cell);
    final gesture = await tester.startGesture(
      Offset(rect.left + rect.width * 0.8, rect.top + rect.height * 0.75),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    final transform = tester.widget<Transform>(
      find.descendant(
        of: cell,
        matching: find.byKey(const ValueKey('press_scale_transform')),
      ),
    );
    final m = transform.transform;
    expect(
      math.max(m.entry(1, 2).abs(), m.entry(0, 2).abs()),
      greaterThan(0.02),
      reason: 'квадрат должен уходить в наклон под пальцем',
    );

    await gesture.up();
    // Неверный тап перезапускает показ последовательности: даём её
    // таймерам отработать, иначе тест падает на «Timer is still pending».
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}
