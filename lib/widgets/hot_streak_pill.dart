import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../services/ai_guide_service.dart';
import '../services/haptics.dart';
import '../services/key_sound.dart';
import 'press_scale.dart';

/// Горячий стрик общения с Адой: только цифра (без «дней подряд»), фон —
/// фирменный градиент ПОД ТЕМУ (а не оранжевый). Показывается только
/// когда стрик > 0; рост числа при новом дне анимируется плавно.
///
/// Капсула нажимается: отклик — мягкое вдавливание, плавная подсветка
/// поверх скругления и вспышка ореола, а тап раскрывает рядом расшифровку
/// («дней подряд»). Раньше стрик в пустом чате был мёртвой картинкой.
class HotStreakPill extends StatefulWidget {
  const HotStreakPill({super.key});

  @override
  State<HotStreakPill> createState() => _HotStreakPillState();
}

class _HotStreakPillState extends State<HotStreakPill>
    with SingleTickerProviderStateMixin {
  bool _open = false;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _tap() {
    Haptics.select();
    unawaited(KeySound.tap());
    setState(() => _open = !_open);
    _pulse.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const radius = BorderRadius.all(Radius.circular(20));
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
              : PressScale(
                  pressedScale: 0.92,
                  duration: const Duration(milliseconds: 130),
                  releaseDuration: const Duration(milliseconds: 300),
                  pressOverlay: pressTintOverlay(
                    radius,
                    color: Colors.white,
                    strength: 0.22,
                  ),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _tap,
                    child: AnimatedBuilder(
                      animation: _pulse,
                      builder: (context, child) {
                        // Ореол вспыхивает и гаснет по косинусу: на тапе
                        // капсула «вспыхивает» один раз, без мигания.
                        final t = _pulse.isAnimating || _pulse.value > 0
                            ? (1 - math.cos(_pulse.value * math.pi)) / 2
                            : 0.0;
                        return Container(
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
                            borderRadius: radius,
                            boxShadow: [
                              BoxShadow(
                                color: cs.primary.withValues(
                                  alpha: 0.40 + 0.35 * t,
                                ),
                                blurRadius: 8 + 14 * t,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: child,
                        );
                      },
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
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          // Расшифровка раскрывается плавно и так же плавно
                          // убирается: тап по капсуле — «что это за число».
                          AnimatedSize(
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.centerLeft,
                            clipBehavior: Clip.hardEdge,
                            child: _open
                                ? AnimatedOpacity(
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    opacity: 1,
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 5),
                                      child: Text(
                                        Translations.t(
                                          'streak',
                                          context,
                                          'days in a row',
                                        ),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: cs.onPrimary.withValues(
                                            alpha: 0.92,
                                          ),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  )
                                : const SizedBox(height: 16, width: 0),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}
