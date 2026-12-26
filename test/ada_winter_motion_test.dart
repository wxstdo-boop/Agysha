import 'dart:convert';
import 'dart:io';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/utils/date_keys.dart';
import 'package:agysha/widgets/ada_thread.dart';
import 'package:agysha/widgets/ada_winter.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Три огонька замыкают цикл без скачка координат', (tester) async {
    final clock = AnimationController(vsync: tester);
    addTearDown(clock.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(child: AdaTypingThread(animation: clock)),
      ),
    );
    final layer = find.descendant(
      of: find.byType(AdaTypingThread),
      matching: find.byType(CustomPaint),
    );
    final painter = tester.widget<CustomPaint>(layer).painter!;
    List<Offset> centers(double t) {
      clock.value = t;
      final canvas = TestRecordingCanvas();
      painter.paint(canvas, tester.getSize(layer));
      return [
        for (final call in canvas.invocations)
          if (call.invocation.memberName == #drawCircle)
            call.invocation.positionalArguments.first as Offset,
      ];
    }

    final start = centers(0);
    final end = centers(1);
    expect(start.toSet(), hasLength(3));
    expect(centers(.125), isNot(start));
    for (var i = 0; i < start.length; i++) {
      expect((start[i] - end[i]).distance, lessThan(.001));
    }
  });

  testWidgets('Закрепы листаются в одной строке и не сдвигают ленту', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ada_proactive_day': localDayKey(),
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
        'ai_pinned_messages',
        jsonEncode([
          for (var i = 1; i <= 10; i++)
            {'isUser': false, 'text': 'Закреп $i', 'ts': i},
        ]),
      );
    });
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
    await tester.pumpAndSettle();
    for (var i = 0; i < 40 && find.text('Закреп 10').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(find.text('Модель AloeShat 2.1?'), findsOneWidget);
    expect(find.byType(AdaRoadmapIcon), findsOneWidget);
    expect(find.text('Закреп 10'), findsOneWidget);
    expect(find.text('Закреп 1'), findsNothing);
    final list = find.byWidgetPredicate((w) => w is ListView && w.reverse);
    final top = tester.getTopLeft(list).dy;
    final left = tester.getTopLeft(find.text('Закреп 10')).dx;
    await tester.tap(find.text('Закреп 10'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    expect(tester.getTopLeft(find.text('Закреп 1')).dx, closeTo(left, .01));
    expect(tester.getTopLeft(find.text('Закреп 10')).dx, closeTo(left, .01));
    await tester.pumpAndSettle();
    expect(find.text('Закреп 1'), findsOneWidget);
    expect(tester.getTopLeft(list).dy, top);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
