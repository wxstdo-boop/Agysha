import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/smooth_typing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('быстрые касания по краям клавиш сразу попадают в поле Ады', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showAiGuideChat(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    final keyboard = find.byType(InlineKeyboard);
    final input = tester.widget<TextField>(find.byType(TextField).last);
    final typing = tester.widget<SmoothTyping>(find.byType(SmoothTyping).last);
    expect(typing.controller, same(input.controller));
    expect(typing.smoothCursor, isTrue);
    expect(input.showCursor, isFalse);
    expect(typing.initialOpacity, 0);
    expect(typing.duration, const Duration(milliseconds: 220));

    Finder key(String glyph) => find
        .ancestor(
          of: find.descendant(of: keyboard, matching: find.text(glyph)).first,
          matching: find.byType(PressScale),
        )
        .first;
    final first = key('й');
    final second = key('ц');
    final r1 = tester.getRect(first);
    final r2 = tester.getRect(second);
    final glyph = find.descendant(of: keyboard, matching: find.text('й')).first;
    final ink = tester.getRect(glyph);
    final natural = tester.getSize(glyph);
    final layout = tester.widget<InlineKeyboard>(keyboard);
    expect(layout.keyHeight, 46);
    expect(layout.wideLetters, isFalse);
    expect(ink.width, closeTo(natural.width, .001));
    expect(ink.height, closeTo(natural.height, .001));
    expect(ink.left, greaterThan(r1.left));
    expect(ink.right, lessThan(r1.right));

    final left = Offset(r1.right - 1, r1.center.dy);
    final right = Offset(r2.left + 1, r2.center.dy);

    // Every touch enters one letter, including repeated hits without waiting
    // for pointer feedback or a new frame, and fingers held concurrently.
    final a = await tester.startGesture(left, pointer: 19);
    final b = await tester.startGesture(right, pointer: 20);
    await b.up();
    await a.up();
    await tester.tapAt(left);
    await tester.tapAt(left);
    await tester.tapAt(right);
    expect(input.controller!.text, 'Йцййц');

    double scale() => tester
        .widget<Transform>(
          find.descendant(
            of: first,
            matching: find.byKey(const ValueKey('press_scale_transform')),
          ),
        )
        .transform
        .entry(0, 0);
    double capAlpha() {
      final overlay = tester.widget<DecoratedBox>(
        find.descendant(
          of: first,
          matching: find.byKey(const ValueKey('inline_keyboard_press_overlay')),
        ),
      );
      return (overlay.decoration as BoxDecoration).color!.a;
    }

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 62));
    expect(scale(), lessThan(0.997), reason: 'short taps show a soft pulse');
    expect(capAlpha(), greaterThan(0), reason: 'short taps light the key cap');
    await tester.pumpAndSettle();
    expect(scale(), closeTo(1, 0.0001), reason: 'the pulse fully releases');

    expect(capAlpha(), closeTo(0, 0.001));
    final partial = await tester.startGesture(left, pointer: 21);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 54));
    expect(scale(), inExclusiveRange(.95, .998));
    await tester.pump(const Duration(milliseconds: 16));
    final inAlpha = capAlpha();
    final inScale = scale();
    expect(inAlpha, inExclusiveRange(0.005, 0.04));
    await partial.up();
    await tester.pump();
    expect(capAlpha(), closeTo(inAlpha, 0.001));
    expect(scale(), closeTo(inScale, 0.001));
    await tester.pumpAndSettle();
    expect(capAlpha(), closeTo(0, 0.001));

    final hold = await tester.startGesture(left, pointer: 22);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 104));
    expect(scale(), inExclusiveRange(.94, .995));
    await tester.pump(const Duration(milliseconds: 120));
    expect(scale(), closeTo(.935, .006));
    expect(capAlpha(), closeTo(0.07, 0.001));
    await hold.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    final outAlpha = capAlpha();
    expect(outAlpha, inExclusiveRange(0.04, 0.07));
    final rehit = await tester.startGesture(left, pointer: 23);
    await tester.pump();
    expect(capAlpha(), closeTo(outAlpha, 0.001));
    await rehit.up();
    await tester.pumpAndSettle();
    expect(scale(), closeTo(1, 0.0001));
    expect(input.controller!.text, 'Йцййцййй');

    input.controller!.text = 'Привет. ';
    await tester.pumpAndSettle();
    await tester.tapAt(left);
    await tester.pumpAndSettle();
    expect(input.controller!.text, 'Привет. Й');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
