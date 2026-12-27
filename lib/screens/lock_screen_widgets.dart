part of 'lock_screen.dart';

List<Widget> _kidFrostedEdges(ColorScheme cs, bool isDark) {
  final tint = isDark ? cs.surfaceContainerLow : cs.surface;
  Widget edge({required bool left}) => Positioned(
    left: left ? 0 : null,
    right: left ? null : 0,
    top: 0,
    bottom: 0,
    child: Container(
      width: 56,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: left ? Alignment.centerLeft : Alignment.centerRight,
          end: left ? Alignment.centerRight : Alignment.centerLeft,
          colors: [
            tint.withValues(alpha: 0.55),
            tint.withValues(alpha: 0.20),
            tint.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.5, 1.0],
        ),
      ),
    ),
  );
  return [edge(left: true), edge(left: false)];
}
