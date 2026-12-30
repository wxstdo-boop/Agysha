import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/settings_service.dart';
import 'package:agysha/widgets/ada_avatars.dart';
import 'package:agysha/widgets/ada_call_overlay.dart';
import 'package:agysha/widgets/ada_space_backdrop.dart';
import 'package:agysha/widgets/ada_tap_ripple.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:agysha/widgets/tilt_surface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('кнопка Ады → звонок → отбой без скачка в середине перехода', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'ai_guide_enabled': true});
    await initPrefs();
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final name in ['speech', 'tts']) {
      final channel = MethodChannel('com.wetcorp.agysha/$name');
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: AiGuideFloatingButton())),
      ),
    );
    SettingsService.aiGuideEnabled.value = true;
    await tester.pumpAndSettle();
    final fab = find.byType(AiGuideFloatingButton);
    final original = tester.widget<AdaAvatar>(
      find.descendant(of: fab, matching: find.byType(AdaAvatar)),
    );
    expect(original.monochrome, isTrue);
    expect(original.dimensional, isTrue);
    await tester.tap(fab);
    await tester.pumpAndSettle();
    expect(find.byType(AdaSpaceBackdrop), findsOneWidget);
    final chatPaint = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byType(AdaSpaceBackdrop),
        matching: find.byType(CustomPaint),
      ),
    );
    expect(chatPaint.isComplex, isTrue);
    final strip = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
    );
    final shortcut = find.descendant(
      of: strip,
      matching: find.byIcon(Icons.eco_rounded),
    );
    final firstChip = tester.element(shortcut);
    final labels = find.descendant(of: strip, matching: find.byType(TiltLabel));
    expect(labels, findsNWidgets(5));
    for (final element in labels.evaluate()) {
      expect(element.renderObject, paints..drawImageRect());
    }
    final toggles = find.descendant(of: strip, matching: find.byType(InkWell));
    expect(toggles, findsNWidgets(1));
    for (final ink in tester.widgetList<InkWell>(toggles)) {
      expect(ink.highlightColor!.a, closeTo(.12, .001));
      expect(ink.splashColor!.a, closeTo(.24, .001));
    }
    final scroll = tester.state<ScrollableState>(
      find.descendant(of: strip, matching: find.byType(Scrollable)),
    );
    for (final dx in [900.0, -900.0, 900.0]) {
      await tester.drag(strip, Offset(dx, 0));
      await tester.pump();
      expect(scroll.position.outOfRange, isTrue);
      await tester.pumpAndSettle();
      expect(
        scroll.position.pixels,
        dx > 0 ? 0 : scroll.position.maxScrollExtent,
      );
    }
    final x = tester.getCenter(shortcut).dx;
    await tester.drag(shortcut, const Offset(-170, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(shortcut).dx, lessThan(x - 60));
    expect(tester.element(shortcut), same(firstChip));
    expect(find.text('Создай привычку'), findsNothing);
    await tester.drag(strip, const Offset(300, 0));
    await tester.pumpAndSettle();
    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    expect(find.text('Создай привычку'), findsWidgets);

    final startCall = find.byType(AdaCallButton);
    final touchLayer = find.byType(AdaTapRipple);
    final touchElement = tester.element(touchLayer);
    expect(find.ancestor(of: startCall, matching: touchLayer), findsOneWidget);
    final handle = find.byKey(const ValueKey('ada_chat_fold_handle'));
    expect(find.ancestor(of: handle, matching: touchLayer), findsOneWidget);
    expect(
      Theme.of(tester.element(startCall)).splashFactory,
      same(Theme.of(tester.element(fab)).splashFactory),
    );
    // Ink must be on the button's round Material above the painted glass,
    // otherwise the gradients cover the highlight despite its nonzero alpha.
    for (final (label, icon, strength) in [
      ('call', find.byIcon(Icons.phone_in_talk_rounded), 0.045),
      ('send', find.byKey(const ValueKey('send_arrow')), 0.12),
    ]) {
      final ink = find.ancestor(of: icon, matching: find.byType(InkWell)).first;
      final material = find
          .ancestor(
            of: ink,
            matching: find.byWidgetPredicate(
              (w) => w is Material && w.shape is CircleBorder,
            ),
          )
          .first;
      expect(tester.widget<Material>(material).clipBehavior, Clip.antiAlias);
      expect(
        tester.widget<InkWell>(ink).highlightColor!.a,
        closeTo(strength, .001),
        reason: label,
      );
      if (label == 'send') {
        final outline = tester.widget<AnimatedContainer>(
          find.ancestor(of: material, matching: find.byType(AnimatedContainer)).first,
        ).decoration! as BoxDecoration;
        expect(outline.color, isNull);
        expect(outline.gradient, isNull);
        expect((outline.border! as Border).top.width, greaterThan(2));
        continue;
      }
      final glass = find.ancestor(
        of: material,
        matching: find.byWidgetPredicate(
          (w) =>
              (w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).gradient != null) ||
              (w is AnimatedContainer &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).gradient != null),
        ),
      );
      expect(glass, findsWidgets, reason: label);
    }
    final overlay = find.byType(AdaCallOverlay);
    // The layer is mounted and laid out offstage while the chat is idle, so
    // entering a call reuses it instead of building the overlay on the tap frame.
    final prewarmed = find.byType(AdaCallOverlay, skipOffstage: false);
    expect(prewarmed, findsOneWidget);
    final prewarmedElement = tester.element(prewarmed);
    final hangUp = find.byIcon(Icons.call_end_rounded);
    final transition = find.descendant(
      of: find.byType(AdaCallTransition),
      matching: find.byType(FadeTransition),
    );

    double opacity() =>
        tester.widget<FadeTransition>(transition.first).opacity.value;
    await tester.tap(startCall);
    await tester.pump();
    expect(opacity(), 0);
    final overlayElement = tester.element(overlay);
    expect(overlayElement, same(prewarmedElement));
    await tester.pump(const Duration(milliseconds: 75));
    final enteringOpacity = opacity();
    expect(enteringOpacity, inExclusiveRange(0, .5));
    expect(find.byType(AdaSpaceBackdrop), findsOneWidget);
    expect(find.byType(AdaCallBlackHole), findsOneWidget);
    expect(find.ancestor(of: overlay, matching: touchLayer), findsOneWidget);
    expect(tester.element(touchLayer), same(touchElement));
    final inCall = tester.widget<AdaAvatar>(
      find.descendant(of: overlay, matching: find.byType(AdaAvatar)),
    );
    expect(inCall.dimensional, isTrue);
    expect(
      inCall.variantIndex,
      -1,
    ); // The active portrait preference is reused.

    // Reverse the partially-open transition, rather than waiting until its
    // normal endpoint, and assert both the preserved content and first frame.
    await tester.tap(hangUp);
    await tester.pump();
    expect(opacity(), closeTo(enteringOpacity, .0001));
    expect(tester.element(overlay), same(overlayElement));
    expect(hangUp.hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 36));
    expect(opacity(), inExclusiveRange(0, enteringOpacity));
    await tester.pump(const Duration(milliseconds: 300));
    expect(overlay, findsNothing);
    // Back in via the real call button. The decorative hole belongs to
    // this screen and tilts on touch without ending the conversation.
    await tester.tap(startCall);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final hole = find.byKey(const ValueKey('ada_call_black_hole_press'));
    final holePaintTransform = find.descendant(
      of: hole,
      matching: find.byKey(const ValueKey('press_scale_transform')),
    );
    Matrix4 tilt() => tester.widget<Transform>(holePaintTransform).transform;
    expect(tilt().isIdentity(), isTrue);
    final holeBounds = tester.getRect(hole);
    final bite = await tester.startGesture(
      holeBounds.center +
          Offset(holeBounds.width * .26, -.12 * holeBounds.height),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 190));
    expect(tilt().entry(0, 0), lessThan(.97));
    expect(tilt().entry(3, 2), isNot(0));
    await bite.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 430));
    expect(tilt().isIdentity(), isTrue);
    expect(overlay, findsOneWidget);
    await tester.tap(hangUp);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 310));
    expect(overlay, findsNothing);

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
