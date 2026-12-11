import 'dart:convert';
import 'dart:io';

import 'package:agysha/services/ada_call_history.dart';
import 'package:agysha/services/ai_chat_store.dart';
import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/settings_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'interactive sends share recent turns without promoting voice rows',
    () async {
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
      AiGuideService.clearCooldownsForTest();
      final directory = await Directory.systemTemp.createTemp(
        'ada_shared_turns',
      );
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      JsonFile.resetForTesting();
      JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        JsonFile.resetForTesting();
        await directory.delete(recursive: true);
      });
      await SettingsService.saveAiKey('test-fixture-only');
      expect(await SettingsService.loadAiKey(), 'test-fixture-only');

      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(hours: 25));
      final ordinary = AiMessage(
        isUser: true,
        text: 'Сохрани ту идею из переписки.',
        ts: yesterday.millisecondsSinceEpoch,
      );
      final recent = AiMessage(
        isUser: true,
        text: 'Маршрут к озеру.',
        ts: now.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch,
      );
      final reply = AiMessage(
        isUser: false,
        text: 'Помню короткую тропу.',
        ts: recent.ts! + 1,
      );
      final current = AiMessage(
        isUser: true,
        text: 'Сколько займёт прогулка?',
        ts: now.millisecondsSinceEpoch,
      );
      final summary = AiMessage(
        isUser: false,
        text: 'Карточка звонка',
        ts: recent.ts! + 2,
        callSeconds: 30,
      );
      final expired = AiMessage(
        isUser: true,
        text: 'Содержимое старого звонка',
        ts: yesterday.millisecondsSinceEpoch,
      );
      final typedRaw = jsonEncode([ordinary.toJson(), summary.toJson()]);
      await JsonFile.writeReplacing(AiChatStore.key, typedRaw);
      await JsonFile.writeReplacing(
        'ada_call_ephemeral_history',
        jsonEncode([expired.toJson(), recent.toJson(), reply.toJson()]),
      );
      final sent = <List<Map<String, dynamic>>>[];
      MockClient client() => MockClient((req) async {
        expect(req.url.host, 'apihub.agnes-ai.com');
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        sent.add((body['messages'] as List).cast<Map<String, dynamic>>());
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': 'Можно выбрать короткую тропу к озеру.',
                  },
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      await http.runWithClient(() async {
        final result = await AiGuideService.send(
          userText: 'Что мы обсуждали?',
          history: [ordinary, summary],
          languageCode: 'ru',
          shareConversation: true,
        );
        expect(
          result,
          'Можно выбрать короткую тропу к озеру.',
          reason:
              'Captured requests: ${sent.length}; route: ${AiGuideService.providerTrace.value}',
        );
        expect(sent.single.skip(1).map((m) => m['content']), [
          ordinary.text,
          '[Ранее в звонке] ${recent.text}',
          '[Ранее в звонке] ${reply.text}',
          'Что мы обсуждали?',
        ]);

        // A call can see text history and previous calls; do not re-send the
        // current caller utterance as both history and the current user turn.
        await AdaCallHistory.append(current);
        await AiGuideService.send(
          userText: current.text,
          history: [recent, reply],
          languageCode: 'ru',
          shareConversation: true,
          spokenReply: true,
          beforeCallTurn: current.ts!,
        );
        expect(sent[1].skip(1).map((m) => m['content']), [
          ordinary.text,
          '[Ранее в звонке] ${recent.text}',
          '[Ранее в звонке] ${reply.text}',
          current.text,
        ]);

        await AiGuideService.send(
          userText: 'Подскажи маршрут.',
          history: const [],
          languageCode: 'ru',
        );
        expect(sent[2].skip(1).map((m) => m['content']), ['Подскажи маршрут.']);
        expect(await JsonFile.read(AiChatStore.key), typedRaw);

        await AdaCallHistory.clear();
        await AiGuideService.send(
          userText: 'Что осталось в нашей истории?',
          history: [ordinary, summary],
          languageCode: 'ru',
          shareConversation: true,
        );
        expect(sent[3].skip(1).map((m) => m['content']), [
          ordinary.text,
          'Что осталось в нашей истории?',
        ]);
        expect(await JsonFile.read(AiChatStore.key), typedRaw);
      }, client);
    },
  );
}
