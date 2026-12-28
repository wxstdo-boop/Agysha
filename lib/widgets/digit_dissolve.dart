import 'package:material_ui/material_ui.dart';

/// Keep the common glyphs at full opacity, including colons and units.
/// Only two runs are alive, even when a search is interrupted repeatedly.
class DigitDissolve extends StatelessWidget {
  const DigitDissolve({
    super.key,
    required this.from,
    required this.to,
    required this.progress,
    required this.style,
  });
  final String from, to;
  final double progress;
  final TextStyle style;
  @override
  Widget build(BuildContext context) {
    if (from == to || progress >= 1) return Text(to, style: style);
    if (progress <= 0) return Text(from, style: style);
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
                color: i < from.length && i < to.length && from[i] == to[i]
                    ? (incoming ? ink : Colors.transparent)
                    : ink.withValues(alpha: ink.a * (incoming ? t : 1 - t)),
              ),
            ),
        ],
      ),
      style: style,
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
