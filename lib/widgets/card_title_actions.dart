import 'package:material_ui/material_ui.dart';

/// Keeps controls in their usual position alongside the title. Only the
/// actual action width and the gap are reserved; the title takes everything
/// else and wraps without ever painting over the actions.
class CardTitleActions extends StatelessWidget {
  const CardTitleActions({
    super.key,
    required this.title,
    required this.actions,
    this.leading = false,
    this.gap = 4,
    this.crossAxisAlignment = CrossAxisAlignment.start,
  });

  final Widget title;
  final Widget actions;
  final bool leading;
  final double gap;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: crossAxisAlignment,
    children: [
      if (leading) ...[actions, SizedBox(width: gap)],
      Expanded(child: title),
      if (!leading) ...[SizedBox(width: gap), actions],
    ],
  );
}
