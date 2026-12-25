import 'package:material_ui/material_ui.dart';

const adaChatTurnDuration = Duration(milliseconds: 520);

/// Общий переход сообщения и индикатора: меняет высоту без перерисовки текста.
class AdaChatReveal extends StatelessWidget {
  const AdaChatReveal({
    super.key,
    required this.visible,
    required this.child,
    this.onEnd,
  });
  final VoidCallback? onEnd;

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0.0, end: visible ? 1.0 : 0.0),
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
          child: Opacity(opacity: progress, child: child),
        ),
      ),
    ),
  );
}
