import 'package:agysha/services/ada_turns.dart';
import 'dart:convert';
import 'dart:io';

import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/widgets/ada_chat_reveal.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/utils/date_keys.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Отправка из истории ведёт одним плавным движением к новым сообщениям',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'ada_track_evening': localDayKey(),
        'ada_track_morning': localDayKey(),
        'ada_proactive_day': localDayKey(),
        // Keep the report in the viewport regardless of today's gift length.
        'ai_rewards_done': ['daily_${localDayKey()}'],
      });
      await initPrefs();
      tester.view.physicalSize = const Size(1290, 2796);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final directory = Directory.systemTemp.createTempSync('ada_send_scroll');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      JsonFile.resetForTesting();
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        JsonFile.resetForTesting();
        directory.deleteSync(recursive: true);
      });
      await tester.runAsync(() async {
        JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
        await JsonFile.writeReplacing(
          'ai_chat_history',
          jsonEncode(
            List.generate(
              40,
              (i) => {
                'isUser': i.isEven,
                'text': 'Сообщение из истории номер $i',
                'ts': i + 1,
              },
            ),
          ),
        );
      });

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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final latest = find.text(
        'Сообщение из истории номер 39',
        findRichText: true,
      );
      for (var i = 0; i < 30 && latest.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField).last);
      await tester.pumpAndSettle();
      expect(latest, findsOneWidget);
      final list = find.byWidgetPredicate(
        (w) => w is ListView && w.reverse && w.controller != null,
      );
      final scroll = tester.widget<ListView>(list).controller!;
      expect(scroll.position.maxScrollExtent, greaterThan(900));
      scroll.jumpTo(860);
      await tester.pump();
      // A fling must finish before the reverse list collapses the last turn.
      final clear = find.byIcon(Icons.delete_sweep_outlined);
      await tester.tap(clear);
      await tester.pump(const Duration(milliseconds: 85));
      await tester.tap(clear);
      final slide = scroll.animateTo(
        1160,
        duration: const Duration(milliseconds: 2700),
        curve: Curves.linear,
      );
      await tester.pump();
      for (var frame = 0; frame < 60; frame++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 40));
        expect(scroll.offset, closeTo(860 + (frame + 1) * 300 / 67.5, 1));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 16));
      await slide;
      final rows = find.byWidgetPredicate(
        (w) =>
            w is RichText &&
            w.text.toPlainText().startsWith('Сообщение из истории'),
      );
      final anchor = rows.at(rows.evaluate().length ~/ 2);
      final label = tester.widget<RichText>(anchor).text.toPlainText();
      final y = tester.getTopLeft(anchor).dy;
      await tester.pump();
      for (var frame = 0; frame < 60; frame++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 36));
      }
      expect(
        tester.getTopLeft(find.text(label, findRichText: true)).dy,
        closeTo(y, 1),
      );
      // At the oldest message the viewport must not shift on any frame
      // while the two newest rows are removed.
      for (var i = 0; i < 4; i++) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pump();
      }
      final first = find.text('Сообщение из истории номер 0', findRichText: true);
      final top = tester.getTopLeft(first).dy;
      await tester.tap(clear);
      await tester.pump(const Duration(milliseconds: 85));
      await tester.tap(clear);
      for (var i = 0; i < 32; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 36));
        expect(tester.getTopLeft(first).dy, closeTo(top, 1));
      }
      scroll.jumpTo(0);
      await tester.pump();
      expect(latest, findsNothing);
      scroll.jumpTo(860);
      await tester.pump();
      // Разбор, пришедший во время чтения, не должен менять позицию.
      const report = 'Вечерний разбор за сегодня';
      Future<void> deliverReport() async {
        final raw = await JsonFile.read('ai_chat_history');
        final history = jsonDecode(raw!) as List;
        history.add({'isUser': false, 'text': report, 'ts': 41});
        await JsonFile.writeReplacing('ai_chat_history', jsonEncode(history));
        AiGuideService.adaReportTick.value++;
      }

      var delivered = false;
      deliverReport().then((_) => delivered = true);
      // Real disk I/O on shared CI runners may take longer than 750 ms.
      for (var i = 0; i < 240 && !delivered; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(delivered, isTrue);
      await tester.pump(const Duration(milliseconds: 600));
      expect(scroll.offset, closeTo(860, 1));
      scroll.jumpTo(0);
      final row = find.text(report, findRichText: true);
      for (var i = 0; i < 30 && row.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      final reveal = find.ancestor(
        of: row,
        matching: find.byType(AdaChatReveal),
      );
      expect(reveal, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 220));
      final partialHeight = tester.getSize(reveal).height;
      await tester.pump(adaChatTurnDuration);
      expect(partialHeight, inExclusiveRange(0, tester.getSize(reveal).height));
      scroll.jumpTo(860);
      await tester.pump();
      final input = tester.widget<TextField>(find.byType(TextField).last);
      const question = 'Ты видишь мой экран?';
      input.controller!.text = question;
      await tester.pump();
      final start = scroll.offset;
      await tester.tap(find.byKey(const ValueKey('send_arrow')));
      await tester.pump();
      expect(scroll.offset, closeTo(start, 1));
      expect(
        tester
            .widget<InlineKeyboardShelf>(find.byType(InlineKeyboardShelf))
            .open,
        isTrue,
      );
      final positions = <double>[scroll.offset];
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 45));
        positions.add(scroll.offset);
      }
      expect(
        positions.where((x) => x > 10 && x < start - 10).length,
        greaterThan(3),
      );
      for (var i = 1; i < positions.length; i++) {
        expect(positions[i], lessThanOrEqualTo(positions[i - 1] + 1));
        expect(positions[i - 1] - positions[i], lessThan(start / 2));
      }
      expect(scroll.offset, closeTo(0, 1));
      // Await a complete layout after the scroll future; its last frame can
      // complete before the new row and keyboard enter that frame's tree.
      await tester.pump();
      expect(find.text(question, findRichText: true), findsOneWidget);
      expect(
        tester
            .widget<InlineKeyboardShelf>(find.byType(InlineKeyboardShelf))
            .open,
        isFalse,
      );
      // Once the keyboard and new bubble enter the tree, the anchored
      // bottom must stay put through the whole follow-up animation.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(scroll.offset, closeTo(0, 1));
      }
      // Let the real file I/O finish before disposing the fake clock.
      for (var i = 0; i < 80 && (i < 10 || AdaTurns.busy); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 400));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    },
  );
}
