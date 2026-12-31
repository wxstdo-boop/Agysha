import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/main.dart';
import 'package:agysha/screens/developer_corner_screen.dart';
import 'package:agysha/screens/settings_screen.dart';
import 'package:agysha/services/haptics.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/reality_check_service.dart';
import 'package:agysha/services/key_sound.dart';
import 'package:agysha/services/sounds.dart';
import 'package:agysha/theme/app_theme.dart';

/// Второй раунд полировки настроек:
/// * у карточки Reality Check кольцо-обводка есть ВСЕГДА, а не только
///   во включённом состоянии;
/// * барабан тем крутится отзывчиво — один шаг 46 px даёт одну камору;
/// * переход между экранами — горизонтальный слайд без вертикального
///   сжатия (иначе жест «назад» дёргался).
Finder _themeTiles() => find.byWidgetPredicate(
  (w) =>
      w is Positioned &&
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('theme_tile_'),
);

void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 11));
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_ui_polish');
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

  /// Прокрутка настроек за левое поле карточки. Барабан тем теперь
  /// забирает вертикальный драг на себе (иначе страница уезжала под пальцем,
  /// пока крутишь колесо), поэтому жест берём вне круга.
  Future<void> scrollSettings(WidgetTester tester, Finder scrollable) async {
    final rect = tester.getRect(scrollable);
    await tester.dragFrom(
      Offset(rect.left + 12, rect.center.dy),
      const Offset(0, -320),
    );
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> revealInSettings(
    WidgetTester tester,
    Finder target,
    Finder scrollable,
  ) async {
    for (var i = 0; i < 20 && target.evaluate().isEmpty; i++) {
      await scrollSettings(tester, scrollable);
    }
    if (target.evaluate().isNotEmpty) {
      await tester.ensureVisible(target.first);
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const AgyshaApp(initialLanguageCode: 'ru'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    // Стартовый таймер приложения закрывает всё, что открыто в первые ~1.5 с
    // после запуска, поэтому настройки пушим уже после него.
    await tester.pump(const Duration(milliseconds: 2500));
    navigatorKey.currentState!.push(
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('Рай разработчика повторно открывается с обеих кнопок', (tester) async {
    await openSettings(tester);
    final list = find.byType(Scrollable).first;
    final footer = find.text('Agysha');
    await revealInSettings(tester, footer, list);
    await tester.tap(footer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final prompt = tester.widget<DeveloperModePasswordDialog>(
      find.byType(DeveloperModePasswordDialog),
    );
    // Isolate actual file IO from pending startup reads in the fake clock.
    await tester.runAsync(() async {
      JsonFile.resetForTesting();
      JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 11));
      await prompt.onUnlock().timeout(const Duration(seconds: 6));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    for (final entry in ['Рай разработчика', 'Agysha']) {
      expect(find.byType(DeveloperCornerScreen), findsOneWidget);
      expect(tester.getTopLeft(find.text('Отладка')).dy,
          greaterThan(tester.getTopLeft(find.text('Метавселенная Ады')).dy));
      expect(tester.getTopLeft(find.text('Отладка')).dy,
          lessThan(tester.getTopLeft(find.text('Шумоподавление')).dy));
      navigatorKey.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await tester.pump();
      final target = find.text(entry).last;
      await tester.ensureVisible(target);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
    }
    expect(find.byType(DeveloperCornerScreen), findsOneWidget);
    expect(find.byType(DeveloperModePasswordDialog), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('карточка Reality Check: обводка видна всегда, вкл и выкл', (
    tester,
  ) async {
    await openSettings(tester);

    // Обводка — сплошное кольцо (Border 1.5) вокруг карточки, а не градиент
    // с прозрачными краями: у градиента при выключении гасли участки и
    // казалось, что кольцо пропадает.
    final ringFinder = find.byWidgetPredicate((w) {
      if (w is! Container) return false;
      final padding = w.padding;
      if (padding is! EdgeInsets || padding.left != 1.4) return false;
      final deco = w.decoration;
      if (deco is! BoxDecoration) return false;
      final border = deco.border;
      if (border is! Border) return false;
      return border.top.width == 1.5;
    });
    Color? ringColor() {
      final ring = ringFinder;
      if (ring.evaluate().isEmpty) return null;
      final deco =
          (tester.widget<Container>(ring.first).decoration as BoxDecoration);
      return (deco.border as Border).top.color;
    }

    // Сервис живёт дольше теста и мог остаться включённым от предыдущего
    // прогона — начинаем гарантированно из выключенного состояния.
    RealityCheckService().setEnabled(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    final off = ringColor();
    expect(off, isNotNull, reason: 'в выключенном состоянии обводки нет');
    expect(off!.a, greaterThanOrEqualTo(0.6));

    // Включаем: кольцо не должно пропасть ни в начале перекраски, ни после.
    await tester.tap(ringFinder.first);
    await tester.pump();
    expect(ringColor(), isNotNull, reason: 'обводка пропала сразу после тапа');
    await tester.pump(const Duration(milliseconds: 210));
    expect(
      ringColor(),
      isNotNull,
      reason: 'обводка пропала в середине анимации',
    );
    await tester.pump(const Duration(milliseconds: 500));
    final on = ringColor();
    expect(on, isNotNull, reason: 'обводка пропала во включённом состоянии');
    expect(on, isNot(off), reason: 'цвет обводки не перекрасился');

    // Обратно в выключенное состояние. Второй тап по карточке тест сделать
    // не может: снекбар перекрывает её верх и съедает нажатие, поэтому
    // выключаем через сервис — обводка должна остаться видимой и плавно
    // вернуть цвет «выключено».
    RealityCheckService().setEnabled(false);
    await tester.pump();
    expect(ringColor(), isNotNull, reason: 'обводка пропала сразу после выкл');
    await tester.pump(const Duration(milliseconds: 210));
    expect(
      ringColor(),
      isNotNull,
      reason: 'обводка пропала в середине обратной анимации',
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(ringColor(), isNotNull, reason: 'обводка пропала при выключении');
    expect(ringColor(), off, reason: 'цвет обводки не вернулся к выключенному');

    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('лента тем: вертикальный свайп по ней листает настройки, '
      'а не меняет тему', (tester) async {
    await openSettings(tester);
    final revolver = find.byKey(const ValueKey('theme_revolver'));
    await tester.ensureVisible(revolver);
    await tester.pump(const Duration(milliseconds: 200));
    final rect = tester.getRect(revolver);

    final scrollable = find
        .ancestor(of: revolver, matching: find.byType(Scrollable))
        .first;

    List<Offset> tiles() {
      final origin = tester.getRect(revolver).topLeft;
      return _themeTiles()
          .evaluate()
          .where((e) => e.renderObject is RenderBox)
          .map((e) {
            final box = e.renderObject! as RenderBox;
            return box.localToGlobal(box.size.center(Offset.zero)) - origin;
          })
          .toList();
    }

    final before = tester.state<ScrollableState>(scrollable).position.pixels;
    final tilesBefore = tiles();
    expect(tilesBefore.length, greaterThanOrEqualTo(3));

    await tester.dragFrom(rect.center, const Offset(0, -140));
    await tester.pump(const Duration(milliseconds: 600));

    final after = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(
      after,
      greaterThan(before + 1),
      reason: 'свайп по ленте должен листать настройки',
    );
    final tilesAfter = tiles();
    expect(tilesAfter.length, tilesBefore.length);
    for (var k = 0; k < tilesBefore.length; k++) {
      expect(
        (tilesAfter[k] - tilesBefore[k]).distance,
        lessThan(0.5),
        reason: 'лента не должна проворачиваться от вертикального свайпа',
      );
    }
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('лента тем: сдвиг на один шаг (68 px) переключает тему', (
    tester,
  ) async {
    await openSettings(tester);
    final revolver = find.byKey(const ValueKey('theme_revolver'));
    await tester.ensureVisible(revolver);
    await tester.pump(const Duration(milliseconds: 200));
    final before = AgyshaApp.of(tester.element(revolver)).themeKey;

    await tester.drag(revolver, const Offset(-68, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1400));

    expect(AgyshaApp.of(tester.element(revolver)).themeKey, isNot(before));
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('лента тем: быстрый жест с сопротивлением даёт ровно одну тему', (
    tester,
  ) async {
    await openSettings(tester);
    final revolver = find.byKey(const ValueKey('theme_revolver'));
    await tester.ensureVisible(revolver);
    await tester.pump(const Duration(milliseconds: 200));
    final appState = AgyshaApp.of(tester.element(revolver));
    final before = appState.themeKey;
    final box = tester.getRect(revolver);

    // Очень быстрый длинный жест: больше одной каморы за раз лента не уходит.
    final gesture = await tester.startGesture(box.center);
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(-120, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1800));
    expect(
      appState.themeKey,
      isNot(before),
      reason: 'длинный жест должен перелистнуть хотя бы одну тему',
    );

    // Один обычный шаг назад возвращает исходную тему — значит, вперёд
    // ушла ровно одна карточка, а не несколько.
    await tester.drag(revolver, const Offset(68, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1800));
    expect(
      appState.themeKey,
      before,
      reason: 'быстрый жест не должен ускорять ленту через карточки',
    );
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('лента тем: ход вперёд и назад возвращает ту же тему', (
    tester,
  ) async {
    await openSettings(tester);
    final revolver = find.byKey(const ValueKey('theme_revolver'));
    await tester.ensureVisible(revolver);
    await tester.pump(const Duration(milliseconds: 200));
    final appState = AgyshaApp.of(tester.element(revolver));
    final before = appState.themeKey;

    Future<void> swipe(double dx) async {
      final box = tester.getRect(revolver);
      final gesture = await tester.startGesture(box.center);
      const steps = 6;
      for (var i = 0; i < steps; i++) {
        await gesture.moveBy(Offset(dx / steps, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1400));
    }

    await swipe(-30);
    expect(
      appState.themeKey,
      isNot(before),
      reason: 'свайп влево — тема вперёд',
    );
    await swipe(30);
    expect(appState.themeKey, before, reason: 'свайп вправо — тема назад');
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('лента тем: полный оборот возвращает ту же тему и не листает '
      'экран', (tester) async {
    await openSettings(tester);
    final revolver = find.byKey(const ValueKey('theme_revolver'));
    await tester.ensureVisible(revolver);
    await tester.pump(const Duration(milliseconds: 200));
    final appState = AgyshaApp.of(tester.element(revolver));
    final themeBefore = appState.themeKey;
    final rect = tester.getRect(revolver);
    final scrollable = find
        .ancestor(of: revolver, matching: find.byType(Scrollable))
        .first;
    final scrollBefore = tester
        .state<ScrollableState>(scrollable)
        .position
        .pixels;

    // Карточки ленты стоят в ряд разными местами, а не в одной точке.
    final xs =
        _themeTiles()
            .evaluate()
            .map((e) => (e.widget as Positioned).left ?? 0)
            .toList()
          ..sort();
    expect(xs.length, greaterThanOrEqualTo(3));
    expect(xs.toSet().length, xs.length);
    expect(xs.last - xs.first, greaterThan(rect.width * 0.25));

    // По одной карточке за свайп проходим весь круг: тема обязана вернуться.
    var returned = false;
    for (var i = 1; i <= 16; i++) {
      await tester.drag(revolver, const Offset(-68, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1400));
      if (appState.themeKey == themeBefore) {
        returned = true;
        expect(i, greaterThan(1), reason: 'круг не может быть из одной темы');
        break;
      }
    }
    expect(returned, isTrue, reason: 'после полного круга тема не вернулась');

    final scrollAfter = tester
        .state<ScrollableState>(scrollable)
        .position
        .pixels;
    // Кручение самой ленты не должно прокручивать список настроек.
    expect(scrollAfter, moreOrLessEquals(scrollBefore, epsilon: 1));

    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('кнопки «Визителла» и «Угостить кофе»: 56 px, текст по центру', (
    tester,
  ) async {
    await openSettings(tester);
    final list = find.byType(Scrollable).first;
    for (final label in <String>['Визителла', 'Угостить кофе']) {
      final text = find.text(label);
      await revealInSettings(tester, text, list);
      await tester.pump(const Duration(milliseconds: 400));

      final button = find
          .ancestor(of: text, matching: find.byType(Container))
          .evaluate()
          .map((e) => e.widget as Container)
          .firstWhere((c) => c.constraints?.maxHeight == 56);

      // Высота корпуса ровно 56: раньше кнопки «худели» после полировки.
      final bodyRect = tester.getRect(find.byWidget(button));
      expect(bodyRect.height, moreOrLessEquals(56, epsilon: 0.01));
      // Ширина — во всю карточку, а не по подписи.
      expect(
        bodyRect.width,
        greaterThan(250),
        reason: 'кнопка «$label» должна тянуться на всю ширину карточки',
      );

      // Подпись стоит по центру корпуса: текст больше не съезжает вверх.
      final textRect = tester.getRect(text);
      expect(
        textRect.center.dy,
        moreOrLessEquals(bodyRect.center.dy, epsilon: 1.5),
        reason: 'подпись «$label» должна быть выровнена по центру кнопки',
      );
    }
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('переходы экранов — слайд, без масштабирования', (tester) async {
    final builder = const SlidePageTransitionsBuilder();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MaterialApp(
          theme: buildAgyshaTheme(
            const ColorScheme.light(),
            isDark: false,
            isGrokStyle: false,
          ),
          home: const SizedBox.shrink(),
        ),
      ),
    );
    final route = PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    final animation = const AlwaysStoppedAnimation<double>(0.5);
    final widget = builder.buildTransitions<void>(
      route,
      tester.element(find.byType(SizedBox).first),
      animation,
      const AlwaysStoppedAnimation<double>(0),
      const SizedBox.shrink(),
    );
    // Только SlideTransition: никаких ScaleTransition — значит страница
    // съезжает вбок, а не сжимается вверх-вниз.
    expect(widget, isA<SlideTransition>());
    bool hasScale(Widget? w) {
      if (w == null) return false;
      if (w is ScaleTransition) return true;
      if (w is SlideTransition) return hasScale(w.child);
      return false;
    }

    expect(hasScale(widget), isFalse);
  });

  testWidgets('барабан тем: идёт за пальцем, тему меняет на остановке', (
    tester,
  ) async {
    await openSettings(tester);
    final revolver = find.byKey(const ValueKey('theme_revolver'));
    await tester.ensureVisible(revolver);
    await tester.pump(const Duration(milliseconds: 200));
    String themeKey() => AgyshaApp.of(tester.element(revolver)).themeKey;
    final before = themeKey();

    // Положение каморов на круге: по нему видно, поехал ли барабан и в
    // какую сторону.
    List<double> drumLefts() {
      final lefts = <double>[];
      for (final e in _themeTiles().evaluate()) {
        final p = e.widget as Positioned;
        if (p.left != null) lefts.add(p.left!);
      }
      lefts.sort();
      return lefts;
    }

    final rest = drumLefts();
    final box = tester.getRect(revolver);
    final gesture = await tester.startGesture(box.center);
    for (var i = 0; i < 3; i++) {
      await gesture.moveBy(const Offset(-25, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final afterForward = drumLefts();
    expect(
      afterForward,
      isNot(equals(rest)),
      reason: 'барабан идёт 1:1 за пальцем, без мёртвой зоны',
    );
    // Палитра во время движения не меняется: раньше каждая пройденная камора
    // перестраивала всё приложение, и тема успевала мигнуть промежуточным
    // вариантом.
    expect(
      themeKey(),
      before,
      reason: 'пока палец на барабане, тема не мигает промежуточными',
    );

    // Палец «отпружинивает» назад — сам барабан обязан честно поехать за ним.
    await gesture.moveBy(const Offset(15, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(drumLefts(), isNot(equals(afterForward)));
    expect(themeKey(), before);

    // Доводим вперёд и отпускаем: тема применяется один раз, на остановке.
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1400));
    expect(
      themeKey(),
      isNot(before),
      reason: 'после остановки применяется камора, до которой довели',
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('маркер прокрутки: полупрозрачный красный', (tester) async {
    final theme = buildAgyshaTheme(
      ColorScheme.fromSeed(seedColor: const Color(0xFFE23B4E)),
      isDark: true,
      isGrokStyle: false,
    );
    final thumb = theme.scrollbarTheme.thumbColor;
    final idle = thumb!.resolve(<WidgetState>{})!;
    final active = thumb.resolve(<WidgetState>{WidgetState.dragged})!;
    expect(idle.r, greaterThan(0.7));
    expect(idle.a, lessThan(0.7)); // полупрозрачный
    expect(active.a, greaterThan(idle.a)); // при прокрутке плотнее
  });

  testWidgets('вибрация и звуки — один пункт, оба отклика работают', (
    tester,
  ) async {
    await openSettings(tester);
    final scrollable = find.byType(Scrollable).first;
    final title = find.text('Вибрация и звуки');
    await revealInSettings(tester, title, scrollable);
    expect(title, findsOneWidget, reason: 'пункт объединён и подписан');
    expect(
      find.text('Вибрация'),
      findsNothing,
      reason: 'отдельной строки «Вибрация» больше нет',
    );
    expect(
      find.text('Звуки'),
      findsNothing,
      reason: 'отдельной строки «Звуки» больше нет',
    );

    final tile = find
        .ancestor(of: title, matching: find.byType(ListTile))
        .first;
    final vib = find.descendant(
      of: tile,
      matching: find.byIcon(Icons.vibration),
    );
    final snd = find.descendant(
      of: tile,
      matching: find.byIcon(Icons.volume_up_outlined),
    );
    expect(vib, findsOneWidget);
    expect(snd, findsOneWidget);

    final wasHaptics = Haptics.enabled;
    await tester.tap(vib);
    await tester.pump(const Duration(milliseconds: 300));
    expect(Haptics.enabled, !wasHaptics, reason: 'переключатель вибрации жив');

    final wasSounds = Sounds.enabled;
    await tester.tap(snd);
    await tester.pump(const Duration(milliseconds: 300));
    expect(Sounds.enabled, !wasSounds, reason: 'переключатель звука жив');
    expect(KeySound.enabled, !wasSounds, reason: 'он же управляет клавишами');

    // Возвращаем как было, чтобы не влиять на другие тесты.
    await tester.tap(vib);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(snd);
    await tester.pump(const Duration(milliseconds: 300));
    expect(Haptics.enabled, wasHaptics);
    expect(Sounds.enabled, wasSounds);
    expect(KeySound.enabled, wasSounds);
  });

  testWidgets('поддержка: T-Bank и Telegram стоят после Boosty', (
    tester,
  ) async {
    await openSettings(tester);
    final scrollable = find.byType(Scrollable).first;
    final support = find.text('Угостить кофе');
    await revealInSettings(tester, support, scrollable);
    await tester.tap(support);
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.text('Boosty'), findsOneWidget);
    expect(find.text('T-Bank'), findsOneWidget);
    expect(find.text('Telegram'), findsOneWidget);
    expect(find.text('Перевод по СБП'), findsOneWidget);
    expect(find.text('Написать автору'), findsOneWidget);

    final yBoosty = tester.getTopLeft(find.text('Boosty')).dy;
    final yTbank = tester.getTopLeft(find.text('T-Bank')).dy;
    final yTelegram = tester.getTopLeft(find.text('Telegram')).dy;
    expect(yBoosty, lessThan(yTbank));
    expect(yTbank, lessThan(yTelegram));
    expect(tester.takeException(), isNull);
  });

  // Раньше это проверял `theme_drum_live_test` чтением исходника
  // (`_syncHub()` в `_onPointerMove`, `onCommit` в `_onSpringSettled`).
  // Теперь проверяем то, что видит человек: подпись в центре меняется, пока
  // палец ещё крутит барабан, а тема применяется только после остановки.
  String hubLabel(WidgetTester tester, Finder revolver) {
    final text = tester.widget<Text>(
      find
          .descendant(
            of: revolver,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith('theme_label_'),
            ),
          )
          .first,
    );
    return text.data ?? '';
  }

  testWidgets('удержание края листает несколько тем до отпускания', (
    tester,
  ) async {
    await openSettings(tester);
    final drum = find.byKey(const ValueKey('theme_revolver'));
    await tester.ensureVisible(drum);
    await tester.pump(const Duration(milliseconds: 200));
    final state = AgyshaApp.of(tester.element(drum));
    final before = state.themeKey;
    final rect = tester.getRect(drum);
    final finger = await tester.startGesture(
      rect.center + const Offset(100, -16),
    );
    await tester.pump(const Duration(milliseconds: 550));
    final seen = <String>{hubLabel(tester, drum)};
    for (var i = 0; i < 99; i++) {
      await tester.pump(const Duration(milliseconds: 32));
      seen.add(hubLabel(tester, drum));
      if (i == 42) expect(seen.length, 2);
    }
    expect(seen.length, greaterThanOrEqualTo(3));
    expect(state.themeKey, before);
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(state.themeKey, isNot(before));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'лента тем: подпись идёт за пальцем, тема — только на остановке',
    (tester) async {
      await openSettings(tester);
      final revolver = find.byKey(const ValueKey('theme_revolver'));
      await tester.ensureVisible(revolver);
      await tester.pump(const Duration(milliseconds: 200));

      final appState = AgyshaApp.of(tester.element(revolver));
      final themeBefore = appState.themeKey;
      final labelBefore = hubLabel(tester, revolver);

      // Палец тянет ленту на 45 px (меньше шага) и НЕ отпускает.
      final rect = tester.getRect(revolver);
      final gesture = await tester.startGesture(rect.center);
      const steps = 9;
      for (var i = 1; i <= steps; i++) {
        await gesture.moveBy(const Offset(-5, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Во время движения под барабаном должна быть ровно одна подпись.
      expect(find.descendant(
        of: revolver,
        matching: find.byWidgetPredicate((w) => w is Text &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('theme_label_')),
      ), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));

      expect(
        hubLabel(tester, revolver),
        isNot(labelBefore),
        reason: 'подпись в центре застыла, пока палец ещё ведёт ленту',
      );
      expect(
        appState.themeKey,
        themeBefore,
        reason: 'тема переключилась прямо под пальцем, а не после довода',
      );

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1400));

      expect(
        appState.themeKey,
        isNot(themeBefore),
        reason: 'после остановки ленты тема обязана примениться',
      );
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
