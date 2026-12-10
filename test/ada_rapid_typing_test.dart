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
    final keyboard = find.byType(InlineKeyboard);
    final input = tester.widget<TextField>(find.byType(TextField).last);
    final typing = tester.widget<SmoothTyping>(find.byType(SmoothTyping).last);
    expect(typing.initialOpacity, greaterThan(0.5));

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
    expect(input.controller!.text, 'йцййц');

    double scale() => tester
        .widget<Transform>(
          find.descendant(
            of: first,
            matching: find.byKey(const ValueKey('press_scale_transform')),
          ),
        )
        .transform
        .entry(0, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(scale(), lessThan(0.997), reason: 'short taps show a soft pulse');
    await tester.pumpAndSettle();
    expect(scale(), closeTo(1, 0.0001), reason: 'the pulse fully releases');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
