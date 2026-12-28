import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/wake_task.dart';
import 'package:agysha/screens/wake_task_screen.dart';
import 'package:agysha/widgets/press_scale.dart';

/// Регресс: кнопки окна пробуждения должны отдавать нажатие «вдавливанием»
/// (PressScale), как остальные кнопки приложения. Раньше отдачи не было —
/// палец нажимал на кнопку, а та не двигалась ни на пиксель.
void main() {
  Widget host(Widget child) => LocaleProvider(
    locale: const Locale('ru'),
    child: MaterialApp(home: Scaffold(body: child)),
  );

  testWidgets('alarm preview honours vibration and stops when closed', (
    tester,
  ) async {
    const channel = MethodChannel('com.wetcorp.agysha/haptics');
    final messenger = tester.binding.defaultBinaryMessenger;
    var pulses = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'alarmPreview') pulses++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final on in [false, true]) {
      await tester.pumpWidget(
        host(WakeTaskScreen(taskType: WakeUpTask.none, vibrate: on)),
      );
      await tester.pump(const Duration(milliseconds: 1300));
      expect(pulses, on ? 2 : 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      expect(pulses, on ? 2 : 0);
    }
  });

  /// Масштаб по X. `getMaxScaleOnAxis()` не годится: у `Transform.scale` ось Z
  /// остаётся единичной, и максимум всегда равен 1.0.
  ///
  /// `PressScale` держит `Transform` в дереве всегда (стабильная структура
  /// не рвёт распознаватели жестов). Слоёв теперь два — внешний наклон и
  /// внутреннее вдавливание, — и порядок между ними не гарантирован,
  /// поэтому берём САМЫЙ сжатый по X: в покое он единичный, под пальцем
  /// именно он и уменьшается.
  double scaleOf(WidgetTester tester, Finder pressScale) {
    final transforms = find.descendant(
      of: pressScale,
      matching: find.bySubtype<Transform>(),
    );
    final values = transforms
        .evaluate()
        .map((e) => (e.widget as Transform).transform.entry(0, 0))
        .toList();
    if (values.isEmpty) return 1.0;
    return values.reduce((a, b) => a < b ? a : b);
  }

  /// Максимальная непрозрачность заливки среди слоёв PressScale: подложка
  /// отдачи набегает под пальцем.
  double tintAlphaOf(WidgetTester tester, Finder pressScale) {
    var max = 0.0;
    for (final element
        in find
            .descendant(of: pressScale, matching: find.byType(DecoratedBox))
            .evaluate()) {
      final decoration = (element.widget as DecoratedBox).decoration;
      if (decoration is BoxDecoration && decoration.color != null) {
        final alpha = decoration.color!.a;
        if (alpha > max) max = alpha;
      }
    }
    return max;
  }

  testWidgets(
    'кнопка «Отключить» окна пробуждения подсвечивается и вдавливается',
    (tester) async {
      await tester.pumpWidget(
        host(const WakeTaskScreen(taskType: WakeUpTask.none, isTest: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Кнопка окна пробуждения — красная таблетка (как таблетки разделов):
      // её видно по тексту, а отдачу даёт PressScale вокруг неё.
      final label = find.text('Отключить будильник');
      expect(label, findsWidgets);
      final pressScale = find
          .ancestor(of: label.first, matching: find.byType(PressScale))
          .first;
      expect(
        pressScale,
        findsOneWidget,
        reason: 'кнопка окна пробуждения должна быть обёрнута в PressScale',
      );

      expect(scaleOf(tester, pressScale), closeTo(1.0, 0.001));
      final restTint = tintAlphaOf(tester, pressScale);

      final gesture = await tester.startGesture(tester.getCenter(pressScale));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        scaleOf(tester, pressScale),
        lessThan(0.999),
        reason: 'кнопка уменьшается под пальцем',
      );
      expect(
        tintAlphaOf(tester, pressScale),
        greaterThan(restTint + 0.02),
        reason: 'под пальцем набегает подложка отдачи',
      );

      await gesture.up();
      await tester.pump();
      // Отдача после отпускания — 760 мс (красная подложка растворяется
      // следом), поэтому ждём дольше, чем прежние 400.
      await tester.pump(const Duration(milliseconds: 900));
      expect(
        scaleOf(tester, pressScale),
        closeTo(1.0, 0.01),
        reason: 'после отпускания кнопка возвращается в исходный размер',
      );
    },
  );
}
