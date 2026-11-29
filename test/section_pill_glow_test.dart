import 'package:agysha/widgets/section_pill.dart';
import 'package:flutter_test/flutter_test.dart';

/// Подсветка подписи раздела — ровно одна на кадр.
///
/// Раньше «своё» считалось долей близости к позиции карусели, и в середине
/// пути горели сразу два соседа: владелец держал палец на таблетке, листал —
/// и видел две подсвеченные подписи одновременно.
void main() {
  test('в середине пути горит только ближайший раздел', () {
    for (final page in const [0.5, 1.5, 2.5, 3.5, 0.51, 1.49, 2.9]) {
      final lit = [
        for (var i = 0; i < 4; i++) sectionPillGlow(page, i, 4),
      ];
      expect(
        lit.where((v) => v >= 0.99).length,
        1,
        reason: 'при page=$page подсвечен ровно один раздел, а не два',
      );
      expect(
        lit.indexWhere((v) => v >= 0.99),
        page.clamp(0.0, 3.0).round(),
        reason: 'горит именно ближайший раздел',
      );
    }
  });

  test('на целом разделе горит только он', () {
    for (var page = 0; page < 4; page++) {
      final lit = [
        for (var i = 0; i < 4; i++) sectionPillGlow(page.toDouble(), i, 4),
      ];
      expect(lit[page], 1.0);
      expect(lit.where((v) => v > 0).length, 1);
    }
  });

  test('в единственном разделе подпись всегда активна', () {
    expect(sectionPillGlow(0, 0, 1), 1.0);
    expect(sectionPillGlow(0.7, 0, 1), 1.0);
  });

  test('позиция карусели ещё не посчитана — активен первый раздел', () {
    expect(sectionPillGlow(double.nan, 0, 3), 1.0);
    expect(sectionPillGlow(double.infinity, 1, 3), 0.0);
  });
}
