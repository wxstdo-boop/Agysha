import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Панель обязана стоять на месте: смена раскладки — кросс-фейд без сдвига,
/// а при наклоне буква остаётся в центре клавиши.
///
/// Раньше новые буквы въезжали снизу, а старые уезжали: полкадра на экране
/// жили два ряда со смещением, и набор читался как «буквы дёргаются и
/// смещаются». Наклон клавиши под пальцем добавлял к этому перекос шляпки.
void main() {
  Future<void> pumpKeyboard(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: InlineKeyboard(
                keyHeight: 44,
                onChar: (_) {},
                onBackspace: () {},
                onSpace: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder letter(String text) => find.descendant(
    of: find.byType(InlineKeyboard),
    matching: find.text(text),
  );

  testWidgets('боковая тяга растягивает панель и отпускает без сворачивания', (
    tester,
  ) async {
    var closes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: InlineKeyboard(
                onChar: (_) {},
                onSpace: () {},
                onBackspace: () {},
                onCollapse: () => closes++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('keyboard_elastic_panel'));
    double scale() => tester.widget<Transform>(panel).transform.entry(0, 0);
    for (final sign in [-1.0, 1.0]) {
      final finger = await tester.startGesture(
        tester.getRect(panel).topCenter + const Offset(0, 18),
      );
      await finger.moveBy(Offset(sign * 32, 0));
      await finger.moveBy(Offset(sign * 66, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(scale(), inExclusiveRange(1, 1.01));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scale(), inExclusiveRange(1.02, 1.07));
      final before = tester.widget<Transform>(panel).transform.entry(0, 1);
      await finger.moveBy(Offset(-sign * 132, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        tester.widget<Transform>(panel).transform.entry(0, 1).sign,
        before.sign,
      );
      await finger.up();
      await tester.pumpAndSettle();
      expect(scale(), 1);
    }
    expect(closes, 0);
  });

  testWidgets('смена раскладки не сдвигает буквы по вертикали', (tester) async {
    await pumpKeyboard(tester);
    const old = ['й', 'ц', 'ф', 'ы', 'я', 'ч'];
    final before = <String, Rect>{
      for (final ch in old) ch: tester.getRect(letter(ch).first),
    };

    await tester.tap(letter('EN'));
    // Первый кадр переключения: старый ряд ещё виден и обязан стоять там же.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    for (final ch in old) {
      final found = letter(ch);
      if (found.evaluate().isEmpty) continue;
      final now = tester.getRect(found.first);
      expect(
        (now.top - before[ch]!.top).abs(),
        lessThan(0.5),
        reason: 'буква «$ch» съехала по вертикали при смене раскладки',
      );
      expect(
        (now.left - before[ch]!.left).abs(),
        lessThan(0.5),
        reason: 'буква «$ch» съехала по горизонтали при смене раскладки',
      );
    }
    await tester.pumpAndSettle();
  });

  testWidgets('наклон сохраняет букву в центре клавиши', (tester) async {
    await pumpKeyboard(tester);
    final key = letter('й').first;
    final rest = tester.getRect(key);

    final gesture = await tester.startGesture(
      tester.getCenter(key) + const Offset(7, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final pressed = tester.getRect(key);
    expect(
      tester.renderObject(key).getTransformTo(null).entry(0, 2).abs(),
      lessThan(0.0001),
      reason: 'буква не наклоняется — двигается декоративное стекло клавиши',
    );
    final glass = find.descendant(
      of: find.ancestor(of: key, matching: find.byType(PressScale)).first,
      matching: find.byKey(const ValueKey('key_glass')),
    );
    expect(glass, findsOneWidget);
    expect(
      tester.widget<Transform>(glass).transform.entry(0, 0),
      greaterThan(1.001),
      reason: 'стекло клавиши растягивается в сторону пальца',
    );
    await gesture.up();
    await tester.pumpAndSettle();

    // Наклон и сжатие должны сохранять общий центр буквы и клавиши.
    expect(
      (pressed.center.dx - rest.center.dx).abs(),
      lessThan(1.0),
      reason: 'буква уехала вбок при нажатии',
    );
    expect(
      (pressed.center.dy - rest.center.dy).abs(),
      lessThan(1.0),
      reason: 'буква уехала по вертикали при нажатии',
    );
    expect(
      pressed.width,
      greaterThan(rest.width * 0.85),
      reason: 'нажатие не должно «скукоживать» букву до нечитаемой',
    );
  });

  testWidgets('строчные буквы подняты на 2 px, заглавные и цифры — нет', (
    tester,
  ) async {
    await pumpKeyboard(tester);
    final lifts = find.byKey(const ValueKey('ada_letter_optical_lift'));
    // 11 + 11 + 10 строчных букв в русской раскладке.
    expect(lifts, findsNWidgets(32));
    for (var i = 0; i < 32; i++) {
      final transform = tester.widget<Transform>(lifts.at(i)).transform;
      expect(transform.getTranslation().x, 0);
      expect(transform.getTranslation().y, closeTo(-2, 0.001));
    }
    // Цифры и заглавные уже центрированы самой шрифтовой строкой.
    expect(find.ancestor(of: letter('1').first, matching: lifts), findsNothing);
    expect(find.ancestor(of: letter('Й').first, matching: lifts), findsNothing);

    await tester.tap(letter('EN'));
    await tester.pumpAndSettle();
    // 10 + 9 + 7 строчных латинских букв.
    expect(lifts, findsNWidgets(26));
    expect(
      find.ancestor(of: letter('q').first, matching: lifts),
      findsOneWidget,
    );
    expect(find.ancestor(of: letter('Q').first, matching: lifts), findsNothing);

    await tester.tap(letter('!#'));
    await tester.pumpAndSettle();
    expect(lifts, findsNothing);
  });

  testWidgets('анимация полки не пересобирает клавиатуру каждый кадр', (
    tester,
  ) async {
    var open = true;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 380,
              child: StatefulBuilder(
                builder: (context, setState) {
                  update = setState;
                  return InlineKeyboardShelf(
                    open: open,
                    keyHeight: 52,
                    onExpand: () => setState(() => open = true),
                    onCollapse: () => setState(() => open = false),
                    onChar: (_) {},
                    onBackspace: () {},
                    onSpace: () {},
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    update(() => open = false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final keyboard = tester.widget<InlineKeyboard>(find.byType(InlineKeyboard));
    final handle = tester.widget<InlineKeyboardHandle>(
      find.byType(InlineKeyboardHandle),
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      identical(
        tester.widget<InlineKeyboard>(find.byType(InlineKeyboard)),
        keyboard,
      ),
      isTrue,
      reason: 'клавиатура пересобирается на каждом кадре сворачивания',
    );
    expect(
      identical(
        tester.widget<InlineKeyboardHandle>(find.byType(InlineKeyboardHandle)),
        handle,
      ),
      isTrue,
      reason: 'ручка пересобирается на каждом кадре сворачивания',
    );
    await tester.pumpAndSettle();

    update(() => open = true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final opening = tester.widget<InlineKeyboard>(find.byType(InlineKeyboard));
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      identical(
        tester.widget<InlineKeyboard>(find.byType(InlineKeyboard)),
        opening,
      ),
      isTrue,
      reason: 'клавиатура пересобирается на каждом кадре раскрытия',
    );
    await tester.pumpAndSettle();
  });
}
