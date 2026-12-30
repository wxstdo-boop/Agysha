import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/screens/add_alarm_screen.dart';
import 'package:agysha/screens/add_habit_screen.dart';
import 'package:agysha/screens/add_reality_check_screen.dart';
import 'package:agysha/screens/add_task_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/stagger_in.dart';
import 'package:agysha/widgets/tilt_surface.dart';

/// Окна добавления открываются как привычка: содержимое уже на месте вместе
/// с окном, без каскада «выпрыгивающих» карточек.
void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => '/tmp',
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
  });

  final forms = <String, Widget>{
    'привычка': const AddHabitScreen(),
    'задача': const AddTaskScreen(),
    'проверка': const AddRealityCheckScreen(),
    'будильник': const AddAlarmScreen(),
  };

  for (final entry in forms.entries) {
    testWidgets('${entry.key}: содержимое появляется вместе с окном', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(theme: ThemeData(useMaterial3: true), home: entry.value),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(StaggerIn), findsNothing);
      final field = find.byType(TextField).first;
      expect(field, findsOneWidget, reason: 'поле ввода должно быть на месте');
      if (entry.value is AddTaskScreen || entry.value is AddHabitScreen) {
        final title = tester.widget<TextField>(field).decoration!.label;
        expect(title, isA<TiltLabel>());
        final label = find.byWidget(title!);
        final ink = TiltLabel.debugInk(tester.renderObject(label));
        expect(ink, isNotNull);
        await tester.pump(const Duration(milliseconds: 16));
        expect(TiltLabel.debugInk(tester.renderObject(label)), same(ink));
      }
      if (entry.value is AddAlarmScreen) {
        final frame = find.byKey(const ValueKey('alarm_label_frame'));
        final controller = tester.widget<TextField>(field).controller!;
        double height() => tester.getSize(frame).height;
        final compact = height();
        controller.text = 'Одна строка\nВторая строка';
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 245));
        final middle = height();
        await tester.pump(const Duration(milliseconds: 300));
        final expanded = height();
        expect(middle, inExclusiveRange(compact, expanded));
        controller.clear();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 245));
        expect(height(), inExclusiveRange(compact, expanded));
        await tester.pump(const Duration(milliseconds: 300));
        expect(height(), closeTo(compact, .1));
      }
      final fades = find.ancestor(
        of: field,
        matching: find.byType(FadeTransition),
      );
      for (final fade in tester.widgetList<FadeTransition>(fades)) {
        expect(
          fade.opacity.value,
          greaterThan(0.999),
          reason: 'поле не должно проявляться отдельным каскадом',
        );
      }
    });
  }
}
