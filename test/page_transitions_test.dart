import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/utils/page_transitions.dart';

/// Блокировка и разблокировка обязаны выглядеть ОДНИМ движением.
///
/// Раньше «в блок» шёл [slideUpRoute] (экран выезжал снизу), а «из блока» —
/// [fadeRoute] с другой длительностью. Человек видел два разных жеста, и
/// разблокировка читалась рывком. Теперь обе стороны — симметричная проявка
/// [lockRoute]: время вперёд равно времени назад.
void main() {
  testWidgets('Android back preview follows either edge, cancels and commits', (
    tester,
  ) async {
    const key = ValueKey('preview');
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('start'))),
    );
    Navigator.of(
      tester.element(find.text('start')),
    ).push(profileRoute<void>(const Scaffold(key: key, body: Text('preview'))));
    await tester.pumpAndSettle();
    final page = find.byKey(key);
    final original = tester.getRect(page);
    Future<void> gesture(String name, int edge, double progress) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/backgesture',
        const StandardMethodCodec().encodeMethodCall(
          MethodCall(name, {
            'touchOffset': [5.0, 300.0],
            'progress': progress,
            'swipeEdge': edge,
          }),
        ),
        (_) {},
      );
      await tester.pump();
    }

    for (final edge in [0, 1]) {
      await gesture('startBackGesture', edge, 0);
      await gesture('updateBackGestureProgress', edge, .65);
      final moved = tester.getRect(page);
      expect(moved.width, lessThan(original.width));
      expect((moved.center.dx - original.center.dx).sign, edge == 0 ? 1 : -1);
      await gesture('cancelBackGesture', edge, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.getRect(page).width,
        inExclusiveRange(moved.width, original.width),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(page), original);
    }
    await gesture('startBackGesture', 1, 0);
    await gesture('updateBackGestureProgress', 1, .6);
    await gesture('commitBackGesture', 1, 1);
    await tester.pumpAndSettle();
    expect(find.text('start'), findsOneWidget);
    expect(page, findsNothing);
  });

  PageRouteBuilder<void> build() =>
      lockRoute<void>(const SizedBox.shrink()) as PageRouteBuilder<void>;

  test('lockRoute симметричен: вход и выход одной длительности', () {
    final route = build();
    expect(
      route.transitionDuration,
      route.reverseTransitionDuration,
      reason: 'разные длительности дают рывок на разблокировке',
    );
    expect(route.transitionDuration, lockRouteReverseDuration);
  });

  testWidgets('slideUpRoute: слайд и проявка без масштаба всего экрана', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Material(child: Text('home'))),
    );
    // transitionsBuilder читает только animation/child — контекст нужен
    // формально, поэтому берём живой element.
    final context = tester.element(find.text('home'));
    final route =
        slideUpRoute<void>(const SizedBox.shrink()) as PageRouteBuilder<void>;
    final built = route.transitionsBuilder(
      context,
      const AlwaysStoppedAnimation<double>(0.5),
      const AlwaysStoppedAnimation<double>(0),
      const SizedBox.shrink(),
    );

    bool hasScale(Widget? w) => switch (w) {
      ScaleTransition() => true,
      SlideTransition(:final child) => hasScale(child),
      FadeTransition(:final child) => hasScale(child),
      _ => false,
    };

    expect(built, isA<SlideTransition>());
    expect(
      hasScale(built),
      isFalse,
      reason:
          'масштаб всего экрана на длинных формах перефильтровывает слой '
          'каждый кадр — вход читается подтормаживанием',
    );
  });

  testWidgets('lockRoute проявляет страницу от прозрачной к плотной', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const Material(child: Text('home')),
      ),
    );

    navigator.currentState!.push(lockRoute<void>(const Text('PIN')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final startOpacity = tester
        .widgetList<FadeTransition>(find.byType(FadeTransition))
        .map((f) => f.opacity.value)
        .reduce((a, b) => a < b ? a : b);
    expect(
      startOpacity,
      lessThan(0.4),
      reason: 'в начале экран почти прозрачен',
    );

    await tester.pumpAndSettle();
    final endOpacity = tester
        .widgetList<FadeTransition>(find.byType(FadeTransition))
        .map((f) => f.opacity.value)
        .reduce((a, b) => a > b ? a : b);
    expect(endOpacity, closeTo(1, 0.01), reason: 'в конце экран плотный');
  });
}
