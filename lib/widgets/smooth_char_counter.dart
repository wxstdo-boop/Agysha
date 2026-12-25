import 'package:material_ui/material_ui.dart';
import '../utils/motion_prefs.dart';
import 'rolling_counter.dart';

/// Плавный счётчик символов для TextField (buildCounter): цифры мягко
/// сменяются при вводе вместо резкого «0/150 → 1/150». Единый стиль для
/// всех полей приложения.
class SmoothCharCounter extends StatelessWidget {
  final int currentLength;
  final int? maxLength;
  final bool isFocused;

  const SmoothCharCounter({
    super.key,
    required this.currentLength,
    required this.isFocused,
    this.maxLength,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final limit = maxLength;
    final fraction = limit == null || limit <= 0 ? 0.0 : currentLength / limit;
    final normal = scheme.onSurfaceVariant.withValues(alpha: .8);
    final warning = Color.lerp(
      normal,
      scheme.primary,
      Curves.easeInOutSine.transform(((fraction - .75) / .23).clamp(0.0, 1.0)),
    )!;
    final reduce =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 260);
    final digits = (limit ?? 99999).toString().length;
    return Semantics(
      label: limit == null ? '$currentLength' : '$currentLength/$limit',
      excludeSemantics: true,
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: fraction >= 1 ? scheme.error : warning),
        duration: duration,
        curve: Curves.easeInOutSine,
        builder: (_, color, _) {
          final style = TextStyle(
            fontSize: 12,
            height: 1.15,
            fontWeight: FontWeight.w600,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          );
          return Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: TextDirection.ltr,
            children: [
              AnimatedCounter(
                value: currentLength.toDouble(),
                sample: '8' * digits,
                alignment: Alignment.centerRight,
                style: style,
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 185),
                curve: Curves.easeOutCubic,
              ),
              if (limit != null) Text('/$limit', style: style, maxLines: 1),
            ],
          );
        },
      ),
    );
  }
}

/// Готовый [InputCounterWidgetBuilder] — передаётся в `buildCounter:`
/// у TextField. Везде счётчики меняются одинаково плавно.
InputCounterWidgetBuilder smoothCharCounterBuilder =
    (
      context, {
      required int currentLength,
      required bool isFocused,
      int? maxLength,
    }) {
      return SmoothCharCounter(
        currentLength: currentLength,
        isFocused: isFocused,
        maxLength: maxLength,
      );
    };
