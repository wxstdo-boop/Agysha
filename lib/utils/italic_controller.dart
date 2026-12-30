import 'package:material_ui/material_ui.dart';
import 'glyph_styling.dart';

/// Formatting lives beside the UTF-16 offsets used by EditableText. A selection
/// must never inject punctuation into a number, profile name or API key.
class ItalicController extends TextEditingController implements GlyphStyling {
  ItalicController({super.text});
  Set<int> _italic = {};
  int revision = 0;

  void toggleItalic() {
    final range = selection;
    if (!range.isValid || range.isCollapsed || range.end > text.length) return;
    final offsets = Iterable.generate(
      range.end - range.start,
      (i) => range.start + i,
    );
    if (offsets.every(_italic.contains)) {
      _italic.removeAll(offsets);
    } else {
      _italic.addAll(offsets);
    }
    revision++;
    notifyListeners();
  }

  @override
  set value(TextEditingValue next) {
    final old = text;
    final updated = next.text;
    if (_italic.isNotEmpty && old != updated) {
      var start = 0;
      final cursor = next.selection.isValid
          ? next.selection.end
          : updated.length;
      while (start < old.length &&
          start < cursor &&
          start < updated.length &&
          old.codeUnitAt(start) == updated.codeUnitAt(start)) {
        start++;
      }
      var end = old.length;
      var tail = updated.length;
      while (end > start &&
          tail > start &&
          old.codeUnitAt(end - 1) == updated.codeUnitAt(tail - 1)) {
        end--;
        tail--;
      }
      final extend =
          _italic.contains(start) &&
          (_italic.contains(start - 1) || end > start);
      _italic = {
        for (final i in _italic)
          if (i < start) i else if (i >= end) i + tail - end,
        if (extend)
          for (var i = start; i < tail; i++) i,
      };
      revision++;
    }
    super.value = next;
  }

  String get markdownText {
    if (_italic.isEmpty) return text;
    final result = StringBuffer();
    var open = false;
    for (var i = 0; i < text.length; i++) {
      if (_italic.contains(i) != open) {
        result.write('*');
        open = !open;
      }
      result.writeCharCode(text.codeUnitAt(i));
    }
    if (open) result.write('*');
    return result.toString();
  }

  @override
  TextStyle styleForGlyph(TextStyle base, String glyph) => base;

  TextStyle atOffset(TextStyle base, int offset) => _italic.contains(offset)
      ? base.copyWith(fontStyle: FontStyle.italic)
      : base;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? const TextStyle();
    final runs = <InlineSpan>[];
    var start = 0;
    TextStyle? last;
    var i = 0;
    for (final glyph in text.characters) {
      final current = atOffset(styleForGlyph(base, glyph), i);
      if (current != last) {
        if (i > start) {
          runs.add(TextSpan(text: text.substring(start, i), style: last));
        }
        last = current;
        start = i;
      }
      i += glyph.length;
    }
    if (start < text.length) {
      runs.add(TextSpan(text: text.substring(start), style: last));
    }
    return TextSpan(style: base, children: runs);
  }
}
