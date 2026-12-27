import 'package:material_ui/material_ui.dart';

import 'animated_strike_text.dart';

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
    this.actionHeight = 28,
    this.crossAxisAlignment = CrossAxisAlignment.start,
  });

  final Widget title;
  final Widget actions;
  final bool leading;
  final double gap;
  final CrossAxisAlignment crossAxisAlignment;

  // The action column occupies only the first one or two lines. Measure
  // its width through Row so an optional reminder or theme density is
  // accounted for without guessing its size.
  final double actionHeight;

  @override
  Widget build(BuildContext context) {
    Widget row(Widget content, CrossAxisAlignment alignment) => Row(
      crossAxisAlignment: alignment,
      children: [
        if (leading) ...[actions, SizedBox(width: gap)],
        Expanded(child: content),
        if (!leading) ...[SizedBox(width: gap), actions],
      ],
    );
    if (title is! AnimatedStrikeText) return row(title, crossAxisAlignment);
    return AnimatedSize(
      // Длинный заголовок на 3–6 строк меняет высоту заметно сильнее
      // короткого; 280 мс на таком перепаде читались как рывок. Мягкая
      // кривая и запас времени дают строке «перетечь» без скачка.
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.topCenter,
      child: LayoutBuilder(
        builder: (_, bounds) => row(
          StrikeTitleSpace(
            width: bounds.maxWidth,
            actionHeight: actionHeight,
            leading: leading,
            child: title,
          ),
          CrossAxisAlignment.start,
        ),
      ),
    );
  }
}
