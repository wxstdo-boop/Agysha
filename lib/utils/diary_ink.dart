import 'package:material_ui/material_ui.dart';
import 'italic_controller.dart';

/// Sorted non-overlapping UTF-16 ranges, shared by the editor and reader.
/// A full-length diary needs only one pair for a fully italic paragraph.
class DiaryInk extends ItalicController {
  DiaryInk(String initial, List<TextRange> ranges)
    : _ranges = ranges,
      super(text: initial);

  List<TextRange> _ranges;
  List<TextRange> get ranges => _ranges;

  @override
  TextStyle atOffset(TextStyle base, int offset) {
    var lo = 0, hi = _ranges.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_ranges[mid].end <= offset) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo < _ranges.length && _ranges[lo].start <= offset
        ? base.copyWith(fontStyle: FontStyle.italic)
        : base;
  }

  void _replace(int start, int end, int length, bool italic) {
    final result = <TextRange>[];
    void add(int a, int b) {
      if (a >= b) return;
      if (result.isNotEmpty && result.last.end == a) {
        a = result.removeLast().start;
      }
      result.add(TextRange(start: a, end: b));
    }

    for (final r in _ranges) {
      if (r.start >= start) break;
      add(r.start, r.end.clamp(0, start));
    }
    if (italic) add(start, start + length);
    final shift = start + length - end;
    for (final r in _ranges) {
      if (r.end <= end) continue;
      add((r.start < end ? end : r.start) + shift, r.end + shift);
    }
    _ranges = List.unmodifiable(result);
    revision++;
  }

  @override
  void toggleItalic() {
    final s = selection;
    if (!s.isValid || s.isCollapsed || s.end > text.length) return;
    final remove = _ranges.any((r) => r.start <= s.start && r.end >= s.end);
    _replace(s.start, s.end, s.end - s.start, !remove);
    notifyListeners();
  }

  @override
  set value(TextEditingValue next) {
    final old = text, updated = next.text;
    if (old != updated && _ranges.isNotEmpty) {
      var start = 0, end = old.length, tail = updated.length;
      final cursor = next.selection.isValid ? next.selection.end : tail;
      while (start < end &&
          start < tail &&
          start < cursor &&
          old.codeUnitAt(start) == updated.codeUnitAt(start)) {
        start++;
      }
      while (end > start &&
          tail > start &&
          old.codeUnitAt(end - 1) == updated.codeUnitAt(tail - 1)) {
        end--;
        tail--;
      }
      final extend = _ranges.any(
        (r) =>
            r.start <= start &&
            r.end >= end &&
            (end > start || (r.start < start && start < r.end)),
      );
      _replace(start, end, tail - start, extend);
    }
    super.value = next;
  }

  static List<TextRange> slice(List<TextRange> ranges, int start, int length) {
    final end = start + length;
    return List.unmodifiable([
      for (final r in ranges)
        if (length > 0 && r.end > start && r.start < end)
          TextRange(
            start: r.start.clamp(start, end) - start,
            end: r.end.clamp(start, end) - start,
          ),
    ]);
  }

  static TextSpan span(String text, TextStyle? style, List<TextRange> ranges) {
    if (ranges.isEmpty) return TextSpan(text: text, style: style);
    final parts = <TextSpan>[];
    var offset = 0;
    for (final r in ranges) {
      if (r.start >= text.length) break;
      if (offset < r.start) {
        parts.add(TextSpan(text: text.substring(offset, r.start)));
      }
      offset = r.end.clamp(r.start, text.length);
      parts.add(
        TextSpan(
          text: text.substring(r.start, offset),
          style: const TextStyle(fontStyle: FontStyle.italic),
        ),
      );
    }
    if (offset < text.length) parts.add(TextSpan(text: text.substring(offset)));
    return TextSpan(style: style, children: parts);
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) => span(text, style, _ranges);
}
