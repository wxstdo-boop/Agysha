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
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 790);
    return AnimatedSize(
      // Длинный заголовок на 3–6 строк меняет высоту заметно сильнее
      // короткого; 280 мс на таком перепаде читались как рывок. Мягкая
      // кривая и запас времени дают строке «перетечь» без скачка.
      duration: duration,
      curve: Curves.easeInOutSine,
      alignment: Alignment.topCenter,
      child: LayoutBuilder(
        builder: (_, bounds) => row(
          StrikeTitleSpace(
            width: bounds.maxWidth,
            actionHeight: actionHeight,
            leading: leading,
            child: CardTextChange(
              text: (title as AnimatedStrikeText).text,
              resize: false,
              child: title,
            ),
          ),
          CrossAxisAlignment.start,
        ),
      ),
    );
  }
}

/// Only the incoming text determines layout. Old paragraphs fade above it
/// without contributing their height or rebuilding the surrounding actions.
class CardTextChange extends StatelessWidget {
  const CardTextChange({
    super.key,
    required this.text,
    required this.child,
    this.resize = true,
  });
  final String text;
  final Widget child;
  final bool resize;
  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 790);
    final content = AnimatedSwitcher(
      duration: duration,
      reverseDuration: duration,
      switchInCurve: Curves.easeInOutSine,
      switchOutCurve: Curves.easeInOutSine,
      layoutBuilder: (current, old) => Stack(
        alignment: AlignmentDirectional.topStart,
        // The wrapped tail can extend under the leading action. Clipping it
        // while a taller outgoing child exists makes the left edge pop in.
        clipBehavior: Clip.none,
        fit: StackFit.passthrough,
        children: [
          for (final fading in old.skip(old.length > 1 ? old.length - 1 : 0))
            Positioned(
              key: fading.key,
              left: 0,
              right: 0,
              top: 0,
              child: ExcludeSemantics(child: IgnorePointer(child: fading)),
            ),
          ?current,
        ],
      ),
      child: KeyedSubtree(key: ValueKey(text), child: child),
    );
    if (!resize) return content;
    return AnimatedSize(
      duration: duration,
      curve: Curves.easeInOutSine,
      alignment: AlignmentDirectional.topStart,
      child: content,
    );
  }
}
