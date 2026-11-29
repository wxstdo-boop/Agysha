import 'package:material_ui/material_ui.dart';

import '../services/ai_guide_service.dart';

/// Горячий стрик общения с Адой: только цифра (без «дней подряд»), фон —
/// фирменный градиент ПОД ТЕМУ (а не оранжевый). Показывается только
/// когда стрик > 0; рост числа при новом дне анимируется плавно.
///
/// Капсула НЕ нажимается: отклик на касание в Аде рисует общий слой
/// AdaTapRipple, а у стрика нет ни тапа, ни раскрытия расшифровки —
/// владелец попросил убрать это полностью.
class HotStreakPill extends StatelessWidget {
  const HotStreakPill({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder<int>(
      valueListenable: AiGuideService.adaStreak,
      builder: (context, n, _) {
        // Таблетка НЕ пересоздаётся при смене числа: раньше каждая новая
        // цифра подменяла всю капсулу целиком (AnimatedSwitcher снаружи), и
        // стрик «перещёлкивался». Теперь ширина капсулы едет плавно, а внутри
        // вертикально прокручивается только число — фон и огонёк неподвижны.
        return AnimatedSize(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          alignment: Alignment.centerRight,
          clipBehavior: Clip.none,
          child: n <= 0
              ? const SizedBox.shrink()
              : Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        cs.primary,
                        Color.lerp(cs.primary, cs.tertiary, 0.45)!,
                      ],
                    ),
                    borderRadius: const BorderRadius.all(Radius.circular(20)),
                    boxShadow: [
                      BoxShadow(
                        color: cs.primary.withValues(alpha: 0.40),
                        blurRadius: 8,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.local_fire_department,
                        size: 15,
                        color: cs.onPrimary,
                      ),
                      const SizedBox(width: 4),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 320),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.45),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        ),
                        child: Text(
                          '$n',
                          key: ValueKey('hot_streak_$n'),
                          style: TextStyle(
                            fontSize: 13,
                            color: cs.onPrimary,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
