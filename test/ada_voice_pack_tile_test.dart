import 'dart:async';

import 'package:agysha/widgets/ada_voice_pack_tile.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.wetcorp.agysha/tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('installs only on explicit tap and supports removal', (
    tester,
  ) async {
    var status = 'available';
    final installing = Completer<bool>();
    final actions = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'voiceAPackStatus':
          return status;
        case 'installVoiceAPack':
          expect(call.arguments, isNull);
          actions.add(call.method);
          final success = await installing.future;
          if (success) status = 'installed';
          return success;
        case 'removeVoiceAPack':
          actions.add(call.method);
          status = 'available';
          return true;
        default:
          return null;
      }
    });
    final install = find.byKey(const ValueKey('ada_voice_pack_install'));
    final remove = find.byKey(const ValueKey('ada_voice_pack_remove'));

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AdaVoicePackTile())),
    );
    await tester.pump();
    expect(actions, isEmpty);
    expect(install, findsOneWidget);
    expect(remove, findsNothing);

    await tester.tap(install);
    await tester.pump();
    expect(actions, ['installVoiceAPack']);
    expect(tester.widget<OutlinedButton>(install).onPressed, isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    installing.complete(true);
    await tester.pumpAndSettle();
    expect(remove, findsOneWidget);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(actions, ['installVoiceAPack', 'removeVoiceAPack']);
    expect(install, findsOneWidget);
  });

  testWidgets('F-Droid or old native builds do not offer installer', (
    tester,
  ) async {
    final actions = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      actions.add(call.method);
      return 'unsupported';
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AdaVoicePackTile())),
    );
    await tester.pumpAndSettle();
    expect(actions, ['voiceAPackStatus']);
    expect(find.byType(OutlinedButton), findsNothing);
  });
}
