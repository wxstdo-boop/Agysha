import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'два пальца быстро печатают в чате Ады без потери букв и отдачи',
    (tester) async {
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
      Finder key(String glyph) =>
          find.descendant(of: keyboard, matching: find.text(glyph)).first;
      final editor = tester.widget<TextField>(find.byType(TextField).last);
      final pressedKey = find
          .ancestor(of: key('й'), matching: find.byType(PressScale))
          .first;
      final transform = find
          .descendant(
            of: pressedKey,
            matching: find.byKey(const ValueKey('press_scale_transform')),
          )
          .first;
      double scale() =>
          tester.widget<Transform>(transform).transform.entry(0, 0);
      final glass = find.descendant(
        of: pressedKey,
        matching: find.byKey(const ValueKey('key_glass')),
      );
      Matrix4 surface() => tester.widget<Transform>(glass).transform;
      expect(find.descendant(of: glass, matching: key('й')), findsNothing);
      final q = tester.getCenter(key('й'));
      final w = tester.getCenter(key('ц'));
      final seam = (q + w) / 2;

      final first = await tester.startGesture(seam - const Offset(1, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 95));
      expect(scale(), inExclusiveRange(.94, .995));
      expect(surface().entry(0, 0), inExclusiveRange(1.001, 1.14));
      expect(surface().entry(1, 1), lessThan(1));
      final same = await tester.startGesture(seam - const Offset(2, 0));
      final adjacent = await tester.startGesture(seam + const Offset(1, 0));
      await first.up();
      await adjacent.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 105));
      expect(
        scale(),
        lessThan(0.94),
        reason: 'другой палец ещё держит клавишу',
      );
      expect(editor.controller!.text, 'Ййц');
      await same.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(scale(), inExclusiveRange(.94, 1));
      await tester.pump(const Duration(milliseconds: 260));
      expect(scale(), closeTo(1, 0.001));
      expect(surface().isIdentity(), isTrue);

      for (var i = 0; i < 6; i++) {
        final left = await tester.startGesture(seam - const Offset(1, 0));
        final right = await tester.startGesture(seam + const Offset(1, 0));
        await right.up();
        await left.up();
      }
      await tester.pumpAndSettle();
      expect(editor.controller!.text, 'Ййцйцйцйцйцйцйц');
      expect(editor.controller!.selection.extentOffset, 15);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets('возврат продолжает повтор, пока второй палец держит клавишу', (
    tester,
  ) async {
    var deletes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: InlineKeyboard(
                onChar: (_) {},
                onBackspace: () => deletes++,
                onSpace: () {},
              ),
            ),
          ),
        ),
      ),
    );
    final key = tester.getCenter(find.byIcon(Icons.backspace_outlined));
    final first = await tester.startGesture(key);
    await tester.pump(const Duration(milliseconds: 220));
    final second = await tester.startGesture(key + const Offset(2, 0));
    await first.up();
    expect(deletes, 2);
    await tester.pump(const Duration(milliseconds: 245));
    expect(deletes, greaterThan(2));
    await second.cancel();
    final stopped = deletes;
    await tester.pump(const Duration(milliseconds: 500));
    expect(deletes, stopped);
  });
}
