import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/main.dart';
import 'package:agysha/screens/settings_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/stagger_in.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/settings_search_icon.dart';
import 'package:agysha/widgets/tilt_surface.dart';
import 'package:agysha/widgets/smooth_typing.dart';

/// Прокрутка настроек: каскадный вход играет только для плиток, видимых при
/// открытии экрана. Плитки, которые ленивый ListView строит во время
/// пролистывания, обязаны появляться сразу в конечном состоянии — иначе на
/// скорости листания человек видит пустые места (задержка `index * 40` до
/// 600 мс плюс 380 мс проявления), а при возврате наверх вход проигрывается
/// заново.
void main() {
  group('StaggerIn', () {
    double opacityOf(WidgetTester tester, Finder stagger) => tester
        .widget<Opacity>(
          find.descendant(of: stagger, matching: find.byType(Opacity)).first,
        )
        .opacity;

    testWidgets('animate: false монтируется сразу в конечном состоянии', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: StaggerIn(
            index: 20,
            animate: false,
            child: SizedBox(width: 10, height: 10),
          ),
        ),
      );

      // Ни одного кадра ожидания: задержка index*step не применяется.
      expect(opacityOf(tester, find.byType(StaggerIn)), 1.0);
    });

    testWidgets('animate: true в длинном списке стартует прозрачным', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: StaggerIn(
            index: 20,
            step: Duration(milliseconds: 40),
            child: SizedBox(width: 10, height: 10),
          ),
        ),
      );

      expect(opacityOf(tester, find.byType(StaggerIn)), 0.0);
      // Доигрываем задержку и проявление, иначе останутся висящие таймеры.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacityOf(tester, find.byType(StaggerIn)), 1.0);
    });
  });

  group('настройки', () {
    late Directory tmpDir;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      JsonFile.resetForTesting();
      JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 11));
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
      tmpDir = await Directory.systemTemp.createTemp('agysha_scroll_reveal');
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

    /// Открывает настройки и оставляет ровно один кадр после push, чтобы
    /// поймать состояние каскада «входа».
    Future<void> pushSettings(WidgetTester tester) async {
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
      await tester.pump();
    }

    /// Достраивает каскад первого экрана до конца.
    Future<void> settleEntrance(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    /// Прокрутка за левое поле карточки: барабан тем забирает вертикальный
    /// драг на себе, вне круга жест уходит списку.
    Future<void> scroll(WidgetTester tester, double dy) async {
      final list = find.byType(ListView).first;
      final rect = tester.getRect(list);
      await tester.dragFrom(
        Offset(rect.left + 12, rect.center.dy),
        Offset(0, dy),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }

    /// Opacity, которую StaggerIn рисует для плитки.
    double staggerOpacity(WidgetTester tester, Finder stagger) => tester
        .widget<Opacity>(
          find.descendant(of: stagger, matching: find.byType(Opacity)).first,
        )
        .opacity;

    /// Ленивые плитки каскад не проигрывают: в дереве есть плитки, которые
    /// смонтированы сразу в конечном состоянии (`animate: false`).
    void expectLazyTilesSkipEntrance(WidgetTester tester, String moment) {
      final lazy = tester
          .widgetList<StaggerIn>(find.byType(StaggerIn))
          .where((w) => !w.animate)
          .toList();
      expect(
        lazy,
        isNotEmpty,
        reason: 'нет плиток, смонтированных без входа ($moment)',
      );
    }

    /// Все построенные плитки видны сразу — пустых мест на экране нет.
    void expectEveryTileOpaque(WidgetTester tester, String moment) {
      final staggers = find.byType(StaggerIn);
      expect(staggers.evaluate(), isNotEmpty, reason: 'плиток нет: $moment');
      for (var i = 0; i < staggers.evaluate().length; i++) {
        final item = tester.widget<StaggerIn>(staggers.at(i));
        expect(
          staggerOpacity(tester, staggers.at(i)),
          1.0,
          reason: 'плитка ${item.index} не видна сразу ($moment)',
        );
      }
    }

    testWidgets(
      'текст и фон настройки плавности наклоняются одной поверхностью',
      (tester) async {
        await pushSettings(tester);
        await settleEntrance(tester);
        final speed = find.byIcon(Icons.speed_rounded).first;
        // Верхние две плитки объединены в одну строку прямоугольников без
        // Card/ListTile, поэтому проверяем поверхность наклона по PressScale.
        final card = find
            .ancestor(of: speed, matching: find.byType(PressScale))
            .first;
        final label = find
            .descendant(of: card, matching: find.byType(Text))
            .first;
        final faces = find.ancestor(
          of: label,
          matching: find.byKey(const ValueKey('press_scale_transform')),
        );
        // У плитки две вложенные поверхности: внешняя — ход всей карточки,
        // внутренняя — ход содержимого при нажатии (как у Reality Check).
        expect(faces, findsAtLeastNWidgets(1));
        final original = tester.getSize(label);
        final point = tester.getCenter(card) + const Offset(45, 5);
        final finger = await tester.startGesture(point);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        final poses = tester
            .widgetList<Transform>(faces)
            .map((t) => t.transform)
            .toList();
        expect(poses.any((m) => m.entry(0, 0) < .98), isTrue);
        expect(poses.any((m) => m.entry(0, 2).abs() > .01), isTrue);
        expect(tester.getSize(label), original);
        await finger.cancel();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester
              .widgetList<Transform>(faces)
              .every((t) => t.transform.isIdentity()),
          isTrue,
        );
      },
    );

    testWidgets('первый экран настроек появляется целиком', (
      tester,
    ) async {
      await pushSettings(tester);

      final first = find.byType(StaggerIn).first;
      expect(tester.widget<StaggerIn>(first).animate, isTrue);
      // Все видимые карточки получают одну фазу перехода.
      expect(staggerOpacity(tester, first), 0.0);
      await tester.pump(const Duration(milliseconds: 110));
      final phase = staggerOpacity(tester, first);
      expect(phase, inExclusiveRange(0, 1));
      expect(staggerOpacity(tester, find.byType(StaggerIn).at(2)), phase);

      await settleEntrance(tester);
    });

    testWidgets('плитки, построенные при прокрутке вниз, видны сразу', (
      tester,
    ) async {
      await pushSettings(tester);
      await settleEntrance(tester);
      // Плитки с тематическими плашками стали выше — прокручиваем
      // глубже, чтобы в кадр попали именно ленивые, а не первые девять.
      await scroll(tester, -900);

      expectLazyTilesSkipEntrance(tester, 'прокрутка вниз');
      expectEveryTileOpaque(tester, 'прокрутка вниз');
      await scroll(tester, -700);
      expectEveryTileOpaque(tester, 'вторая прокрутка вниз');
    });

    testWidgets('возврат наверх не проигрывает вход заново', (tester) async {
      await pushSettings(tester);
      await settleEntrance(tester);

      // Уходим далеко вниз, чтобы верхние плитки выпали из кэша списка,
      // затем возвращаемся: они строятся заново и обязаны быть сразу готовы.
      for (var i = 0; i < 4; i++) {
        await scroll(tester, -700);
      }
      for (var i = 0; i < 4; i++) {
        await scroll(tester, 700);
        expectEveryTileOpaque(tester, 'возврат наверх, шаг ${i + 1}');
      }
    });

    testWidgets('поиск раскрывается, фильтрует карточки и закрывается', (
      tester,
    ) async {
      await pushSettings(tester);
      await settleEntrance(tester);
      final listLeft = tester.getTopLeft(find.byType(ListView).last).dx;
      final titleCenter = tester.getCenter(
        find.byKey(const ValueKey('settingsTitle')),
      );
      // У «Назад» штатный круглый отклик InkWell (волна + подсветка в цвет
      // темы), без отдельной подложки PressScale.
      final backInk = tester.widget<InkWell>(
        find
            .descendant(
              of: find.byKey(const ValueKey('settingsBack')),
              matching: find.byType(InkWell),
            )
            .first,
      );
      expect(backInk.splashColor!.a, moreOrLessEquals(0.22, epsilon: 0.01));
      expect(backInk.highlightColor!.a, moreOrLessEquals(0.16, epsilon: 0.01));
      final backScale = tester.widget<PressScale>(
        find
            .descendant(
              of: find.byKey(const ValueKey('settingsBack')),
              matching: find.byType(PressScale),
            )
            .first,
      );
      expect(backScale.pressOverlay, isNull);

      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byType(SettingsSearchIcon));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      // Посреди раскрытия поиска заголовок остаётся ровно по центру и не
      // съезжает к левому краю вместе с растущим полем.
      expect(
        tester.getCenter(find.byKey(const ValueKey('settingsTitle'))).dx,
        moreOrLessEquals(titleCenter.dx, epsilon: 0.5),
      );
      await tester.pump(const Duration(milliseconds: 360));
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byKey(const ValueKey('settingsSearchField')), findsOneWidget);
      final search = find.ancestor(of: find.byType(TextField), matching: find.byType(SmoothTyping));
      expect(tester.widget<SmoothTyping>(search).smoothCursor, isTrue);
      expect(tester.widget<TextField>(find.byType(TextField)).showCursor, isFalse);
      // Список настроек не уезжает влево при открытии поиска.
      expect(find.byType(AnimatedSlide), findsNothing);
      expect(tester.getTopLeft(find.byType(ListView).last).dx, listLeft);

      await tester.enterText(find.byType(TextField), 'пин');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final filtered = tester.widget<ListView>(find.byType(ListView).last);
      expect(filtered.childrenDelegate.estimatedChildCount, 1);
      expect(find.text('Ничего не найдено'), findsNothing);

      await tester.enterText(find.byType(TextField), 'автозапуск');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final autostart = find.ancestor(
        of: find.byIcon(Icons.restart_alt_rounded),
        matching: find.byType(ListTile),
      );
      expect(autostart, findsOneWidget);
      final labels = find.descendant(
        of: autostart,
        matching: find.byType(TiltLabel),
      );
      expect(labels, findsNWidgets(2));
      final surface = find.ancestor(
        of: autostart,
        matching: find.byType(TiltSurface),
      ).first;
      final description = find.descendant(
        of: labels.last,
        matching: find.byType(Text),
      ).first;
      Offset inkBasis() =>
          tester.getTopRight(description) - tester.getTopLeft(description);
      final width = inkBasis().distance;
      final press = await tester.startGesture(
        tester.getCenter(autostart) + const Offset(45, 5),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final pose = tester.widget<TiltSurface>(surface).transform;
      expect(pose.entry(0, 2).abs(), greaterThan(.01));
      expect(inkBasis().distance, closeTo(width * Offset(pose.entry(0,0),pose.entry(1,0)).distance, 1e-6));
      await press.cancel();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.enterText(find.byType(TextField), 'список изменений');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final notes = find.text('Список изменений');
      expect(notes, findsOneWidget);
      final style = tester.widget<Text>(notes).style!;
      expect(style.decoration, TextDecoration.underline);
      expect(style.decorationThickness, greaterThan(1));
      final linkInk = find.ancestor(of: notes, matching: find.byType(TiltLabel));
      expect(linkInk, paints..drawImageRect());
      final hold = await tester.startGesture(tester.getCenter(notes));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 170));
      expect(linkInk, paints..drawImageRect());
      await hold.cancel();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.enterText(find.byType(TextField), 'щщщнеттакого');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Ничего не найдено'), findsOneWidget);

      // Заголовок не уезжает: в переходе только размер поля и прозрачность.
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('settingsTitle')),
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );
      // Крестик закрытия поиска: уменьшение и 3D-наклон есть, фон — штатная
      // круглая волна InkWell, как у «Назад».
      final closeScale = tester.widget<PressScale>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('settingsSearchClose')),
              matching: find.byType(PressScale),
            )
            .first,
      );
      expect(closeScale.pressedScale, lessThan(0.95));
      expect(closeScale.enableTilt, isTrue);
      expect(closeScale.softTilt, isTrue);
      expect(closeScale.maxTiltAngle, greaterThan(0.15));
      expect(closeScale.pressOverlay, isNull);
      final closeInk = tester.widget<InkWell>(
        find.byKey(const ValueKey('settingsSearchClose')),
      );
      expect(closeInk.splashColor!.a, moreOrLessEquals(0.22, epsilon: 0.01));
      expect(closeInk.highlightColor!.a, moreOrLessEquals(0.16, epsilon: 0.01));

      await tester.tap(find.byKey(const ValueKey('settingsSearchClose')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const ValueKey('settingsTitle')), findsOneWidget);
    });
  });
}
