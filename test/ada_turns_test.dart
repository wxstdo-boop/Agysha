import 'dart:convert';
import 'dart:async';
import 'package:agysha/services/ada_turns.dart';
import 'package:agysha/widgets/smooth_char_counter.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:io';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';

import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/ai_chat_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    final directory = await Directory.systemTemp.createTemp('ada_call_history');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    addTearDown(() async {
      await AdaTurns.pendingSync;
      messenger.setMockMethodCallHandler(channel, null);
      JsonFile.resetForTesting();
      await directory.delete(recursive: true);
    });
  });
  test('Повтор доступен только последнему ответу, подарок не ответ', () {
    final rows = <AiMessage>[
      const AiMessage(isUser: true, text: 'А', ts: 1),
      const AiMessage(isUser: false, text: 'Б', ts: 2, replyTo: 1),
      const AiMessage(isUser: false, text: '🎁 Подарок', ts: 3),
    ];
    expect(AdaTurns.latestReply(rows), 1);
    rows.add(const AiMessage(isUser: true, text: 'В', ts: 4));
    expect(AdaTurns.latestReply(rows), -1);
    rows.add(const AiMessage(isUser: false, text: 'Г', ts: 5, replyTo: 4));
    expect(AdaTurns.latestReply(rows), 4);
  });

  test(
    'Удаляется связанная пара, уведомления и предыдущий ответ остаются',
    () async {
      final rows = [
        {'ts': 1, 'isUser': true, 'text': 'Первый'},
        {'ts': 2, 'isUser': false, 'text': 'Ответ', 'replyTo': 1},
        {'ts': 3, 'isUser': true, 'text': 'Второй'},
        {'ts': 4, 'isUser': false, 'text': 'Награда', 'notice': true},
        {'ts': 5, 'isUser': false, 'text': 'Ответ', 'replyTo': 3},
        {'ts': 6, 'isUser': false, 'text': 'Отчёт', 'notice': true},
      ];
      await JsonFile.writeReplacing(AiChatStore.key, jsonEncode(rows));
      final cancelled = await AdaTurns.deleteLastTwo(pendingQuestion: 7);
      expect(cancelled.removed, isEmpty);
      expect(cancelled.messages, hasLength(rows.length));
      final saved = await AdaTurns.deleteLastTwo();
      expect(saved.removed.map((m) => m.ts), [3, 5]);
      expect((await AiChatStore.load()).messages.map((m) => m.ts), [
        1,
        2,
        4,
        6,
      ]);
      await JsonFile.writeReplacing(
        AiChatStore.key,
        jsonEncode(rows.take(3).toList()),
      );
      expect((await AdaTurns.deleteLastTwo()).messages.map((m) => m.ts), [
        1,
        2,
      ]);
    },
  );

  test('Роль исчезает только из начала текста Ады', () {
    expect(AiMessage.cleanReply(' **[ЧАТ]**: [chat]   Привет!'), 'Привет!');
    expect(
      AiMessage.cleanReply('[ЧАТ](https://example.org)'),
      '[ЧАТ](https://example.org)',
    );
    expect(AiMessage(isUser: true, text: '[ЧАТ] 1').displayText, '[ЧАТ] 1');
  });
  test(
    'Запрос живёт вне окна, замена и удаление сохраняют соседние пары',
    () async {
      final started = Completer<void>();
      final response = Completer<String>();
      final q = AiMessage(isUser: true, text: 'Первый', ts: 101);
      final request = AdaTurns.send(
        question: q,
        history: [],
        language: 'ru',
        generate: () {
          started.complete();
          return response.future;
        },
      );
      await started.future;
      expect((await AiChatStore.load()).messages.single.pending, isTrue);
      response.complete('[ЧАТ] Первый ответ');
      final a = (await request)!;
      expect(a.text, 'Первый ответ');
      expect(AdaTurns.busy, isFalse);
      final q2 = AiMessage(isUser: true, text: 'Второй', ts: 201);
      await AdaTurns.send(
        question: q2,
        history: [q, a],
        language: 'ru',
        generate: () async => 'Второй ответ',
      );
      final old = await AiChatStore.load();
      expect(old.messages.first.pending, isFalse);
      expect(AdaTurns.questionIndex(old.messages, 1), 0);
      await expectLater(
        AdaTurns.send(
          question: q,
          history: [],
          language: 'ru',
          replace: a,
          generate: () async => throw StateError('offline'),
        ),
        throwsStateError,
      );
      expect((await AiChatStore.load()).messages[1].text, a.text);
      final newAnswer = (await AdaTurns.send(
        question: q,
        history: [],
        language: 'ru',
        replace: a,
        generate: () async => 'Другой ответ',
      ))!;
      expect(newAnswer.ts, a.ts);
      expect((await AiChatStore.load()).messages.map((m) => m.text), [
        'Первый',
        'Другой ответ',
        'Второй',
        'Второй ответ',
      ]);
      await AdaTurns.deleteLastTwo();
      final after = await AiChatStore.persist(old.messages, old.snapshot);
      expect(after.messages.map((m) => m.text), ['Первый', 'Другой ответ']);
    },
  );
  test(
    'Двойное удаление считает записи независимо от автора и повторов',
    () async {
      const row = '{"isUser":false,"text":"Повтор"}';
      await JsonFile.writeReplacing(AiChatStore.key, '[$row,$row,$row]');
      final saved = await AdaTurns.deleteLastTwo();
      expect(saved.removed, hasLength(2));
      expect((await AiChatStore.load()).messages, hasLength(1));
      expect((await AdaTurns.deleteLastTwo()).removed, hasLength(1));
      expect((await AdaTurns.deleteLastTwo()).removed, isEmpty);
      expect((await AiChatStore.load()).messages, isEmpty);
    },
  );
  test('Безопасное связывание старых ответов пропускает уведомления', () {
    final rows = [
      AiMessage(isUser: true, text: 'a'),
      AiMessage(isUser: false, text: 'Отчёт', notice: true),
      AiMessage(isUser: false, text: 'b'),
      AiMessage(isUser: true, text: 'c'),
    ];
    expect(AdaTurns.replyIndex(rows, 0), 2);
    expect(AdaTurns.questionIndex(rows, 1), -1);
    expect(AdaTurns.replyIndex(rows, 3), -1);
  });
  testWidgets('Смена разряда не двигает лимит, цвет меняется постепенно', (
    tester,
  ) async {
    Widget counter(int n) => MaterialApp(
      home: Center(
        child: SmoothCharCounter(
          currentLength: n,
          maxLength: 10,
          isFocused: true,
        ),
      ),
    );
    await tester.pumpWidget(counter(9));
    final limit = find.text('/10');
    final pos = tester.getCenter(limit);
    Color color() => tester.widget<Text>(limit).style!.color!;
    final start = color();
    await tester.pumpWidget(counter(10));
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getCenter(limit), pos);
    final middle = color();
    expect(middle, isNot(start));
    await tester.pumpAndSettle();
    expect(color(), isNot(middle));
    expect(tester.getCenter(limit), pos);
  });
}
