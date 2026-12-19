import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/screens/splash_screen.dart';

/// Сплэш уходил на главную по настенному таймеру, а не по концу своей
/// анимации. На холодном старте первые кадры приходят с задержкой, контроллер
/// отстаёт — и экран менялся, когда анимация прошла только часть пути
/// («сплэш заканчивается раньше времени»). Теперь сигнал даёт
/// AnimationStatus.completed.
void main() {
  testWidgets('длинный первый кадр не пропускает логотип', (tester) async {
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(onDone: () => done++)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2300));
    expect(done, 0);
    final logo = find.descendant(
      of: find.byKey(const ValueKey('splash_logo_blend')),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(logo).opacity, greaterThan(.5));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(done, 1);
  });

  testWidgets('время в фоне не съедает заставку', (tester) async {
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(onDone: () => done++)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 15));
    expect(done, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(done, 0);
    await tester.pump(const Duration(milliseconds: 900));
    expect(done, 1);
  });

  testWidgets('сплэш не уходит раньше конца своей анимации', (tester) async {
    final previous = FlutterError.onError;
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = previous);

    var done = 0;
    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(onDone: () => done++)),
    );
    // Первый кадр сплэша: контроллер стартует после него (иначе на холодном
    // старте анимация успевала пролететь до первого видимого кадра).
    await tester.pump();

    // Кадров пришло мало: прошло 1900 мс, анимация ещё не доиграна (1950 мс).
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 1300));
    expect(done, 0, reason: 'уходить, пока анимация не проиграна, нельзя');

    // Ход доигран — экран меняется.
    await tester.pump(const Duration(milliseconds: 200));
    expect(done, 1);

    // Страховочный таймер не должен увести второй раз.
    await tester.pump(const Duration(milliseconds: 4000));
    expect(done, 1);
  });

  testWidgets('медленные кадры не укорачивают сплэш', (tester) async {
    final previous = FlutterError.onError;
    FlutterError.onError = (_) {};
    final previousDilation = timeDilation;
    // Кадры приходят вдвое медленнее настенного времени — ровно то, что
    // бывает на холодном старте, когда главный изолят ещё разбирает
    // хранилище.
    timeDilation = 2;
    addTearDown(() {
      FlutterError.onError = previous;
      timeDilation = previousDilation;
    });

    var done = 0;
    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(onDone: () => done++)),
    );
    await tester.pump();
    // Настенное время сплэша вышло, а анимация прошла только половину:
    // старый Timer уводил экран именно здесь.
    await tester.pump(const Duration(milliseconds: 1950));
    expect(done, 0, reason: 'анимация не доиграна — уходить рано');

    // Досчитали ход — экран меняется.
    await tester.pump(const Duration(milliseconds: 2000));
    expect(done, 1);
    await tester.pump(const Duration(milliseconds: 4000));
    expect(done, 1);
  });
}
