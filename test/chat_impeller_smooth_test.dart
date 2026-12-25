import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Под Impeller каждый кадр анимации заново растеризует всё, что попало в
/// слой. Пузырь с текстом, тенью и разметкой — дорогая картинка, поэтому
/// проявление сообщения обязано смешивать ГОТОВУЮ текстуру, а не
/// перерисовывать текст на каждом кадре: иначе вход в чат на телефоне
/// читается «тормозным».
void main() {
  String read(String path) {
    final f = File(path);
    expect(
      f.existsSync(),
      isTrue,
      reason: '$path не найден — тест не из корня',
    );
    return f.readAsStringSync();
  }

  test('проявление сообщения смешивает готовую текстуру', () {
    for (final file in ['ai_guide_bubbles', 'ai_guide_floating']) {
      final bubbles = read('lib/widgets/$file.dart');
      final args = RegExp(r'AdaChatReveal\(([^()]*)\)')
          .allMatches(bubbles)
          .map((match) => match[1]!)
          .where((args) => args.contains('child: bubble'));
      expect(args, hasLength(1));
      expect(args.single, contains('visible: true'));
      expect(args.single, contains('onEnd: onRevealed'));
    }
    final reveal = read('lib/widgets/ada_chat_reveal.dart');
    expect(
      reveal,
      contains('child: RepaintBoundary(child: child),'),
      reason: 'Impeller должен использовать готовую текстуру на каждом кадре',
    );
    final start = reveal.indexOf('builder: (context, progress, child)');
    expect(start, greaterThanOrEqualTo(0));
    final frame = reveal.substring(start);
    expect(frame, contains('ClipRect('));
    expect(frame, contains('heightFactor: progress'));
    expect(
      frame,
      contains('Opacity(opacity: progress, child: child)'),
      reason: 'прозрачность применяется снаружи готовой текстуры',
    );
  });

  test('лента чата не растеризуется заново ради затухания подсказки', () {
    final src = read('lib/widgets/ai_guide.dart');
    expect(
      src.contains('RepaintBoundary('),
      isTrue,
      reason: 'лента должна быть изолирована от общего слоя листа',
    );
    expect(
      src.contains('ListView.builder('),
      isTrue,
      reason: 'лента обязана строиться лениво, а не целиком',
    );
  });
}
