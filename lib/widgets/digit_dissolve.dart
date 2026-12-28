import 'package:material_ui/material_ui.dart';

import 'tilt_surface.dart';

/// Keep the common glyphs at full opacity, including colons and units.
/// Only two runs are alive, even when a search is interrupted repeatedly.
class DigitDissolve extends StatelessWidget {
  const DigitDissolve({
    super.key,
    required this.from,
    required this.to,
    required this.progress,
    required this.style,
    this.digitWidth,
  });
  final String from, to;
  final double progress;
  final TextStyle style;
  final double? digitWidth;
  @override
  Widget build(BuildContext context) {
    final steady = from == to || progress == 0 || progress == 1;
    // The label ends in one space. Widen it by half the unused digit
    // cells, keeping both captions centred in the same three-digit slot.
    TextStyle spaced(String value) {
      if (digitWidth == null) return style;
      final n = value.length - value.lastIndexOf(' ') - 1;
      return style.copyWith(wordSpacing: (3 - n).clamp(0, 2) * digitWidth! / 2);
    }

    if (steady) {
      final value = progress == 0 ? from : to;
      final label = Text(value, style: spaced(value), maxLines: 1);
      return digitWidth == null ? label : TiltLabel(stable: true, child: label);
    }
    final ink =
        style.color ??
        DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onSurface;
    final t = Curves.easeInOutSine.transform(progress);
    Widget run(String value, bool incoming) => Text.rich(
      TextSpan(
        children: [
          for (int i = 0; i < value.length; i++)
            TextSpan(
              text: value[i],
              style: TextStyle(
                color:
                    i < from.length &&
                        i < to.length &&
                        from[i] == to[i] &&
                        (from.length == to.length ||
                            i <= value.lastIndexOf(' '))
                    ? (incoming ? ink : Colors.transparent)
                    : ink.withValues(alpha: ink.a * (incoming ? t : 1 - t)),
              ),
            ),
        ],
      ),
      style: spaced(value),
      maxLines: 1,
    );
    return Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        ExcludeSemantics(child: run(from, false)),
        run(to, true),
      ],
    );
  }
}
