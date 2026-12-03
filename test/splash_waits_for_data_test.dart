import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/screens/splash_screen.dart';

/// Сплэш не должен превращаться в пустой фон, пока Home ждёт данные.
///
/// Раньше растворение логотипа было последним окном мастер-анимации: к
/// 1950 мс картинка гасла, `onDone` звал `_goHome`, а тот ещё ждал загрузку
/// сервисов. На слабом железе (и особенно после ввода PIN) человек видел
/// пустой экран. Теперь растворение ждёт `SplashScreen.ready`.
void main() {
  testWidgets('сплэш держит логотип, пока данные не готовы', (tester) async {
    final ready = Completer<void>();
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SplashScreen(onDone: () => done++, ready: ready.future),
      ),
    );
    await tester.pump();

    // Старое поведение: к этому моменту логотип уже погас и сплэш ушёл.
    await tester.pump(const Duration(milliseconds: 2200));
    expect(done, 0, reason: 'данные ещё не готовы — сплэш не должен уходить');

    ready.complete();
    // Первый кадр запускает тикер растворения (его время старта — этот
    // кадр), второй уже отсчитывает длительность.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 800));
    expect(done, 1, reason: 'данные пришли — сплэш уходит');
  });

  testWidgets('сплэш не висит вечно, если данные так и не пришли', (
    tester,
  ) async {
    final ready = Completer<void>();
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SplashScreen(onDone: () => done++, ready: ready.future),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 4000));
    expect(done, 1, reason: 'бюджет ожидания истёк — Home должен показаться');
  });
}
