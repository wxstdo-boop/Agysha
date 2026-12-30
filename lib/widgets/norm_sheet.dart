import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../services/haptics.dart';
import '../services/nutrition_service.dart';
import '../utils/motion_prefs.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';
import 'rolling_counter.dart';

/// Лист настройки личной суточной нормы калорий.
///
/// Открывается тапом по кольцу прогресса. Возвращает [Navigator.pop] с
/// сохранённым числом либо null, если пользователь отменил, — сам экран и
/// показывает ответный снекбар, чтобы лист не знал про чужие уведомления.
///
/// Число докручивается барабаном за ползунком: шаг деления 50 ккал, и без
/// промежуточной анимации цифры «перескакивали» через полсотни значений за
/// кадр. Шаг ±50 дублирует ползунок кнопками — попасть в круглое значение
/// пальцем на 190 делениях неудобно.
class NormSheet extends StatefulWidget {
  const NormSheet({super.key, required this.service});

  final NutritionService service;

  @override
  State<NormSheet> createState() => _NormSheetState();
}

class _NormSheetState extends State<NormSheet> with TickerProviderStateMixin {
  late double _draft = widget.service.norm.toDouble();

  static const List<int> _presets = [1500, 2000, 2500, 3000];
  static const int _step = 50;

  // The target is authoritative, even if Save is tapped mid-animation.
  // Only the thumb and digits listen to the per-frame visual value.
  late final _shown = ValueNotifier<double>(_draft);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  double _velocity = 0;
  bool _dragging = false;
  late final _halo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 360),
  );

  void _highlight(bool active) {
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _halo.value = active ? 1 : 0;
    } else if (active) {
      _halo.forward();
    } else {
      _halo.reverse();
    }
  }

  int get _rounded => _draft.round().clamp(kMinCalorieNorm, kMaxCalorieNorm);

  @override
  void dispose() {
    _halo.dispose();
    _ticker.dispose();
    _shown.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    // Exact critically damped response: retain velocity across pointer
    // updates, including at 90/120 Hz, without restarting a tween.
    final omega = _dragging ? 46.0 : 26.0;
    final gap = _shown.value - _draft;
    final b = _velocity + omega * gap;
    final decay = math.exp(-omega * dt);
    final remaining = (gap + b * dt) * decay;
    _velocity = (_velocity - omega * b * dt) * decay;
    if (remaining.abs() < .05 || gap * remaining <= 0) {
      _finish();
    } else {
      _shown.value = _draft + remaining;
    }
  }

  void _finish() {
    _ticker.stop();
    _velocity = 0;
    _shown.value = _draft;
  }

  void _set(double value, {bool dragging = false}) {
    final next = value.clamp(
      kMinCalorieNorm.toDouble(),
      kMaxCalorieNorm.toDouble(),
    );
    if (next == _draft && _dragging == dragging) return;
    final wasDragging = _dragging;
    _dragging = dragging;
    _draft = next;
    if (!dragging || !wasDragging) setState(() {});
    // Don't coast in the old direction when the finger reverses.
    if ((_draft - _shown.value) * _velocity < 0) _velocity = 0;
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _finish();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _stepBy(int delta) => _set((_draft + delta).roundToDouble());

  void _save() {
    Haptics.medium();
    final v = _rounded;
    widget.service.setNorm(v);
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final kcal = Translations.t('kcalShort', context, 'ккал');
    final number = theme.textTheme.displaySmall?.copyWith(
      fontWeight: FontWeight.w800,
      color: cs.onSurface.withValues(alpha: .82),
      height: 1,
      letterSpacing: -0.5,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.local_fire_department_rounded,
                  size: 22,
                  color: cs.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Translations.t('calorieNorm', context, 'Суточная норма'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '$kMinCalorieNorm – $kMaxCalorieNorm $kcal',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: cs.outline.withValues(alpha: 0.22)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    _StepButton(
                      icon: Icons.remove_rounded,
                      tooltip: '−$_step',
                      onStep: () => _stepBy(-_step),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          ValueListenableBuilder<double>(
                            valueListenable: _shown,
                            builder: (context, shown, _) => RollingCounter(
                              value: shown,
                              style: number,
                              // Ширина зафиксирована под пять разрядов:
                              // иначе при переходе «999 → 1000» центрированное
                              // число съезжало в сторону.
                              sample: '99999',
                              alignment: Alignment.center,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            kcal,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _StepButton(
                      icon: Icons.add_rounded,
                      tooltip: '+$_step',
                      onStep: () => _stepBy(_step),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_shown, _halo]),
                    builder: (context, _) {
                      final shown = _shown.value;
                      return SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 6,
                          activeTrackColor: cs.primary,
                          inactiveTrackColor: cs.surfaceContainerHighest,
                          thumbColor: cs.primary,
                          // Reserve the same hit area. Paint the halo with the thumb
                          // so the stock overlay cannot cut off the release.
                          overlayColor: Colors.transparent,
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 20,
                          ),
                          thumbShape: NormSliderThumb(
                            Curves.easeInOutSine.transform(_halo.value),
                            cs.primary,
                          ),
                          trackShape: const RoundedRectSliderTrackShape(),
                          showValueIndicator: ShowValueIndicator.never,
                        ),
                        child: Slider(
                          value: shown,
                          min: kMinCalorieNorm.toDouble(),
                          max: kMaxCalorieNorm.toDouble(),
                          label: '${shown.round()}',
                          semanticFormatterCallback: (v) =>
                              '${v.round()} $kcal',
                          onChangeStart: (_) => _highlight(true),
                          onChanged: (v) => _set(v, dragging: true),
                          onChangeEnd: (v) {
                            _highlight(false);
                            Haptics.select();
                            _set((v / _step).round() * _step.toDouble());
                          },
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Text(
                        '$kMinCalorieNorm',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '$kMaxCalorieNorm',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in _presets)
                _PresetChip(
                  value: preset,
                  selected: !_dragging && _rounded == preset,
                  onTap: () {
                    Haptics.select();
                    _set(preset.toDouble());
                  },
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              PressScale(
                pressedScale: .83,
                softTilt: true,
                maxTiltAngle: .20,
                minTapProgress: .72,
                duration: const Duration(milliseconds: 300),
                releaseDuration: const Duration(milliseconds: 490),
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: TiltLabel(
                    stable: true,
                    child: Text(Translations.cancelOf(context)),
                  ),
                ),
              ),
              const Spacer(),
              PressScale(
                pressedScale: 0.965,
                duration: const Duration(milliseconds: 300),
                releaseDuration: const Duration(milliseconds: 380),
                pressOverlay: pressGloss(
                  BorderRadius.circular(14),
                  strength: 0.22,
                ),
                maxTiltAngle: 0.22,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _save,
                  icon: const Icon(Icons.check_rounded, size: 19),
                  label: TiltLabel(child: Text(Translations.saveOf(context))),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Кнопка «±50» с удержанием: первый шаг сразу, затем учащающийся ряд.
/// Хаптик звучит только на первом шаге — иначе удержание превращается в
/// непрерывную вибрацию.
class _StepButton extends StatefulWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onStep,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onStep;

  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> {
  Timer? _hold;

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  void _begin() {
    Haptics.select();
    widget.onStep();
    _hold?.cancel();
    _hold = Timer(const Duration(milliseconds: 400), () {
      _hold = Timer.periodic(
        const Duration(milliseconds: 80),
        (_) => widget.onStep(),
      );
    });
  }

  void _end() {
    _hold?.cancel();
    _hold = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Listener(
      onPointerDown: (_) => _begin(),
      onPointerUp: (_) => _end(),
      onPointerCancel: (_) => _end(),
      child: PressScale(
        pressedScale: 0.92,
        duration: const Duration(milliseconds: 240),
        releaseDuration: const Duration(milliseconds: 320),
        // Без Tooltip: он показывает подсказку по долгому нажатию, а долгое
        // нажатие здесь — это автоповтор шага.
        child: Semantics(
          button: true,
          label: widget.tooltip,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cs.primary.withValues(alpha: 0.10),
              border: Border.all(color: cs.primary.withValues(alpha: 0.30)),
            ),
            child: Icon(widget.icon, size: 22, color: cs.primary),
          ),
        ),
      ),
    );
  }
}

/// Чип-пресет. Выбранное состояние — акцентная заливка и жирная цифра:
/// раньше пресеты никак не показывали, что норма уже равна им.
class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.value,
    required this.selected,
    required this.onTap,
  });

  final int value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '$value',
      child: PressScale(
        pressedScale: 0.95,
        duration: const Duration(milliseconds: 260),
        releaseDuration: const Duration(milliseconds: 340),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            // Заливка и обводка перетекают вместе с нажатием, а не раньше
            // него: 320 мс и симметричная кривая — выбор пресета больше не
            // «вспыхивает» одним кадром.
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeInOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: selected
                  ? cs.primary.withValues(alpha: 0.14)
                  : cs.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? cs.primary.withValues(alpha: 0.55)
                    : cs.outline.withValues(alpha: 0.28),
              ),
            ),
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeInOutCubic,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: (selected ? cs.onSurface : cs.onSurfaceVariant)
                    .withValues(alpha: .84),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              child: TiltLabel(child: Text('$value', maxLines: 1)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Мягкая подложка кружка ползунка.
///
class NormSliderThumb extends RoundSliderThumbShape {
  const NormSliderThumb(this.progress, this.tint)
    : super(enabledThumbRadius: 9, elevation: 0, pressedElevation: 0);
  final double progress;
  final Color tint;

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    if (progress > 0) {
      context.canvas.drawCircle(
        center,
        10 + 10 * progress,
        Paint()..color = tint.withValues(alpha: .14 * progress),
      );
    }
    super.paint(
      context,
      center,
      activationAnimation: activationAnimation,
      enableAnimation: enableAnimation,
      isDiscrete: isDiscrete,
      labelPainter: labelPainter,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      textDirection: textDirection,
      value: value,
      textScaleFactor: textScaleFactor,
      sizeWithOverflow: sizeWithOverflow,
    );
  }
}
