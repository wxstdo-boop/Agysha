import 'package:flutter/services.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ada_call_overlay.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('звонок закрывает меню вставки, не стирая черновик', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    final messenger = tester.binding.defaultBinaryMessenger;
    const tts = MethodChannel('com.wetcorp.agysha/tts');
    messenger.setMockMethodCallHandler(
      tts,
      (call) async => call.method == 'callToneReady' ? true : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(tts, null));

    tester.view.physicalSize = const Size(1290, 2796);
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
    final input = find.byType(EditableText).last;
    final editor = tester.state<EditableTextState>(input);
    final controller = editor.widget.controller;
    controller.value = const TextEditingValue(
      text: 'Неотправленный черновик',
      selection: TextSelection.collapsed(offset: 3),
    );
    await tester.pump();
    await tester.longPress(find.byType(TextField).last);
    await tester.pumpAndSettle();
    final toolbar = find.byType(AdaptiveTextSelectionToolbar);
    expect(toolbar, findsOneWidget);
    expect(
      tester
          .widget<AdaptiveTextSelectionToolbar>(toolbar)
          .buttonItems!
          .map((item) => item.type),
      contains(ContextMenuButtonType.paste),
    );

    await tester.tap(find.byType(AdaCallButton));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byIcon(Icons.call_end_rounded), findsOneWidget);
    expect(toolbar, findsNothing);
    expect(controller.text, 'Неотправленный черновик');

    await tester.tap(find.byIcon(Icons.call_end_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(toolbar, findsNothing);
    expect(controller.text, 'Неотправленный черновик');
    await tester.longPress(find.byType(TextField).last);
    await tester.pumpAndSettle();
    expect(toolbar, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
