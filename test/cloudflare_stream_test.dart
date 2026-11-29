import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/utils/cf_stream.dart';

/// Поток Cloudflare-плейграунда приходит склейкой JSON-объектов, и кадр
/// WebSocket может разрезать объект пополам. Ошибка разбора проявляется не
/// исключением, а пустым ответом Ады — поэтому проверяем именно склейку.
void main() {
  group('Поток Cloudflare-плейграунда', () {
    test('берёт только текст и выбрасывает черновики модели', () {
      const chunk = '{"type":"start"}{"type":"reasoning-delta","delta":"думаю"}'
          '{"type":"text-delta","delta":"Привет"}{"type":"text-delta","delta":", друг"}'
          '{"type":"finish"}';
      final parsed = parseCloudflarePlaygroundStream(chunk);
      expect(parsed.text, 'Привет, друг');
      expect(parsed.rest, isEmpty);
    });

    test('объект, разрезанный кадром, доезжает целиком', () {
      const first = '{"type":"text-delta","del';
      final cut = parseCloudflarePlaygroundStream(first);
      expect(cut.text, isEmpty);
      expect(cut.rest, first);

      final second = parseCloudflarePlaygroundStream(
        '${cut.rest}ta":"кусок один"}',
      );
      expect(second.text, 'кусок один');
      expect(second.rest, isEmpty);
    });

    test('кириллица на стыке кадров не теряется', () {
      const head = '{"type":"text-delta","delta":"начни с ';
      const tail = 'малого"}';
      final restored = parseCloudflarePlaygroundStream(
        '${parseCloudflarePlaygroundStream(head).rest}$tail',
      );
      expect(restored.text, 'начни с малого');
    });

    test('фигурные скобки внутри текста не рвут объект', () {
      const chunk = '{"type":"text-delta","delta":"это {не} конец"}';
      final parsed = parseCloudflarePlaygroundStream(chunk);
      expect(parsed.text, 'это {не} конец');
      expect(parsed.rest, isEmpty);
    });

    test('событие ошибки текстом не считается', () {
      final parsed = parseCloudflarePlaygroundStream(
        '{"type":"error","message":"boom"}',
      );
      expect(parsed.text, isEmpty);
      expect(parsed.rest, isEmpty);
    });
  });
}
