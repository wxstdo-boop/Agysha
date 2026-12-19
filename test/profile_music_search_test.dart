import 'dart:convert';
import 'dart:typed_data';

import 'package:agysha/services/profile_archive_music.dart';
import 'package:agysha/services/profile_music_titles.dart';
import 'package:characters/characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('filename stems preserve literal names without audio extensions', () {
    expect(profileMusicFileStem('set/Dark #1.mp3'), 'Dark #1');
    expect(profileMusicFileStem(r'C:\Songs\Ночь.v2.FLAC'), 'Ночь.v2');
    expect(profileMusicFileStem('Track 01.mp3'), 'Track 01');
    expect(profileMusicFileStem('.ogg'), isNull);
  });

  test('track decorations stay distinct through the 499-track limit', () {
    final used = <String>{};
    for (var n = 0; n < 499; n++) {
      final title = profileMusicTitleWithEmoji(
        'Same File',
        used,
        seed: 'same file hash',
      );
      expect(title, matches(RegExp(r'^Same File \S+$')));
      expect(used.add(title), isTrue);
    }
  });

  test('long imports reserve the visible-character budget for decoration', () {
    const glyph = '👩🏽‍🚀';
    final longStem = List.filled(24, glyph).join();
    final names = <String>{};
    for (var i = 0; i < 110; i++) {
      final title = profileMusicTitleWithEmoji(longStem, names, seed: longStem);
      final parts = title.split(' ');
      expect(parts, hasLength(2));
      expect(parts.first.characters.every((c) => c == glyph), isTrue);
      expect(title.characters.length, profileMusicTitleMaxLength);
      expect(names.add(title), isTrue);
    }
    expect(names.any((title) => title.split(' ').last.characters.length == 2),
        isTrue);
  });

  test('emoji uses one separator without rewriting filename spacing', () {
    final first = profileMusicTitleWithEmoji(
      'Dark  Drift  ',
      [],
      seed: 'repeat',
    );
    expect(first, matches(RegExp(r'^Dark  Drift \S+$')));
    final oldTitle = first.replaceFirst('Drift ', 'Drift  ');
    final next = profileMusicTitleWithEmoji('Dark  Drift', [
      oldTitle,
    ], seed: 'repeat');
    expect(next, isNot(first));
    expect(next, matches(RegExp(r'^Dark  Drift \S+$')));
  });

  test(
    'search recovers, rejects fake audio and duplicates, keeps source filename',
    () async {
      http.Response payload(Object value) => http.Response(
        jsonEncode(value),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
      final order = <Uri>[];
      final client = MockClient((req) async {
        final uri = req.url;
        order.add(uri);
        if (uri.path == '/advancedsearch.php') {
          final query = uri.queryParameters['q']!;
          if (query.startsWith('bad')) return http.Response('{', 200);
          return payload({
            'response': {
              'docs': [
                for (final id in ['missing', 'html', 'dup', 'matched'])
                  {'identifier': id, 'title': 'Night Drift Phonk'},
              ],
            },
          });
        }
        final id = uri.pathSegments[1];
        if (uri.path.startsWith('/metadata/')) {
          if (id == 'missing') {
            throw http.ClientException('missing endpoint', uri);
          }
          return payload({
            'result': [
              {
                'name': 'set/Dark #1.mp3',
                'title': 'Chase the Skyline',
                'length': '2:30',
                'size': 450000,
              },
            ],
          });
        }
        if (id == 'html') {
          return http.Response(
            'not audio',
            200,
            headers: {'content-type': 'text/html'},
          );
        }
        final bytes = Uint8List(350000)
          ..setAll(0, [0x49, 0x44, 0x33, id == 'dup' ? 1 : 2]);
        return http.Response.bytes(bytes, 200);
      });
      addTearDown(client.close);

      final match = await findArchiveProfileTrack(
        client,
        queries: ['bad', 'phonk'],
        fingerprint: (bytes) async => '${bytes[3]}',
        containsFingerprint: (fp) => fp == '1',
      );
      expect(match?.identifier, 'matched');
      expect(match?.filename, 'set/Dark #1.mp3');
      expect(match?.fingerprint, '2');
      expect(order.last.pathSegments.last, 'Dark #1.mp3');
    },
  );

  test('no acceptable candidate is not an online result', () async {
    final client = MockClient((_) async => http.Response('offline', 503));
    addTearDown(client.close);
    expect(
      await findArchiveProfileTrack(
        client,
        queries: ['phonk'],
        fingerprint: (_) async => fail('no files downloaded'),
        containsFingerprint: (_) => false,
      ),
      isNull,
    );
  });
}
