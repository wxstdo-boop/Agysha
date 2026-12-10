import 'dart:convert';
import 'dart:io';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:agysha/services/ada_call_history.dart';
import 'package:agysha/services/ai_guide_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('voice history is hidden at 24 hours and cleaned at local midnight', () {
    final row = AiMessage(
      isUser: true,
      text: 'call only',
      ts: DateTime(2026, 12, 9, 15, 20).millisecondsSinceEpoch,
    );
    expect(AdaCallHistory.visible(row, DateTime(2026, 12, 10, 15, 19)), isTrue);
    expect(
      AdaCallHistory.visible(row, DateTime(2026, 12, 10, 15, 20)),
      isFalse,
    );
    expect(
      AdaCallHistory.retainOnDisk(row, DateTime(2026, 12, 10, 23, 59)),
      isTrue,
    );
    expect(AdaCallHistory.retainOnDisk(row, DateTime(2026, 12, 11)), isFalse);
  });

  test('a voice row expiring at midnight is removed that same midnight', () {
    final row = AiMessage(
      isUser: true,
      text: 'midnight',
      ts: DateTime(2026, 12, 9).millisecondsSinceEpoch,
    );
    expect(
      AdaCallHistory.retainOnDisk(row, DateTime(2026, 12, 9, 23, 59)),
      isTrue,
    );
    expect(AdaCallHistory.retainOnDisk(row, DateTime(2026, 12, 10)), isFalse);
  });

  test(
    'encrypted voice transcript stays separate from durable typed chat',
    () async {
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
      final directory = await Directory.systemTemp.createTemp(
        'ada_call_history',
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
      const typed = '[{"isUser":true,"text":"typed persists"}]';
      await JsonFile.writeReplacing('ai_chat_history', typed);
      final ts = DateTime.now().millisecondsSinceEpoch;
      final rows = [
        AiMessage(isUser: true, text: 'spoken one', ts: ts),
        AiMessage(isUser: false, text: 'spoken two', ts: ts + 1),
      ];
      await Future.wait(rows.map(AdaCallHistory.append));
      const key = 'ada_call_ephemeral_history';
      final stored = jsonDecode((await JsonFile.read(key))!) as List<dynamic>;
      expect(stored.map((row) => row['text']), ['spoken one', 'spoken two']);
      final sealed = File('${directory.path}/$key.json');
      expect(await sealed.readAsString(), isNot(contains('spoken')));
      expect(await JsonFile.read('ai_chat_history'), typed);
      await AdaCallHistory.clear();
      expect(await JsonFile.read(key), '[]');
      expect(await JsonFile.read('ai_chat_history'), typed);
    },
  );
}
