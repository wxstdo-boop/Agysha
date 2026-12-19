import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/task.dart';
import 'package:agysha/screens/tasks_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/task_service.dart';

/// Содержимое раздела задач меняется тем же фейдом, что в привычках:
/// список ↔ пустое состояние не прыгают кадром.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 4));
    tmpDir = await Directory.systemTemp.createTemp('agysha_section_fade');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tmpDir.path,
        );
    final svc = TaskService();
    await svc.load();
    for (final task in svc.tasks.toList()) {
      await svc.remove(task.id);
    }
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('список задач и пустое состояние перетекают фейдом', (
    tester,
  ) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: const TasksScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();

    final empty = find.byKey(const ValueKey('tasks_empty'));
    expect(empty, findsOneWidget);

    // Мутация сервиса уведомляет слушателей СИНХРОННО, до записи файла:
    // этого достаточно, чтобы поймать кадр перехода. Ждать запись внутри
    // fake-async не нужно — она завершится уже после проверок.
    unawaited(
      TaskService().add(Task(id: 'fade-task', title: 'Проверить фейд')),
    );
    await tester.pump();
    // Первый кадр перехода: новый список уже в дереве, уходящее пустое
    // состояние ещё живо — значит это именно кросс-фейд, а не подмена.
    expect(find.byKey(const ValueKey('tasks_list')), findsOneWidget);
    expect(empty, findsOneWidget);

    await tester.pump(const Duration(milliseconds: 240));
    final listFade = tester
        .widgetList<FadeTransition>(
          find.ancestor(
            of: find.byKey(const ValueKey('tasks_list')),
            matching: find.byType(FadeTransition),
          ),
        )
        .first;
    final emptyFade = tester
        .widgetList<FadeTransition>(
          find.ancestor(of: empty, matching: find.byType(FadeTransition)),
        )
        .first;
    expect(listFade.opacity.value, closeTo(.5, .04));
    expect(emptyFade.opacity.value, closeTo(.5, .04));
    expect(
      tester
          .widgetList<IgnorePointer>(
            find.ancestor(of: empty, matching: find.byType(IgnorePointer)),
          )
          .any((stage) => stage.ignoring),
      isTrue,
      reason: 'fading CTA must not handle taps after the item was added',
    );

    await tester.pump(const Duration(milliseconds: 260));
    expect(find.byKey(const ValueKey('tasks_list')), findsOneWidget);
    expect(empty, findsNothing);

    unawaited(TaskService().remove('fade-task'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    final returnFade = tester.widget<FadeTransition>(
      find.ancestor(of: empty, matching: find.byType(FadeTransition)).first,
    );
    expect(returnFade.opacity.value, closeTo(.5, .04));
    await tester.pump(const Duration(milliseconds: 260));
    expect(empty, findsOneWidget);
    expect(find.byKey(const ValueKey('tasks_list')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
