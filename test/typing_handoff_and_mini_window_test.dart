import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Регрессы батча «Ада / мини-окно»: индикатор «Сочиняю…» не исчезает
/// кадром (лента не прыгает), плашка ошибки всегда на одном поднятом месте,
/// а в мини-окне нет жёлтых двойных подчёркиваний отладочного стиля.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('«Сочиняю…» сворачивает высоту, а не пропадает кадром', () {
    final reveal = read('lib/widgets/ada_chat_reveal.dart');
    expect(reveal, contains('heightFactor: progress'));
    final chat = read('lib/widgets/ai_guide.dart');
    expect(chat, contains('visible: !_typingFade'));
    final handoff = chat.indexOf('_typingFade = true;');
    final reply = chat.indexOf('_pushMessage(result)', handoff);
    final wait = chat.indexOf('adaChatTurnDuration', reply);
    final remove = chat.indexOf('_busy = false;', wait);
    expect(handoff, greaterThanOrEqualTo(0));
    expect(reply, greaterThan(handoff));
    expect(wait, greaterThan(reply));
    expect(remove, greaterThan(wait));

    final floating = read('lib/widgets/ai_guide_floating.dart');
    expect(floating, contains('heightFactor: fade'));
    expect(floating, contains('_typingFade ? 0.0 : 1.0'));
  });

  test('плашка ошибки не въезжает снизу, а растёт по высоте', () {
    final src = read('lib/widgets/ai_guide_bubbles.dart');
    expect(src.contains('AnimatedSize('), isTrue);
    expect(
      src.contains('Offset(0, 8 * (1 - t))'),
      isFalse,
      reason: 'сдвиг снизу заставлял плашку «подниматься» при повторе',
    );
    expect(src.contains('alignment: Alignment.bottomCenter'), isTrue);
  });

  test('мини-окно: Material-обёртка (без жёлтых подчёркиваний) и мельче', () {
    final src = read('lib/widgets/ai_guide_floating.dart');
    expect(src.contains('type: MaterialType.transparency'), isTrue);
    expect(src.contains('static const double _expandedHeight = 100;'), isTrue);
    expect(src.contains('(screenWidth * 0.31).clamp(116.0, 138.0)'), isTrue);
    // Контент меняется в середине морфа, а не в первом кадре.
    expect(src.contains('final shownCollapsed = mt > 0.5;'), isTrue);
  });

  test('быстрое стирание: призрак живёт ещё короче', () {
    final src = read('lib/widgets/smooth_typing.dart');
    expect(
      double.parse(RegExp(r'ghostLife = rapid \? math.min\(([\d.]+), _eraseDur\)')
          .firstMatch(src)!.group(1)!),
      inInclusiveRange(.05, .11),
    );
  });
}
