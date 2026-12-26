import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/screens/add_alarm_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/sliding_picker.dart';

/// Регресс на «фон в карточке звука будильника заезжает за фон».
///
/// Слой отдачи (подложка нажатия и блик) накрывает весь бокс [PressScale].
/// Пока боковой зазор карусели лежал `margin`'ом внутри [PressScale], этот
/// слой был шире самой таблетки, и из-под её углов выглядывала подложка.
/// Теперь зазор снаружи, и бокс нажатия ровно совпадает с таблеткой.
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

  /// Ближайший предок элемента, чей виджет подходит под [test].
  Element? nearestAncestor(Element from, bool Function(Widget) test) {
    Element? found;
    from.visitAncestorElements((e) {
      if (test(e.widget)) {
        found = e;
        return false;
      }
      return true;
    });
    return found;
  }

  Size sizeOf(Element e) => (e.renderObject! as RenderBox).size;

  testWidgets('время и вибрация не рисуют отдачу за карточкой', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          cardTheme: const CardThemeData(margin: EdgeInsets.all(12)),
        ),
        home: const AddAlarmScreen(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    for (final key in ['alarm_time_press', 'alarm_vibrate_press']) {
      final press = find.byKey(ValueKey(key));
      final tile = find.descendant(of: press, matching: find.byType(ListTile));
      final card = find.descendant(of: press, matching: find.byType(Card));
      final surface = find.descendant(
        of: card,
        matching: find.byType(Material),
      ).first;
      final pose = find.descendant(
        of: press,
        matching: find.byKey(const ValueKey('press_scale_transform')),
      ).first;
      expect(tester.widget<Card>(card).margin, EdgeInsets.zero);
      expect(tester.getRect(press), tester.getRect(surface));
      expect(tester.getSize(press).width, closeTo(744, .01));
      expect(tester.widget<PressScale>(press).smoothPressOverlay, isTrue);
      final theme = Theme.of(tester.element(tile));
      expect(theme.splashFactory, NoSplash.splashFactory);
      expect(theme.highlightColor, Colors.transparent);

      final bounds = tester.getRect(press);
      final finger = await tester.startGesture(
        Offset(bounds.left + 24, bounds.top + 16),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      final matrix = tester.widget<Transform>(pose).transform;
      expect(matrix.entry(0, 0), lessThan(1));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(tester.widget<Transform>(pose).transform.isIdentity(), isTrue);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('слой отдачи таблетки звука не шире самой таблетки', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: const AddAlarmScreen(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Таблетки звука лежат в карусели ниже полей времени — доскроллим.
    final icon = find.byIcon(Icons.music_note_outlined);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('alarm_sound_panel_press')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));

    final iconEl = tester.element(icon.first);
    // Ближайший PressScale — бокс самой таблетки (выше стоит PressScale
    // всей карточки звука).
    final pressEl = nearestAncestor(iconEl, (w) => w is PressScale);
    expect(
      pressEl,
      isNotNull,
      reason: 'таблетка звука должна быть в PressScale',
    );

    // Сама таблетка — её заливка со скруглением: DecoratedBox внутри
    // margin'а AnimatedContainer'а.
    final plateEl = nearestAncestor(iconEl, (w) => w is DecoratedBox);
    expect(plateEl, isNotNull);

    final press = sizeOf(pressEl!);
    final plate = sizeOf(plateEl!);
    expect(
      press.width,
      closeTo(plate.width, 0.01),
      reason: 'бокс нажатия шире таблетки: слой отдачи торчит по бокам',
    );
    expect(
      press.height,
      closeTo(plate.height, 0.01),
      reason: 'бокс нажатия выше таблетки: слой отдачи торчит сверху/снизу',
    );
    final panel = find.byKey(const ValueKey('alarm_sound_panel_press'));
    final panelBounds = tester.getRect(panel);
    expect(panelBounds.width, closeTo(768, .01));
    expect(plate.width, lessThan(panelBounds.width * .62));

    final panelTransform = find
        .descendant(
          of: panel,
          matching: find.byKey(const ValueKey('press_scale_transform')),
        )
        .first;
    final finger = await tester.startGesture(
      Offset(panelBounds.left + 18, panelBounds.top + 17),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    final pressed = tester.widget<Transform>(panelTransform).transform;
    expect(pressed.entry(0, 0), lessThan(.98));
    expect(pressed.entry(0, 2).abs(), greaterThan(.05));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(
      tester.widget<Transform>(panelTransform).transform.isIdentity(),
      isTrue,
    );

    // Switching to a custom sound brings in a side action, not a second row
    // with a repositioned play button.
    final play = find.byKey(const ValueKey('alarm_sound_play'));
    final playBounds = tester.getRect(play);
    final playElement = tester.element(play);
    final picker = tester.widget<SlidingPicker<String>>(
      find.byType(SlidingPicker<String>),
    );
    expect(picker.items.take(2), ['Custom', 'Default']);
    expect(picker.selected, 'Default');
    picker.onChanged('Custom');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(identical(tester.element(play), playElement), isTrue);
    expect(tester.getRect(play), playBounds);
    expect(
      find.descendant(
        of: play,
        matching: find.byIcon(Icons.play_arrow_rounded),
      ),
      findsNWidgets(2),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(play), playBounds);
    expect(
      find.descendant(
        of: play,
        matching: find.byIcon(Icons.play_arrow_rounded),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
