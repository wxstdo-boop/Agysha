import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'phonk_filter.dart';
import 'profile_music_titles.dart';

typedef ArchiveTrack = ({
  Uint8List bytes,
  String identifier,
  String? title,
  String fingerprint,
});

const _genreSearch = [
  'phonk',
  'hardtekk',
  'hardtek',
  'хардтек',
  'фонк',
  'drift phonk',
  'russian phonk',
  'русский фонк',
  'kordhell',
  'dvrst',
  'lxst cxntury',
  'moondeity',
  'pharmacist',
  'sxmpra',
  'gosteff',
  'brazilian phonk',
  'memphis phonk',
  'phonk bass',
  'night drive phonk',
];

/// Find a short candidate without letting a timeout, malformed response or a
/// duplicated download end the whole search. Caller owns the client.
Future<ArchiveTrack?> findArchiveProfileTrack(
  http.Client client, {
  required Future<String> Function(List<int>) fingerprint,
  required bool Function(String) containsFingerprint,
  Iterable<String>? queries,
  Duration budget = const Duration(seconds: 32),
}) async {
  final clock = Stopwatch()..start();
  final seen = <String>{};
  final shuffled = [..._genreSearch]..shuffle();
  for (final genre in queries ?? shuffled) {
    if (clock.elapsed >= budget) break;
    final search = await _get(
      client,
      Uri.https('archive.org', '/advancedsearch.php', {
        'q': '$genre AND mediatype:audio AND format:(MP3)',
        'fl[]': ['identifier', 'title', 'creator'],
        'sort[]': 'downloads desc',
        'rows': '80',
        'output': 'json',
      }),
      budget - clock.elapsed,
      const Duration(seconds: 6),
    );
    final response = search?['response'];
    final docs = response is Map ? response['docs'] : null;
    if (docs is! List) continue;
    final candidates = docs
        .whereType<Map>()
        .where((d) {
          final id = d['identifier'];
          if (id is! String || !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id)) {
            return false;
          }
          final creator = d['creator'];
          return !seen.contains(id) &&
              acceptsPhonkCandidate(
                d['title']?.toString() ?? '',
                id,
                creator: creator is List
                    ? creator.join(' ')
                    : creator?.toString() ?? '',
              );
        })
        .take(12);
    for (final candidate in candidates) {
      final id = candidate['identifier'] as String;
      if (!seen.add(id) || clock.elapsed >= budget) continue;
      final metadata = await _get(
        client,
        Uri.https('archive.org', '/metadata/$id/files'),
        budget - clock.elapsed,
        const Duration(seconds: 4),
      );
      final files = metadata?['result'] ?? metadata?['files'];
      if (files is! List) continue;
      final paths =
          files.whereType<Map>().where((f) {
            final size = int.tryParse('${f['size']}') ?? 0;
            final length = _seconds('${f['length']}');
            return (f['name']?.toString() ?? '').toLowerCase().endsWith(
                  '.mp3',
                ) &&
                size > 300000 &&
                size < 7000000 &&
                length >= 60 &&
                length <= 420;
          }).toList()..sort((a, b) {
            final kind =
                (looksLikePhonk('${b['name']}') ? 1 : 0) -
                (looksLikePhonk('${a['name']}') ? 1 : 0);
            return kind != 0
                ? kind
                : _seconds(
                    '${b['length']}',
                  ).compareTo(_seconds('${a['length']}'));
          });
      if (paths.isEmpty || paths.length > 3) continue;
      for (final file in paths) {
        final name = file['name'].toString();
        final bytes = await _download(
          client,
          Uri(
            scheme: 'https',
            host: 'archive.org',
            pathSegments: ['download', id, ...name.split('/')],
          ),
          budget - clock.elapsed,
        );
        if (bytes == null) continue;
        final fp = await fingerprint(bytes);
        if (containsFingerprint(fp)) continue;
        return (
          bytes: bytes,
          identifier: id,
          title:
              profileSourceTrackTitle(file['title']?.toString()) ??
              (paths.length == 1
                  ? profileSourceTrackTitle(candidate['title']?.toString())
                  : null) ??
              profileSourceTrackTitle(name.split('/').last),
          fingerprint: fp,
        );
      }
    }
  }
  return null;
}

double _seconds(String s) {
  final number = double.tryParse(s);
  if (number != null) return number;
  final parts = s.split(':');
  if (parts.length < 2 || parts.length > 3) return 0;
  var seconds = 0.0;
  for (final part in parts) {
    final value = double.tryParse(part);
    if (value == null || value < 0) return 0;
    seconds = seconds * 60 + value;
  }
  return seconds;
}

Future<Map?> _get(
  http.Client client,
  Uri uri,
  Duration remaining,
  Duration cap,
) async {
  if (remaining <= Duration.zero) return null;
  try {
    final result = await client
        .get(uri)
        .timeout(remaining < cap ? remaining : cap);
    if (result.statusCode != 200) return null;
    final decoded = jsonDecode(utf8.decode(result.bodyBytes));
    return decoded is Map ? decoded : null;
  } on Exception {
    return null;
  }
}

Future<Uint8List?> _download(
  http.Client client,
  Uri uri,
  Duration remaining,
) async {
  const cap = Duration(seconds: 14);
  if (remaining <= Duration.zero) return null;
  final clock = Stopwatch()..start();
  final timeout = remaining < cap ? remaining : cap;
  try {
    final response = await client
        .send(http.Request('GET', uri))
        .timeout(timeout);
    if (response.statusCode != 200 ||
        (response.contentLength ?? 0) > 7000000 ||
        (response.headers['content-type'] ?? '').startsWith('text/')) {
      // Cancel without reading a remote error body.
      await response.stream.listen(null).cancel();
      return null;
    }
    final result = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      timeout - clock.elapsed,
    )) {
      if (clock.elapsed >= timeout || result.length + chunk.length > 7000000) {
        return null;
      }
      result.add(chunk);
    }
    if (result.length < 200000) return null;
    final bytes = result.takeBytes();
    // ID3 tag or MPEG sync; an HTML error page must not become a track.
    if (!(bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) &&
        !(bytes[0] == 0xff && (bytes[1] & 0xe0) == 0xe0)) {
      return null;
    }
    return bytes;
  } on Exception {
    return null;
  }
}
