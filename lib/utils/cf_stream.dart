import 'dart:convert';

/// Разбор ответа Cloudflare-плейграунда.
///
/// Он отдаёт не SSE и не один JSON, а склеенный поток событий AI SDK:
/// `{"type":"reasoning-delta",…}{"type":"text-delta","delta":"При"}{"type":"text-delta",…}`.
/// Кадр WebSocket при этом может разрезать объект пополам, поэтому разбор
/// всегда возвращает остаток, который нужно доклеить к следующему кадру.
/// Берём только `text-delta`: `reasoning-delta` — черновики модели, их Ада
/// показывать не должна.
({String text, String rest}) parseCloudflarePlaygroundStream(String pending) {
  final text = StringBuffer();
  var start = 0;
  while (true) {
    start = _skipSpace(pending, start);
    if (start >= pending.length) {
      start = pending.length;
      break;
    }
    final end = _objectEnd(pending, start);
    // Объект не закрылся: кадр разрезал его — ждём продолжение.
    if (end < 0) break;
    try {
      final decoded = jsonDecode(pending.substring(start, end));
      if (decoded is Map && decoded['type'] == 'text-delta') {
        final delta = decoded['delta'];
        if (delta is String) text.write(delta);
      }
    } catch (_) {
      // Битый кусок без шансов на продолжение — просто пропускаем его.
    }
    start = end;
  }
  return (text: text.toString(), rest: pending.substring(start));
}

int _skipSpace(String s, int from) {
  var i = from;
  while (i < s.length) {
    final c = s[i];
    if (c != ' ' && c != '\n' && c != '\r' && c != '\t') break;
    i++;
  }
  return i;
}

/// Индекс сразу после закрывающей скобки первого объекта, либо -1.
int _objectEnd(String s, int start) {
  if (s[start] != '{') return -1;
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < s.length; i++) {
    final c = s[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (c == r'\') {
        escaped = true;
      } else if (c == '"') {
        inString = false;
      }
      continue;
    }
    if (c == '"') {
      inString = true;
    } else if (c == '{' || c == '[') {
      depth++;
    } else if (c == '}' || c == ']') {
      depth--;
      if (depth == 0) return i + 1;
    }
  }
  return -1;
}
