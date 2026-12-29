import 'package:material_ui/material_ui.dart';

const adaChatTurnDuration = Duration(milliseconds: 520);

/// Общий переход сообщения и индикатора: меняет высоту без перерисовки текста.
class AdaChatReveal extends StatelessWidget {
  const AdaChatReveal({
    super.key,
    required this.visible,
    this.enter = true,
    required this.child,
    this.onEnd,
  });
  final VoidCallback? onEnd;

  final bool visible;
  final bool enter;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: enter ? 0.0 : 1.0, end: visible ? 1.0 : 0.0),
    duration: adaChatTurnDuration,
    onEnd: onEnd,
    curve: Curves.easeInOutCubic,
    child: RepaintBoundary(child: child),
    builder: (context, progress, child) => ClipRect(
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: progress,
        child: ExcludeSemantics(
          excluding: !visible || progress == 0,
          child: Opacity(
            opacity: visible
                ? const Interval(
                    .34,
                    1,
                    curve: Curves.easeInOutSine,
                  ).transform(progress)
                : const Interval(
                    .5,
                    1,
                    curve: Curves.easeOutSine,
                  ).transform(progress),
            child: child,
          ),
        ),
      ),
    ),
  );
}
