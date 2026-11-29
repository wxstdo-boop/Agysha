import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/screens/add_alarm_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/press_scale.dart';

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
      icon.first,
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
  });
}
