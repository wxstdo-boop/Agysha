import 'dart:convert';
import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/utils/date_keys.dart';
import 'package:agysha/services/ai_chat_store.dart';
import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:agysha/widgets/tilt_surface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Перегенерация на месте, двойная и одиночная очистка', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1290, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'ada_proactive_day': localDayKey(),
      'ada_track_morning': localDayKey(),
      'ada_track_evening': localDayKey(),
      'ai_rewards_done': ['daily_${localDayKey()}'],
    });
    await initPrefs();
    final dir = Directory.systemTemp.createTempSync('ada-pins');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      paths,
      (_) async => dir.path,
    );
    JsonFile.resetForTesting();
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        paths,
        null,
      );
      JsonFile.resetForTesting();
      dir.deleteSync(recursive: true);
    });
    await tester.runAsync(() async {
      JsonFile.useEncryptionKeyForTesting(List.filled(32, 7));

      await JsonFile.writeReplacing(
        AiChatStore.key,
        jsonEncode([
          {'isUser': false, 'text': '🎁 Начало', 'ts': 1, 'notice': true},
          {'isUser': true, 'text': 'Ты видишь мой экран?', 'ts': 2},
          {'isUser': false, 'text': 'Старый ответ', 'ts': 3, 'replyTo': 2},
        ]),
      );
    });
    const native = MethodChannel('com.wetcorp.agysha/typed_reply');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      native,
      (_) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        native,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            LocaleProvider(locale: const Locale("ru"), child: child!),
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

    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 80));
      }
    }

    await frames(18);
    final regen = find.byKey(const ValueKey('ada_regenerate'));
    final clear = find.byIcon(Icons.delete_sweep_outlined);
    expect(regen, findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    final gift = find.byKey(const ValueKey('ada_body_1'));
    expect(gift, findsOneWidget);
    expect(
      find.descendant(of: gift, matching: find.byType(SelectionArea)),
      findsNothing,
    );
    await tester.longPress(gift);
    await frames(5);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    for (final id in [2, 3]) {
      final body = find.byKey(ValueKey('ada_body_$id'));
      Matrix4 matrix(String key) => tester
          .widget<Transform>(
            find.descendant(of: body, matching: find.byKey(ValueKey(key))),
          )
          .transform;
      expect(find.descendant(of: body, matching: find.byType(SelectionArea)), findsNothing);
      final bubble = tester.widget<PressScale>(body);
      expect(bubble.pressOverlay, isNotNull);
      expect(bubble.smoothPressOverlay, isTrue);
      expect(bubble.overlayDuration!.inMilliseconds, greaterThanOrEqualTo(800));
      final label = find.descendant(of: body, matching: find.byWidgetPredicate(
        (w) => w is TiltLabel && w.highQualityInk,
      ));
      final atRest = tester.getRect(label);
      final paragraphSize = tester.getSize(label);
      final ink = label;
      final cached = TiltLabel.debugInk(tester.renderObject(ink));
      expect(cached, isNotNull);
      final gesture = await tester.startGesture(
        tester.getRect(body).topLeft + const Offset(14, 11),
      );
      await tester.pump();
      for (var i = 0; i < 27; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final pressed = tester.getRect(label);
      // The message now travels on the same face as its background.
      // No paragraph reflow, independent stretch or displaced selection.
      expect(tester.getSize(label), paragraphSize);
      expect(pressed.width, lessThan(atRest.width));
      expect(pressed.width, greaterThan(atRest.width * .88));
      expect(pressed, isNot(atRest));
      final pose = matrix('press_scale_transform');
      expect(pose.entry(0, 0), lessThan(.98));
      expect(pose.entry(2, 0).abs(), greaterThan(.001));
      expect(matrix('key_glass').isIdentity(), isFalse);
      expect(TiltLabel.debugInk(tester.renderObject(ink)), same(cached));
      await gesture.cancel();
      await frames(14);
      expect(matrix('press_scale_transform').isIdentity(), isTrue);
      expect(tester.getRect(label), atRest);
    }
    await tester.longPress(find.byKey(const ValueKey('ada_body_3')));
    await frames(4);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    await tester.tapAt(const Offset(15, 350));
    await frames(5);
    await tester.tap(regen);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.byKey(const ValueKey('ada_regenerating')), findsOneWidget);
    expect(
      find.descendant(of: regen, matching: find.byIcon(Icons.refresh_rounded)),
      findsOneWidget,
    );
    final typing = find.byKey(const ValueKey('ada_regenerating'));
    Rect slot(Finder child) => tester.getRect(
      find.ancestor(of: child, matching: find.byType(SizeTransition)).first,
    );
    final old = slot(find.byKey(const ValueKey('ada_body_3')));
    expect(old.height, greaterThan(0));
    expect(old.bottom, lessThanOrEqualTo(slot(typing).top + .01));
    // Чтение и запись истории идут в реальном времени. Виртуальные кадры
    // не ускоряют диск на загруженном раннере с параллельными тестами.
    final wait = Stopwatch()..start();
    while (typing.evaluate().isNotEmpty &&
        wait.elapsed < const Duration(seconds: 12)) {
      await frames(1);
    }
    expect(find.byKey(const ValueKey('ada_regenerating')), findsNothing);
    expect(find.text('Старый ответ', findRichText: true), findsNothing);
    expect(regen, findsOneWidget);
    await tester.tap(clear);
    await tester.pump(const Duration(milliseconds: 90));
    expect(AiGuideService.chatClearedAt(), 0);
    await tester.tap(clear);
    final first = find.text('🎁 Начало', findRichText: true);
    for (
      var i = 0;
      i < 100 && (first.evaluate().isEmpty || regen.evaluate().isNotEmpty);
      i++
    ) {
      await frames(1);
    }
    expect(AiGuideService.chatClearedAt(), 0);
    expect(find.text('🎁 Начало', findRichText: true), findsOneWidget);
    expect(find.text('Ты видишь мой экран?', findRichText: true), findsNothing);
    Future<List<String>> disk() async {
      // Keep pumping while encrypted reads wait for any queued writes.
      List<String>? result;
      AiChatStore.load().then((history) {
        result = history.messages.map((m) => m.text).toList();
      });
      for (var i = 0; i < 100 && result == null; i++) {
        await frames(1);
      }
      return result!;
    }

    expect(await disk(), ['🎁 Начало']);
    await tester.tap(clear);
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.byKey(const ValueKey('typing_slot')), findsNothing);
    await frames(18);
    expect(AiGuideService.chatClearedAt(), greaterThan(0));
    expect(await disk(), isEmpty);
    final cleared = AiGuideService.chatClearedAt();
    await tester.tap(clear);
    await frames(18);
    expect(AiGuideService.chatClearedAt(), cleared);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
