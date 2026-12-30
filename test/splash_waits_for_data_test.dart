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
    expect(tester.widget<Text>(find.text('& CHLOE SHAT🏍️')).style,
        tester.widget<Text>(find.text('POWERED BY LARAPOND')).style);
    final logo = find.descendant(
      of: find.byKey(const ValueKey('splash_logo_blend')),
      matching: find.byType(Opacity),
    );
    double logoOpacity() => tester.widget<Opacity>(logo).opacity;
    expect(logoOpacity(), 0);
    await tester.pump(const Duration(milliseconds: 440));
    expect(logoOpacity(), inExclusiveRange(0, 0.3));

    // Старое поведение: к этому моменту логотип уже погас и сплэш ушёл.
    await tester.pump(const Duration(milliseconds: 1760));
    expect(done, 0, reason: 'данные ещё не готовы — сплэш не должен уходить');
    expect(logoOpacity(), 1, reason: 'сам логотип остаётся видимым');

    ready.complete();
    // Первый кадр обрабатывает Future, следующий запускает тикер.
    // Только потом двигаем часы внутри уже видимой анимации.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(logoOpacity(), inExclusiveRange(0, 1));
    expect(done, 0);
    await tester.pump(const Duration(milliseconds: 250));
    expect(logoOpacity(), 0);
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
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 3400));
    expect(done, 1, reason: 'бюджет ожидания истёк — Home должен показаться');
  });
}
