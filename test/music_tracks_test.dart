import 'dart:convert';
import 'dart:io';

import 'package:characters/characters.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

final class _MusicPickedFile extends PlatformFile {
  _MusicPickedFile(this.file);
  final File file;

  @override
  String get name => 'Подлинное название.mp3';
  @override
  Uri get uri => file.uri;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _MusicFilePicker extends FilePickerPlatform {
  _MusicFilePicker(this.file);
  final PlatformFile file;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(type, FileType.audio);
    return file;
  }
}

/// Тесты подборки музыки.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 9));
    tmpDir = await Directory.systemTemp.createTemp('agysha_music');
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

  test('в подборку влезает ровно 499 треков, 500-й не добавляется', () async {
    final svc = ProfileService();
    await svc.load();
    await svc.clearTracks();
    for (var i = 0; i < ProfileService.maxTracks; i++) {
      final ok = await svc.addTrack(path: '/tmp/t$i.mp3', title: 'Трек $i');
      expect(ok, isTrue, reason: 'трек №${i + 1} должен добавляться');
    }
    expect(svc.tracks.length, ProfileService.maxTracks);
    expect(svc.canAddTrack, isFalse);

    final overflow = await svc.addTrack(path: '/tmp/x.mp3', title: 'Лишний');
    expect(overflow, isFalse);
    expect(svc.tracks.length, ProfileService.maxTracks);
  });

  test('отсутствие файла отличается от отменённого воспроизведения', () {
    final music = MusicService();
    final present = File('${tmpDir.path}/present.wav')
      ..writeAsBytesSync([1, 2, 3, 4]);
    final empty = File('${tmpDir.path}/empty.wav')..writeAsBytesSync([]);

    expect(music.isMissing('${tmpDir.path}/nowhere.wav'), isTrue);
    expect(music.isMissing(empty.path), isTrue);
    expect(
      music.isMissing(present.path),
      isFalse,
      reason:
          'живой файл — не повод для снекбара «Файл не найден»: toggle '
          'возвращает false и когда тап отменил воспроизведение',
    );
  });

  test('трек можно убрать и переименовать', () async {
    final svc = ProfileService();
    await svc.load();
    await svc.clearTracks();
    await svc.addTrack(path: '/tmp/a.mp3', title: 'Первый');
    final id = svc.tracks.first.id;

    expect(await svc.renameTrack(id, 'Любимый трек 🎵'), isTrue);
    expect(svc.tracks.first.title, 'Любимый трек 🎵');

    await svc.removeTrack(id);
    expect(svc.tracks, isEmpty);
  });

  test('track titles enforce visible characters without rewriting old data', () async {
    final svc = ProfileService();
    const legacy = 'Историческое название длиннее лимита';
    await JsonFile.write(
      'profile',
      jsonEncode({
        'tracks': [
          {
            'id': 'legacy-track',
            'path': '/tmp/legacy.wav',
            'title': legacy,
          },
        ],
      }),
    );
    await svc.load();
    expect(svc.tracks.first.title, legacy);

    const glyph = '👩🏽‍🚀';
    final limit = List.filled(20, glyph).join();
    expect(await svc.renameTrack('legacy-track', '$limit$glyph'), isFalse);
    expect(await svc.renameTrack('legacy-track', '   '), isFalse);
    expect(svc.tracks.first.title, legacy);
    await svc.load();
    expect(svc.tracks.first.title, legacy);

    expect(await svc.renameTrack('legacy-track', '  $limit  '), isTrue);
    await svc.load();
    expect(svc.tracks.first.title, limit);
    expect(svc.tracks.first.title.characters.length, 20);

    await svc.addTrack(path: '/tmp/explicit.wav', title: '$limit$glyph');
    await svc.addTrack(path: '/tmp/duplicate-title.wav', title: '$limit$glyph');
    expect(svc.tracks[1].title, endsWith(' 2'));
    expect(svc.tracks[2].title, endsWith(' 3'));
    expect(svc.tracks[1].title.characters.length, 20);
    expect(svc.tracks[2].title.characters.length, 20);
  });

  testWidgets(
    'импорт и поиск: имя файла и эмодзи',
    (tester) async {
      final svc = ProfileService();
      final imported = File('${tmpDir.path}/imported.mp3')
        ..writeAsBytesSync([11, 12, 13, 14]);
      final savedPicker = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _MusicFilePicker(
        _MusicPickedFile(imported),
      );
      addTearDown(() => FilePickerPlatform.instance = savedPicker);
      await tester.runAsync(() async {
        await svc.load();
        await svc.clearTracks();
        await svc.addTrack(
          path: '${tmpDir.path}/old.mp3',
          title: 'Моё старое имя',
        );
      });
      tester.view.physicalSize = const Size(411, 1400) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const LocaleProvider(
          locale: Locale('ru'),
          child: MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final add = find.text('Добавить');
      final search = find.byKey(const ValueKey('search_idle'));
      await tester.ensureVisible(add);
      await tester.runAsync(() async {
        await tester.tap(add);
        for (var i = 0; i < 80 && svc.tracks.length < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 12));
        }
      });
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 180));
      }
      expect(svc.tracks.length, 2);
      final importedTitle = RegExp(
        r'^Подлинное название (\S+)$',
      ).firstMatch(svc.tracks[1].title);
      expect(importedTitle, isNotNull);
      expect(svc.tracks[1].title, isNot(contains('.mp3')));

      http.Response payload(Object value) =>
          http.Response(jsonEncode(value), 200);
      final requests = <String>[];
      http.Client archive() => MockClient((req) async {
        requests.add(req.url.path);
        if (req.url.path == '/advancedsearch.php') {
          return payload({
            'response': {
              'docs': [
                {
                  'identifier': 'drift-phonk-fixture',
                  'title': 'Night Drift Phonk',
                },
              ],
            },
          });
        }
        if (req.url.path.endsWith('/files')) {
          return payload({
            'result': [
              {
                'name': 'original.mp3',
                'title': 'Original Archive Track',
                'size': 400000,
                'length': '02:17',
              },
            ],
          });
        }
        return http.Response.bytes(
          Uint8List(350000)..setAll(0, [0x49, 0x44, 0x33]),
          200,
        );
      });

      await tester.ensureVisible(search);
      await tester.runAsync(() async {
        await http.runWithClient(() async {
          await tester.tap(search);
          for (var i = 0; i < 100 && svc.tracks.length < 3; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 12));
          }
        }, archive);
      });
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 180));
      }
      expect(requests, contains('/download/drift-phonk-fixture/original.mp3'));
      expect(svc.tracks.length, 3);
      final archiveTitle = RegExp(
        r'^original (\S+)$',
      ).firstMatch(svc.tracks[2].title);
      expect(archiveTitle, isNotNull);
      expect(archiveTitle!.group(1), isNot(importedTitle!.group(1)));
      expect(svc.tracks.first.title, 'Моё старое имя');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('карточка музыки показывает пустое состояние и «Добавить»', (
    tester,
  ) async {
    final svc = ProfileService();
    await tester.runAsync(() async {
      await svc.load();
      await svc.clearTracks();
    });
    tester.view.physicalSize = const Size(411, 1400) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Добавить'), findsOneWidget);
    expect(find.text('Заменить'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
