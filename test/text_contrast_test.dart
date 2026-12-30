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
      final source = LabelInk.from(base);
      final destination = LabelInk.from(ColorScheme.fromSeed(
        seedColor: Colors.blue,
        brightness: brightness == Brightness.dark ? Brightness.light : Brightness.dark,
      ));
      for (final t in [.49, .5, .51]) {
        final ink = source.lerp(destination, t);
        expect(ink.detail, Color.lerp(source.detail, destination.detail, t));
        expect(ink.alarm, Color.lerp(source.alarm, destination.alarm, t));
      }
      expect(base.readableInk(base.onSurface, card), base.onSurface);
    });
  }
}
