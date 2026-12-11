import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ada_call_overlay.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
  });

  final avatar = find.byKey(const ValueKey('ada_call_avatar_press'));
  final transform = find.descendant(
    of: avatar,
    matching: find.byKey(const ValueKey('press_scale_transform')),
  );

  Future<void> showCall(WidgetTester tester, {bool reduced = false}) async {
    final state = ValueNotifier(
      const AdaCallUiState(active: true, status: AdaCallStatus.listening),
    );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: child!,
        ),
        home: Scaffold(
          body: AdaCallOverlay(
            state: state,
            onMute: () {},
            onEnd: () {},
            onRetry: () {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  double scaleOf(WidgetTester tester) {
    final matrix = tester.widget<Transform>(transform).transform;
    // PressScale composes S * R: the X row norm recovers scale without
    // counting tilt's foreshortening. The Z axis itself is not scaled.
    final x = matrix.entry(0, 0);
    final y = matrix.entry(0, 1);
    final z = matrix.entry(0, 2);
    return math.sqrt(x * x + y * y + z * z);
  }

  testWidgets('call portrait eases in and releases without a size jump', (
    tester,
  ) async {
    await showCall(tester);
    final location = tester.getCenter(avatar) + const Offset(10, -5);
    expect(scaleOf(tester), 1);
    final gesture = await tester.startGesture(location);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 36));
    final initial = scaleOf(tester);
    expect(initial, closeTo(1, 0.004));
    expect(initial, lessThan(1));
    await tester.pump(const Duration(milliseconds: 110));
    final held = scaleOf(tester);
    expect(held, lessThan(initial));
    expect(held, greaterThan(0.965));
    await gesture.up();
    await tester.pump();
    expect(scaleOf(tester), closeTo(held, 0.0001));
    await tester.pump(const Duration(milliseconds: 70));
    expect(scaleOf(tester), inExclusiveRange(held, 1));
    await tester.pump(const Duration(milliseconds: 420));
    expect(scaleOf(tester), 1);

    final longHold = await tester.startGesture(location);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(scaleOf(tester), closeTo(0.965, 0.0001));
    await longHold.up();
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
  });

  testWidgets('call portrait respects reduced motion', (tester) async {
    await showCall(tester, reduced: true);
    final gesture = await tester.startGesture(tester.getCenter(avatar));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(scaleOf(tester), 1);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
  });
}
