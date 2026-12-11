import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/settings_service.dart';
import 'package:agysha/widgets/ada_avatars.dart';
import 'package:agysha/widgets/ada_call_overlay.dart';
import 'package:agysha/widgets/ada_space_backdrop.dart';
import 'package:agysha/widgets/ai_guide.dart';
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

    final startCall = find.byType(AdaCallButton);
    final overlay = find.byType(AdaCallOverlay);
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
    await tester.pump(const Duration(milliseconds: 75));
    final enteringOpacity = opacity();
    expect(enteringOpacity, inExclusiveRange(0, .5));
    expect(find.byType(AdaSpaceBackdrop), findsNWidgets(2));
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
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
