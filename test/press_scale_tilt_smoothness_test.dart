import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/wake_task.dart';
import 'package:agysha/screens/add_habit_screen.dart';
import 'package:agysha/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  testWidgets('раннее отпускание не меняет масштаб скачком', (tester) async {
    await tester.pumpWidget(
      host(
        const PressScale(
          pressedScale: .92,
          curve: Curves.easeOutCubic,
          releaseCurve: Curves.easeInOutCubic,
          child: SizedBox(width: 200, height: 56, child: Text('Сохранить')),
        ),
      ),
    );
    final target = find.text('Сохранить');
    final finger = await tester.startGesture(tester.getCenter(target));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final width = tester.getRect(target).width;
    expect(width, lessThan(194));
    await finger.up();
    await tester.pump();
    expect(tester.getRect(target).width, closeTo(width, .01));
    await tester.pumpAndSettle();
    expect(tester.getRect(target).width, closeTo(200, .01));
  });

  testWidgets('своя кнопка внутри карточки настроек обрабатывает наклон одна', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const PressScale(
          deferToChildPress: true,
          child: Padding(
            padding: EdgeInsets.all(30),
            child: PressScale(
              child: SizedBox(
                width: 160,
                height: 48,
                child: Center(child: Text('Шрифт')),
              ),
            ),
          ),
        ),
      ),
    );
    final faces = find.byKey(const ValueKey('press_scale_transform'));
    Matrix4 pose(int i) => tester.widget<Transform>(faces.at(i)).transform;
    final finger = await tester.startGesture(
      tester.getCenter(faces.last) + const Offset(36, 8),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(pose(0).isIdentity(), isTrue);
    expect(pose(1).entry(0, 2).abs(), greaterThan(.01));
    await finger.cancel();
    await tester.pumpAndSettle();
    final edge = await tester.startGesture(
      tester.getTopLeft(faces.first) + const Offset(12, 12),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(pose(0).entry(0, 2).abs(), greaterThan(.01));
    expect(pose(1).isIdentity(), isTrue);
    await edge.up();
    await tester.pumpAndSettle();
  });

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

  testWidgets('мелкий элемент наклоняется так же, как крупный', (tester) async {
    Future<double> peak(Widget child) async {
      // Свой State на каждый замер: иначе второй замер попадает под
      // repeatGuard первого (он считает реальный DateTime) и наклон
      // вообще не включается — сравнение выходило с нулём.
      await tester.pumpWidget(
        host(KeyedSubtree(key: UniqueKey(), child: child)),
      );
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

    // Владелец просил у квадратов «Запомнить паттерн» тот же 3D, что
    // везде: угол больше не зависит от размера элемента. Объём на мелком
    // даёт перспектива — она задана долей стороны, поэтому квадрат 80 px
    // разворачивается в ту же долю объёма, что и карточка. Надбавка к углу
    // (было до 1.12) читалась как «квадраты наклоняются по-другому».
    expect(
      small,
      closeTo(large, large * 0.02),
      reason: 'наклон не должен зависеть от размера элемента',
    );
  });

  /// Экранные координаты угла карточки после матрицы наклона (с делением
  /// на w — без него перспективы не видно вовсе).
  List<double> project(Matrix4 m, double x, double y) {
    final s = m.storage;
    final w = s[3] * x + s[7] * y + s[15];
    return [
      (s[0] * x + s[4] * y + s[12]) / w,
      (s[1] * x + s[5] * y + s[13]) / w,
    ];
  }

  testWidgets('наклон работает, но не коробит текст на краях', (tester) async {
    await tester.pumpWidget(host(card()));
    await tester.pump();
    final rect = tester.getRect(find.byType(PressScale));
    // Палец у правого нижнего угла: этот край должен стать ближе к зрителю.
    final gesture = await tester.startGesture(
      Offset(rect.right - 12, rect.bottom - 10),
    );
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final m = tester
        .widget<Transform>(find.byKey(const ValueKey('press_scale_transform')))
        .transform;
    expect(tiltOf(tester), greaterThan(0.05));
    expect([m.entry(3, 0), m.entry(3, 1), m.entry(3, 2)], [0, 0, 0]);

    final hx = rect.width / 2, hy = rect.height / 2;
    final topL = project(m, -hx, -hy), topR = project(m, hx, -hy);
    final botL = project(m, -hx, hy), botR = project(m, hx, hy);
    final topW = topR[0] - topL[0];
    final botW = botR[0] - botL[0];
    final leftH = botL[1] - topL[1];
    final rightH = botR[1] - topR[1];

    expect(
      botW,
      closeTo(topW, 1e-8),
      reason: 'масштаб штрихов не зависит от вертикального положения',
    );
    expect(
      rightH,
      closeTo(leftH, 1e-8),
      reason: 'масштаб штрихов не зависит от горизонтального положения',
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('кнопки привычки мягко наклоняются без завала вбок', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    await tester.pumpWidget(
      const LocaleProvider(
        locale: Locale('ru'),
        child: MaterialApp(home: AddHabitScreen()),
      ),
    );
    await tester.pumpAndSettle();
    for (final caption in ['Сохранить', 'Сменить иконку']) {
      final label = find.text(caption);
      final button = find
          .ancestor(of: label, matching: find.byType(PressScale))
          .first;
      final rect = tester.getRect(button);
      final finger = await tester.startGesture(
        Offset(rect.right - 5, rect.center.dy),
      );
      await tester.pump();
      var previous = 0.0;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final pose = tester.renderObject(label).getTransformTo(null);
        final yaw = pose.entry(0, 2);
        expect((yaw - previous).abs(), lessThan(.023));
        expect(pose.entry(1, 0).abs(), lessThan(.018));
        final face = tester.widget<Transform>(find.ancestor(
          of: label, matching: find.byKey(const ValueKey('press_scale_transform')),
        ).first).transform;
        expect(pose.storage.take(12), orderedEquals(face.storage.take(12)));
        previous = yaw;
      }
      expect(previous, inExclusiveRange(.06, .14));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(tester.renderObject(label).getTransformTo(null).entry(0, 2), 0);
    }
  });

  testWidgets('«Вспомнить всё» наклоняется и сжимается целиком', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    await tester.pumpWidget(
      const LocaleProvider(
        locale: Locale('ru'),
        child: MaterialApp(home: AddHabitScreen()),
      ),
    );
    final card = find.byKey(const ValueKey('habit_reminder_press'));
    await tester.scrollUntilVisible(
      card,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final rect = tester.getRect(card);
    final finger = await tester.startGesture(
      Offset(rect.left + 18, rect.top + 22),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 230));
    final face = find
        .descendant(
          of: card,
          matching: find.byKey(const ValueKey('press_scale_transform')),
        )
        .first;
    final active = tester.widget<Transform>(face).transform;
    expect(active.entry(0, 0), lessThan(0.98));
    expect(active.entry(0, 2).abs(), greaterThan(0.05));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(tester.widget<Transform>(face).transform.isIdentity(), isTrue);
  });

  testWidgets('дрожание пальца не трясёт карточку', (tester) async {
    await tester.pumpWidget(host(card()));
    await tester.pump();
    final rect = tester.getRect(find.byType(PressScale));
    final base = rect.center + const Offset(-60, 20);
    final gesture = await tester.startGesture(base);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final values = <double>[];
    for (var i = 0; i < 24; i++) {
      await gesture.moveTo(
        base + Offset(i.isEven ? 1.4 : -1.4, i % 3 == 0 ? 1.2 : -1.2),
      );
      await tester.pump(const Duration(milliseconds: 16));
      values.add(tiltOf(tester));
    }
    var maxStep = 0.0;
    for (var i = 1; i < values.length; i++) {
      maxStep = math.max(maxStep, (values[i] - values[i - 1]).abs());
    }
    expect(
      maxStep,
      lessThan(0.003),
      reason: 'наклон дёргается на дрожании пальца (max шаг $maxStep)',
    );

    await gesture.up();
    await tester.pumpAndSettle();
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
