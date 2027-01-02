import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/profile_screen.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/music_service.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/profile_service.dart';

/// Подборка музыки в профиле строится окном: в дереве живут только строки
/// рядом с экраном, остальное — пустые проставки той же высоты. Тест держит
/// обе половины этого договора: строки НЕ строятся все сразу (иначе профиль
/// снова начнёт подтормаживать на сотнях треков) и раскладка остаётся
/// прежней (шаг строки и общая высота списка не меняются).
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    tmpDir = await Directory.systemTemp.createTemp('agysha_music_window');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async {
            if (call.method == 'getApplicationDocumentsDirectory') {
              return tmpDir.path;
            }
            return null;
          },
        );
    await ProfileService().load();
    final svc = ProfileService();
    await svc.clearTracks();
    for (var i = 0; i < 150; i++) {
      await svc.addTrack(
        path: '/tmp/window_track_$i.wav',
        title: 'Трек номер $i',
        fingerprint: 'wfp$i',
      );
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

  Future<void> pumpProfile(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('профиль строит только строки музыки рядом с экраном', (
    tester,
  ) async {
    await pumpProfile(tester);

    // Строку трека опознаём по названию: кольца пульса у кнопки больше нет,
    // а это единственный текст, который есть в каждой строке подборки.
    final rows = find.textContaining('Трек номер').evaluate().length;
    expect(rows, greaterThan(0), reason: 'видимые строки обязаны строиться');
    expect(
      rows,
      lessThan(50),
      reason:
          'из 150 треков строятся только видимые (+запас), иначе профиль '
          'снова собирает десятки тысяч виджетов',
    );
  });

  testWidgets('первая и последняя строки делят высоту с подсказкой', (tester) async {
    final svc = ProfileService();
    await tester.runAsync(() => svc.clearTracks());
    await pumpProfile(tester);
    final hint = find.byKey(const ValueKey('music_empty'));
    double hintHeight() => tester.getSize(find.ancestor(
        of: hint, matching: find.byType(ClipRect)).first).height;
    final entranceHeight = hintHeight();
    await tester.pump(const Duration(milliseconds: 800));
    final initial = hintHeight();
    expect(initial, entranceHeight);
    expect(initial, greaterThan(0));
    await tester.runAsync(() => svc.addTrack(path: '/tmp/first.wav', title: 'Волна'));
    await tester.pump();
    await tester.pump();
    final track = find.byKey(ValueKey('track_${svc.tracks.single.id}'));
    double rowHeight() => tester.getSize(track).height;
    expect(rowHeight(), lessThan(1));
    await tester.pump(const Duration(milliseconds: 280));
    expect(rowHeight(), closeTo(26, 2));
    expect(hintHeight(), closeTo(initial / 2, 2));
    await tester.pump(const Duration(milliseconds: 350));
    expect(rowHeight(), closeTo(52, .1));
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 280));
    expect(rowHeight(), closeTo(26, 2));
    expect(hintHeight(), closeTo(initial / 2, 2));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(hintHeight(), closeTo(initial, .1));
    expect(svc.tracks, isEmpty);
  });

  testWidgets('окно не ломает шаг строки и высоту подборки', (tester) async {
    await pumpProfile(tester);

    final rows = find.textContaining('Трек номер').evaluate().toList();
    expect(rows.length, greaterThan(1));
    double topOf(int i) =>
        (rows[i].renderObject! as RenderBox).localToGlobal(Offset.zero).dy;
    final pitch = topOf(1) - topOf(0);
    expect(
      pitch,
      moreOrLessEquals(52, epsilon: 0.5),
      reason: 'высота строки — константа раскладки, окно её не меняет',
    );
  });

  testWidgets('удаление трека не выводит окно за конец подборки', (
    tester,
  ) async {
    await pumpProfile(tester);
    final svc = ProfileService();
    expect(svc.tracks.length, 150);

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }

    expect(tester.takeException(), isNull);
    expect(svc.tracks.length, 149);
    expect(find.textContaining('Трек номер').evaluate().length, lessThan(80));
  });

  testWidgets('один повтор и мягкое имя после закрытия диалога', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final music = MusicService();
    music.setQueueMode(QueueMode.repeat);
    addTearDown(() => music.setQueueMode(QueueMode.repeat));

    await tester.pumpWidget(
      const LocaleProvider(
        locale: Locale('ru'),
        child: MaterialApp(home: ProfileScreen()),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    final repeatButtons = find.bySemanticsLabel('Повторять этот трек');
    final svc = ProfileService();
    final track = svc.tracks.first;
    final row = find.byKey(ValueKey('track_${track.id}'));
    final rename = find.descendant(
      of: row,
      matching: find.bySemanticsLabel('Переименовать трек'),
    );
    final remove = find.descendant(
      of: row,
      matching: find.bySemanticsLabel('Удалить трек'),
    );
    final repeat = find.byKey(const ValueKey('profile_music_queue_mode'));
    expect(repeat, findsOneWidget);
    expect(repeatButtons, findsOneWidget);
    expect(find.descendant(of: row, matching: repeatButtons), findsNothing);
    expect(remove, findsOneWidget);
    expect(rename, findsOneWidget);
    final renamePosition = tester.getCenter(rename);
    final removePosition = tester.getCenter(remove);
    expect(renamePosition.dy, closeTo(removePosition.dy, .01));
    expect(removePosition.dx - renamePosition.dx, closeTo(36, .1));
    await tester.ensureVisible(repeatButtons);
    await tester.tap(repeatButtons);
    await tester.pump(const Duration(milliseconds: 320));
    expect(music.mode, QueueMode.order);

    await tester.ensureVisible(rename);
    await tester.tap(rename);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(field).controller!.text, track.title);

    const astronaut = '👩🏽‍🚀';
    final limit = List.filled(20, astronaut).join();
    expect(tester.widget<TextField>(field).maxLength, 20);
    await tester.enterText(field, '$limit$astronaut');
    expect(tester.widget<TextField>(field).controller!.text, limit);
    await tester.enterText(field, '  Новое имя 🎧  ');
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    final oldTitle = find.text(track.title);
    final newTitle = find.text('Новое имя 🎧');
    expect(oldTitle, findsOneWidget);
    expect(newTitle, findsNothing);
    for (var i = 0; i < 10 && newTitle.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 45));
    }
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(AlertDialog), findsNothing);
    expect(oldTitle, findsOneWidget);
    expect(newTitle, findsOneWidget);
    expect(tester.getTopLeft(newTitle), tester.getTopLeft(oldTitle));
    final reveal = find
        .ancestor(of: newTitle, matching: find.byType(ClipRect))
        .first;
    final revealSize = tester.getSize(reveal);
    final revealRect =
        tester.widget<ClipRect>(reveal).clipper!.getClip(revealSize);
    expect(revealRect.width, greaterThan(0));
    expect(revealRect.width, lessThan(revealSize.width));

    await tester.pump(const Duration(milliseconds: 450));
    expect(oldTitle, findsNothing);
    expect(newTitle, findsOneWidget);
    expect(svc.tracks.first.id, track.id);
    expect(svc.tracks.first.path, track.path);
    expect(svc.tracks.first.title, 'Новое имя 🎧');
    expect(tester.takeException(), isNull);
  });

  test(
    'у кнопки трека нет пульса, а значок плавно перетекает play ↔ pause',
    () {
      final src = File('lib/screens/profile_tracks.dart').readAsStringSync();
      expect(
        src,
        isNot(contains('MusicPulseRing')),
        reason: 'пульсирующие кольца вокруг кнопки убраны по просьбе',
      );
      expect(
        src,
        matches(RegExp(r'painter:\s*_TransportMark\(\s*_play,')),
        reason: 'значок должен морфиться, а не подменяться',
      );
      expect(
        src,
        contains('_play.animateTo(target, curve: Curves.easeInOutSine)'),
        reason: 'смена значка — плавная кривая',
      );
    },
  );
}
