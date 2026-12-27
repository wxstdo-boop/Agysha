import 'dart:async';
import 'package:agysha/services/installer.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'package:agysha/services/update_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final bytes = List.generate(12, (i) => i);
  final hash = sha256.convert(bytes).toString();
  final info = UpdateInfo(
    versionCode: 1,
    versionName: '1',
    downloadUrl: 'https://example.invalid/a.apk',
    sha256: hash,
    size: 12,
    notes: '',
  );
  testWidgets('Зависший канал Android освобождает загрузчик для докачки', (tester) async {
    const channel = MethodChannel('com.wetcorp.agysha/updater');
    final messenger = tester.binding.defaultBinaryMessenger;
    Installer.debugForceSupported = true;
    final blocked = Completer<Object?>();
    messenger.setMockMethodCallHandler(channel, (_) => blocked.future);
    addTearDown(() {
      blocked.complete(null);
      messenger.setMockMethodCallHandler(channel, null);
      Installer.debugForceSupported = false;
    });
    final start = Installer.startNativeDownload(
      url: info.downloadUrl, fileName: 'a.apk', title: 'Agysha', sha256: hash,
    );
    final status = Installer.nativeDownloadStatus();
    await tester.pump(const Duration(seconds: 11));
    expect(await status, isNull);
    expect(await start, isNull);
  });
  late Directory dir;
  late File part;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp();
    part = File('${dir.path}/agysha-$hash.apk.part');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  test(
    'Загрузка продолжается с места обрыва, готовый файл используется повторно',
    () async {
      final offsets = <String?>[];
      final api = MockClient((request) async {
        offsets.add(request.headers['range']);
        if (offsets.length == 1) {
          return http.Response.bytes(bytes.take(5).toList(), 200);
        }
        return http.Response.bytes(
          bytes.sublist(5),
          206,
          headers: {'Content-Range': 'bytes 5-11/12'},
        );
      });
      final path = await UpdateService.fetchApk(info, dir, api);
      expect(await File(path!).readAsBytes(), bytes);
      expect(await UpdateService.fetchApk(info, dir, api), path);
      expect(offsets, [null, 'bytes=5-']);
    },
  );
  test(
    'Неверный диапазон или повреждённый полный файл требуют чистой загрузки',
    () async {
      await part.writeAsBytes([1, 2]);
      var calls = 0;
      final path = await UpdateService.fetchApk(
        info,
        dir,
        MockClient((request) async {
          calls++;
          if (calls == 1) {
            return http.Response.bytes(
              bytes,
              206,
              headers: {'Content-Range': 'bytes 0-11/12'},
            );
          }
          expect(request.headers['range'], isNull);
          return http.Response.bytes(
            calls == 2 ? bytes.reversed.toList() : bytes,
            200,
          );
        }),
      );
      expect(calls, 3);
      expect(await File(path!).readAsBytes(), bytes);
    },
  );
  test(
    'При подмене файла того же размера установщик не получает путь',
    () async {
      await part.writeAsBytes(bytes.reversed.toList());
      expect(
        await UpdateService.fetchApk(
          info,
          dir,
          MockClient(
            (_) async => http.Response.bytes(bytes.reversed.toList(), 200),
          ),
        ),
        isNull,
      );
      expect(await dir.list().toList(), isEmpty);
    },
  );
}
