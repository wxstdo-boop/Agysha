import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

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

  testWidgets('кнопка «Отключить» окна пробуждения отдаёт вдавливанием', (
    tester,
  ) async {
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

    final gesture = await tester.startGesture(tester.getCenter(pressScale));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      scaleOf(tester, pressScale),
      lessThan(0.999),
      reason: 'под пальцем кнопка должна уменьшаться',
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
  });
}
