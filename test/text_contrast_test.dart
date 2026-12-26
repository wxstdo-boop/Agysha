import 'package:agysha/utils/design_tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final brightness in Brightness.values) {
    test('Подписи проверок при слабом контрасте, $brightness', () {
      final base = ColorScheme.fromSeed(
        seedColor: Colors.red,
        brightness: brightness,
      );
      final card = base.surfaceContainerLow;
      final scheme = base.copyWith(
        primary: card,
        onPrimary: card,
        onSurfaceVariant: card,
        onSurface: card.withValues(alpha: .3),
      );
      for (final ink in [
        scheme.cardAccentInk,
        scheme.cardDetailInk,
        scheme.glassCardTitle,
        scheme.readableInk(scheme.onPrimary, scheme.primary),
      ]) {
        final a = Color.alphaBlend(ink, card).computeLuminance();
        final b = card.computeLuminance();
        expect(
          (a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05)),
          greaterThanOrEqualTo(4.5),
        );
      }
      expect(base.readableInk(base.onSurface, card), base.onSurface);
    });
  }
}
