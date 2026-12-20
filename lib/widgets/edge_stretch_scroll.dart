import 'package:material_ui/material_ui.dart';

/// Вертикальные списки разделов: край натягивается, как в сетке значков.
/// Глобальное поведение приложения — BouncingScrollPhysics, а на Android
/// растяжение рисует только StretchingOverscrollIndicator с clamping-физикой.
/// Явная физика списка (`AlwaysScrollableScrollPhysics`) применится поверх
/// этой и получит clamping в качестве родителя.
class EdgeStretchScrollBehavior extends MaterialScrollBehavior {
  const EdgeStretchScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final horizontal =
        details.direction == AxisDirection.left ||
        details.direction == AxisDirection.right;
    if (horizontal) return child;
    return StretchingOverscrollIndicator(
      axisDirection: details.direction,
      clipBehavior: details.decorationClipBehavior ?? Clip.hardEdge,
      child: child,
    );
  }
}

/// RefreshIndicator на верхнем крае зовёт `disallowIndicator()` у натяжения:
/// жест превращался только в крутящийся индикатор обновления, и натяжения в
/// верху не было. Этот слушатель гасит служебное уведомление до
/// RefreshIndicator, не трогая обычные ScrollNotification: pull-to-refresh
/// продолжает работать, и натяжение рисуется на обоих краях.
class EdgeStretchPullGuard extends StatelessWidget {
  const EdgeStretchPullGuard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<OverscrollIndicatorNotification>(
      onNotification: (_) => true,
      child: child,
    );
  }
}
