import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/new_year_event_service.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/new_year_event_banner.dart';
import 'package:agysha/widgets/press_scale.dart';

/// Системная кнопка «назад» и свайп-жест должны уходить тем же мягким
/// выходом, что и крестик. Раньше роут снимался сразу, и окно ивента
/// исчезало кадром — без fade/scale. Второе требование — закрытие
/// идемпотентно: повторный «назад», пока карточка гаснет, не зовёт onClose
/// второй раз.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_ny_close');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? tmpDir.path
              : null,
        );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    JsonFile.resetForTesting();
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('финальная шапка: один значок, без повторного счётчика', (
    tester,
  ) async {
    Future<void> showAt(int hats) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await NewYearEventService().reset();
        await NewYearEventService().fillTo(hats);
        await tester.pumpWidget(
          const MaterialApp(
            home: LocaleProvider(
              locale: Locale('ru'),
              child: Scaffold(body: NewYearEventBanner()),
            ),
          ),
        );
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        final badge = find.byIcon(Icons.celebration_rounded);
        while (badge.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump(const Duration(milliseconds: 16));
        }
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle(const Duration(milliseconds: 160));
    }

    final victory = find.byIcon(Icons.celebration_rounded);
    final wish = find.text('С Новым годом!');
    await showAt(11);
    expect(victory, findsOneWidget);
    expect(wish, findsNothing);
    expect(
      tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(of: victory, matching: find.byType(AnimatedOpacity))
                .first,
          )
          .opacity,
      0,
    );

    await showAt(12);
    expect(victory, findsOneWidget);
    expect(wish, findsOneWidget);
    expect(find.textContaining('Все 12 шапок собраны'), findsNothing);
    expect(
      tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(of: victory, matching: find.byType(AnimatedOpacity))
                .first,
          )
          .opacity,
      1,
    );
    final label = find.text('Получено');
    final surface = find.ancestor(of: label, matching: find.byType(PressScale));
    final press = tester.widget<PressScale>(surface);
    expect(press.pressedScale, .955);
    expect(press.curve, Curves.easeInOut);
    expect(press.releaseCurve ?? press.curve, Curves.easeInOut);
    final localTransforms = find.descendant(
      of: surface,
      matching: find.ancestor(
        of: label,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is AnimatedScale ||
              widget is FittedBox ||
              widget is SlideTransition,
        ),
      ),
    );
    expect(localTransforms, findsNothing);
    final matrix = find.ancestor(
      of: label,
      matching: find.byKey(const ValueKey('press_scale_transform')),
    );
    Transform pose() => tester.widget<Transform>(matrix);
    final finger = await tester.startGesture(tester.getCenter(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(pose().filterQuality, isNull);
    expect(pose().transform.entry(0, 2).abs(), greaterThan(.001));
    final halfway = pose().transform.entry(0, 0);
    expect(halfway, inExclusiveRange(.955, 1));
    await tester.pump(const Duration(milliseconds: 120));
    expect(pose().transform.entry(0, 0), lessThan(halfway));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(pose().transform.isIdentity(), isTrue);
    expect(pose().filterQuality, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('системный «назад» уходит мягким выходом, а не кадром', (
    tester,
  ) async {
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NewYearEventBanner(onClose: () => closed++)),
      ),
    );
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(closed, 0, reason: '«назад» не должен закрывать окно одним кадром');

    await tester.pump(const Duration(milliseconds: 600));
    expect(closed, 1, reason: 'после мягкого выхода окно обязано закрыться');
  });

  testWidgets('повторный «назад» не зовёт onClose второй раз', (tester) async {
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NewYearEventBanner(onClose: () => closed++)),
      ),
    );
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 40));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 600));

    expect(
      closed,
      1,
      reason: 'двойное закрытие не должно звать onClose дважды',
    );
    expect(tester.takeException(), isNull);
  });
}
