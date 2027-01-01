import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/swipe_to_delete.dart';

/// Свайп-удаление: карточка едет 1:1 за пальцем, красная плашка ПРОЯВЛЯЕТСЯ
/// по ходу жеста, а возврат идёт мягко (без мгновенного щелчка).
void main() {
  Future<void> pumpCard(
    WidgetTester tester, {
    ValueChanged<DismissDirection>? onDismissed,
    ConfirmDismissCallback? confirmDismiss,
  }) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: SwipeToDelete(
                  dismissKey: const ValueKey('d'),
                  onDismissed: onDismissed,
                  confirmDismiss: confirmDismiss,
                  child: const Card(
                    child: SizedBox(
                      height: 80,
                      child: Center(child: Text('card')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double dx(WidgetTester tester, Offset start) =>
      (tester.getTopLeft(find.text('card')) - start).dx;

  /// Альфа красной плашки (первый цвет градиента) — по ней видно, насколько
  /// плашка проявилась.
  double redAlpha(WidgetTester tester) {
    final container = tester.widgetList<Container>(
      find.descendant(
        of: find.byType(SwipeToDelete),
        matching: find.byType(Container),
      ),
    );
    for (final c in container) {
      final d = c.decoration;
      if (d is BoxDecoration && d.gradient is LinearGradient) {
        return (d.gradient! as LinearGradient).colors.first.a;
      }
    }
    return -1;
  }

  testWidgets('карточка идёт 1:1 за пальцем (без лага)', (tester) async {
    await pumpCard(tester);
    final start = tester.getTopLeft(find.text('card'));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('card')),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    var raw = 60.0;
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(-8, 0));
      raw += 8;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      (-raw - dx(tester, start)).abs(),
      lessThan(2.0),
      reason: 'карточка едет ровно за пальцем',
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('резкий возврат вправо закрывает карточку плавно без удаления', (tester) async {
    var confirmations = 0;
    await pumpCard(tester, confirmDismiss: (_) async { confirmations++; return true; });
    final card = find.text('card');
    final start = tester.getTopLeft(card);
    final gesture = await tester.startGesture(tester.getCenter(card));
    await gesture.moveBy(const Offset(-150,0));
    await tester.pump(const Duration(milliseconds: 45));
    final left = dx(tester,start);
    expect(left, lessThan(-100));
    await gesture.moveBy(const Offset(240,0));
    await gesture.up();
    await tester.pump();
    expect(dx(tester,start), closeTo(left,1));
    await tester.pump(const Duration(milliseconds: 75));
    expect(dx(tester,start), inExclusiveRange(left,-1));
    await tester.pumpAndSettle();
    expect(dx(tester,start),closeTo(0, .1));
    expect(confirmations,0);
  });

  testWidgets('красная плашка появляется постепенно по ходу жеста', (
    tester,
  ) async {
    await pumpCard(tester);
    expect(redAlpha(tester), lessThan(0.01), reason: 'в покое плашки нет');
    final layers = tester.widget<Stack>(find.byKey(const ValueKey('d')));
    final background = layers.children.first as Positioned;
    expect(
      background.child,
      isA<SizedBox>(),
      reason: 'пустой фон без слоя прозрачности',
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('card')),
    );
    await tester.pump();
    // Плашка видна сразу по ходу жеста и наливается дальше
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    final early = redAlpha(tester);
    expect(early, greaterThan(0.01), reason: 'плашка идёт сразу за карточкой');

    await gesture.moveBy(const Offset(-140, 0));
    await tester.pump();
    final later = redAlpha(tester);

    expect(
      later,
      greaterThan(early),
      reason: 'чем дальше свайп, тем плотнее красный',
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('сильный свайп удаляет карточку', (tester) async {
    var dismissed = false;
    await pumpCard(
      tester,
      onDismissed: (_) => dismissed = true,
      confirmDismiss: (_) async => true,
    );
    await tester.fling(find.text('card'), const Offset(-320, 0), 1500);
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
  });

  testWidgets('возврат домой плавный, без мгновенного щелчка', (tester) async {
    await pumpCard(tester);
    final start = tester.getTopLeft(find.text('card'));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('card')),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(-90, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();

    final samples = <double>[];
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      samples.add(dx(tester, start));
    }
    var maxStep = 0.0;
    for (var i = 1; i < samples.length; i++) {
      final step = samples[i] - samples[i - 1];
      if (step > maxStep) maxStep = step;
    }
    expect(
      maxStep,
      lessThan(0.05 * 400),
      reason: 'возврат не прыгает кадром',
    );
    // Мягкий возврат: путь не пройден за считанные кадры.
    final firstAt = samples.indexWhere((v) => v.abs() < 1.0);
    expect(
      firstAt,
      greaterThan(5),
      reason: 'возврат занимает заметное время, а не один кадр',
    );
  });

  testWidgets('красная плашка совпадает по высоте с карточкой, а не с обёрткой', (
    tester,
  ) async {
    // Карточка с нижним зазором (как у будильников/привычек: margin снизу 8).
    // Обёртка Dismissible по высоте = карточка + margin. Если фон удаления
    // рисовать во всю обёртку, плашка окажется выше карточки на величину
    // margin — «неровный красный фон». `inset` повторяет margin карточки,
    // поэтому высота фона обязана совпасть с высотой карточки.
    const cardMargin = EdgeInsets.only(bottom: 8);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: SwipeToDelete(
                  dismissKey: const ValueKey('d'),
                  inset: cardMargin,
                  child: Card(
                    margin: cardMargin,
                    child: const SizedBox(
                      height: 80,
                      child: Center(child: Text('card')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Тянем, чтобы фон стал видимым и отрисовался с реальными размерами.
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('card')),
    );
    await gesture.moveBy(const Offset(-160, 0));
    await tester.pump();

    // `find.byType(Card)` даёт внешний бокс виджета ВМЕСТЕ с margin
    // (88 = 80 контента + 8 снизу), а рисуется карточка в области без margin
    // (80). Фон удаления обязан совпасть именно с нарисованной областью.
    final cardOuter = tester.getSize(find.byType(Card));
    final paintedCardHeight = cardOuter.height - cardMargin.bottom;
    final bgSize = tester.getSize(
      find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).gradient is LinearGradient,
      ),
    );
    expect(
      bgSize.height,
      moreOrLessEquals(paintedCardHeight, epsilon: 0.5),
      reason: 'фон удаления должен быть вровень с карточкой, без её margin',
    );
    // И фон НЕ растянут на всю обёртку (иначе был бы выше карточки).
    expect(
      bgSize.height,
      lessThan(cardOuter.height),
      reason: 'фон не должен включать margin карточки',
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('красная плашка удаления при свайпе прилегает вплотную к карточке (без зазора)', (tester) async {
    const cardMargin = EdgeInsets.symmetric(horizontal: 16);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: SwipeToDelete(
                  dismissKey: const ValueKey('gap_test'),
                  inset: cardMargin,
                  child: Card(
                    margin: cardMargin,
                    child: const SizedBox(height: 80, child: Center(child: Text('flush_card'))),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(tester.getCenter(find.text('flush_card')));
    await gesture.moveBy(const Offset(-100, 0));
    await tester.pump();

    // В Flutter RenderBox карточки включает margin, а рисуемая область - это Material внутри Card
    final materialFinder = find.descendant(of: find.byType(Card), matching: find.byType(Material));
    final materialRect = tester.getRect(materialFinder.first);
    final bgFinder = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).gradient is LinearGradient,
    );
    final bgRect = tester.getRect(bgFinder);

    // Зазор между правым краем рисуемой карточки и левым краем фона удаления должен быть строго 0
    final gap = (bgRect.left - materialRect.right).abs();
    expect(gap, lessThan(1.0), reason: 'красный фон должен идти вплотную к карточке');

    await gesture.up();
    await tester.pumpAndSettle();
  });
}
