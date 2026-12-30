import 'package:material_ui/material_ui.dart';

// Match whole graphemes, including flags, skin tones, keycaps and ZWJ families.
// The display font can have monochrome placeholders for these code points.
final _emoji = RegExp(
  r'[\u{1F000}-\u{1FAFF}\u2600-\u27BF\u20E3\uFE0F]',
  unicode: true,
);

TextStyle nameGlyphStyle(TextStyle base, String glyph) {
  if (!_emoji.hasMatch(glyph)) return base;
  return base.copyWith(
    fontFamily: 'Noto Color Emoji',
    fontFamilyFallback: const ['Apple Color Emoji', 'Segoe UI Emoji'],
    fontStyle: FontStyle.normal,
    fontWeight: FontWeight.normal,
    letterSpacing: 0,
    fontFeatures: const [],
  );
}

TextSpan nameSpan(String name, TextStyle style) {
  if (!_emoji.hasMatch(name)) return TextSpan(text: name, style: style);
  final children = <TextSpan>[];
  var start = 0;
  var offset = 0;
  for (final glyph in name.characters) {
    final end = offset + glyph.length;
    final run = nameGlyphStyle(style, glyph);
    if (!identical(run, style)) {
      if (start < offset) {
        children.add(TextSpan(text: name.substring(start, offset)));
      }
      children.add(TextSpan(text: glyph, style: run));
      start = end;
    }
    offset = end;
  }
  if (start < offset) children.add(TextSpan(text: name.substring(start)));
  return TextSpan(style: style, children: children);
}
