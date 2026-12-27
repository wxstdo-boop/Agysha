import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/profile_screen.dart';
import 'package:agysha/screens/settings_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/main.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/animated_blur_title.dart';
import 'package:agysha/widgets/online_dot.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/profile_gift_orbit.dart';

/// Регрессы второго круга полировки:
///  * кружок онлайна в шапке крупнее и стоит справа от буквы;
///  * плашки «О приложении» отдают нажатие через [PressScale];
///  * у профиля при прокрутке появляется верхний blur-слой.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 11));
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_polish2');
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
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('кружок онлайна в шапке стал крупнее (11 px)', (tester) async {
    expect(OnlineDot.dotSize, 11);
    expect(OnlineDot.tapTarget, greaterThan(OnlineDot.dotSize));
  });

  testWidgets('в «О приложении» четыре плашки отдают нажатие (PressScale)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    // Настройки требуют AgyshaApp в предках (AgyshaApp.of) — поднимаем
    // настоящее приложение и открываем экран настроек через навигатор.
    await tester.pumpWidget(const AgyshaApp(initialLanguageCode: 'ru'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    navigatorKey.currentState!.push(
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));

    // Доскроллить до блока «О приложении» и убедиться, что ссылки обёрнуты
    // в PressScale (плавная отдача), а не голым InkWell. Тянем список за
    // точку ниже карусели тем: барабан сам забирает вертикальный драг
    // (экран под ним не прокручивается), а блок «О приложении» ленивый.
    final list = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    expect(list, findsWidgets);
    for (var i = 0; i < 40 && find.text('GitFlic').evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(205, 820), const Offset(0, -300));
      await tester.pump(const Duration(milliseconds: 200));
    }

    for (final label in ['GitFlic', 'GitHub', 'GitLab']) {
      await tester.ensureVisible(find.text(label));
      await tester.pump(const Duration(milliseconds: 200));
      final pressScales = find.ancestor(
        of: find.text(label),
        matching: find.byType(PressScale),
      );
      expect(
        pressScales,
        findsWidgets,
        reason: '«$label» должна отдавать нажатие через PressScale',
      );
    }
    expect(tester.takeException(), isNull);

    // Догоняем страховочные таймеры главного экрана, иначе тест завершится
    // с висящим Timer.
    await tester.pump(const Duration(seconds: 8));
  });

  testWidgets('профиль: при прокрутке аватарка расплывается, а не сдвигается', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: const ProfileScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 900));

    // Верхнего размывающего слоя нет НИ в покое, ни при прокрутке: «полку»
    // из профиля убрали — она читалась как лишнее стекло над контентом.
    expect(find.byType(BackdropFilter), findsNothing);

    // Содержимое аватарки больше НЕ сдвигается: параллакс убран, потому что
    // сдвиг открывал сверху пустую полосу («залысину»). При прокрутке
    // аватарка расплывается — и только.
    expect(
      find.byKey(const ValueKey('avatar_motion')),
      findsNothing,
      reason: 'параллакс убран: аватарка не должна уезжать вверх',
    );
    expect(
      find.byType(ImageFiltered),
      findsNothing,
      reason: 'в покое размытия нет',
    );

    // Сдвигаем умеренно (шапка ещё видна): у большого сдвига заголовочная
    // карточка уходит из окна, и ListView её размонтирует.
    final list = find.byType(ListView);
    final g = await tester.startGesture(tester.getCenter(list));
    for (var i = 0; i < 3; i++) {
      await g.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 100));
    // С прокруткой появляется слой расфокуса — аватарка «уходит под стекло».
    expect(
      find.byType(ImageFiltered),
      findsWidgets,
      reason: 'при прокрутке аватарка должна расплываться',
    );
    expect(find.byType(BackdropFilter), findsNothing);

    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    final drop = find.byWidgetPredicate(
      (w) => w is ProfileDrop && w.downwardOnPositiveScroll,
    );
    final blur = find.descendant(
      of: drop,
      matching: find.byType(ImageFiltered),
    );
    final controller = tester.widget<ListView>(list).controller!;
    final blurFade = find.descendant(
      of: drop,
      matching: find.byKey(const ValueKey('profile_avatar_blur_opacity')),
    );
    double blurOpacity() => tester.widget<Opacity>(blurFade).opacity;
    controller.jumpTo(74);
    await tester.pump();
    expect(blur, findsOneWidget);
    final initial = blurOpacity();
    final layer = tester.element(blur);
    expect(initial, allOf(greaterThan(0), lessThan(1)));
    // The old periodic blur disappeared at precisely 148 dp, even while
    // the avatar stayed stretched. A reversal must reuse the same layer.
    controller.jumpTo(148);
    await tester.pump();
    expect(blur, findsOneWidget);
    expect(blurOpacity(), greaterThan(initial));
    expect(tester.element(blur), same(layer));
    controller.jumpTo(74);
    await tester.pump();
    expect(blurOpacity(), closeTo(initial, 0.000001));
    expect(tester.element(blur), same(layer));
    controller.jumpTo(0);
    await tester.pump();
    expect(blur, findsNothing);
    expect(blurFade, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('кружок в шапке стоит СПРАВА от последней буквы', (tester) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(child: AnimatedBlurTitle(onOnlineTap: () {})),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));
    final dot = tester.getCenter(find.byType(OnlineDot));
    final title = tester.getRect(
      find.byWidgetPredicate((w) => w is Text && w.data == 'Агуша'),
    );
    expect(
      dot.dx,
      greaterThan(title.right),
      reason: 'кружок должен быть справа от буквы, не поверх неё',
    );
  });
}
