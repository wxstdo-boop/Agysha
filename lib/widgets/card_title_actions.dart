import 'package:material_ui/material_ui.dart';

import '../utils/markdown_text.dart';

/// Keep short titles and controls in one row. For a longer title, give every
/// line the full width and place the controls below instead of reserving an
/// empty action column beside the whole paragraph.
class CardTitleActions extends StatelessWidget {
  const CardTitleActions({
    super.key,
    required this.text,
    required this.style,
    required this.title,
    required this.actions,
    required this.actionWidth,
    this.leading = false,
    this.gap = 6,
  });

  final String text;
  final TextStyle style;
  final Widget title;
  final Widget actions;
  final double actionWidth;
  final bool leading;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter =
            TextPainter(
              text: parseMarkdownSpans(text, style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            )..layout(
              maxWidth: (constraints.maxWidth - actionWidth - gap).clamp(
                0.0,
                double.infinity,
              ),
            );
        final stack = painter.didExceedMaxLines;
        painter.dispose();
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title,
              SizedBox(height: gap),
              Align(
                alignment: leading
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                child: actions,
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leading) ...[actions, SizedBox(width: gap)],
            Expanded(child: title),
            if (!leading) ...[SizedBox(width: gap), actions],
          ],
        );
      },
    );
  }
}
