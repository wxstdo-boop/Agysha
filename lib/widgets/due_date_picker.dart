import '../utils/page_transitions.dart' show BackPreview;

import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../services/haptics.dart';
import '../utils/motion_prefs.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

/// Полностью скруглённый выбор даты вместо стандартного Material-пикера.
///
/// Стандартный `showDatePicker` на бюджетниках выглядит «тяжёлым» и
/// прямоугольным. Здесь — свой диалог: радиус 28, круглые дни, плавная
/// смена месяца (fade) и мягкая отдача на каждом дне.
Future<DateTime?> showDueDatePicker(BuildContext context, DateTime? initial) {
  return showGeneralDialog<DateTime>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.38),
    transitionDuration: const Duration(milliseconds: 350),
    pageBuilder: (ctx, a, b) =>
        BackPreview(child: _DueDatePickerDialog(initial: initial)),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _DueDatePickerDialog extends StatefulWidget {
  final DateTime? initial;

  const _DueDatePickerDialog({this.initial});

  @override
  State<_DueDatePickerDialog> createState() => _DueDatePickerDialogState();
}

class _DueDatePickerDialogState extends State<_DueDatePickerDialog> {
  /// Высота одной клетки календаря при ширине диалога 360 и набивке 18 px:
  /// (360 - 36) / 7 ≈ 46. По ней же фиксируем высоту сетки на 6 недель —
  /// диалог не меняет размер при смене месяца.
  static const double _cellSize = 46.0;

  late DateTime _month;
  late DateTime _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initial ?? DateTime.now();
    _month = DateTime(_selected.year, _selected.month, 1);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta, 1);
    });
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final local = MaterialLocalizations.of(context);

    final firstDay = local.firstDayOfWeekIndex; // 0=Sun..6=Sat
    final weekdays = <String>[
      for (var i = 0; i < 7; i++) local.narrowWeekdays[(firstDay + i) % 7],
    ];
    // Snapshot the displayed month. Outgoing cells must retain their dates
    // while the next month fades in, even after several rapid navigation taps.
    final month = _month;
    final first = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final firstWeekday = first.weekday % 7; // 0=Sun..6=Sat
    final leading = (firstWeekday - firstDay) % 7;
    final total = ((leading + daysInMonth + 6) ~/ 7) * 7;
    final today = DateTime.now();
    final reduceMotion =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final monthDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 425);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    Translations.t('duePickDate', context, 'Выбрать дату'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _DueDateAction(
                  child: IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    style: IconButton.styleFrom(
                      splashFactory: NoSplash.splashFactory,
                    ),
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: cs.onSurfaceVariant),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                _MonthNavButton(
                  icon: Icons.chevron_left_rounded,
                  onTap: () => _shiftMonth(-1),
                ),
                Expanded(
                  // Один текст на неизменной базовой линии: две полупрозрачные
                  // даты и их вертикальный сдвиг визуально сжимали цифры года.
                  child: _MonthHeading(
                    label: local.formatMonthYear(month),
                    reduceMotion: reduceMotion,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                ),
                _MonthNavButton(
                  icon: Icons.chevron_right_rounded,
                  onTap: () => _shiftMonth(1),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final w in weekdays)
                  Expanded(
                    child: Center(
                      child: Text(
                        w,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            // ВЫСОТА СЕТКИ ФИКСИРОВАНА под максимальные 6 недель: при
            // переходе между месяцами число недель меняется (5↔6), и без
            // этого диалог «скукоживался»/раздувался скачком — экран
            // дёргался. Постоянная высота + кроссфейд без слайда: смена
            // месяца идёт спокойно и стабильно.
            SizedBox(
              height: 6 * _cellSize,
              child: AnimatedSwitcher(
                duration: monthDuration,
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeOutCubic,
                layoutBuilder: _latestMonthLayout,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: .964, end: 1).animate(anim),
                    child: child,
                  ),
                ),
                child: RepaintBoundary(
                  key: ValueKey('calendar-${month.year}-${month.month}'),
                  // The month has at most 42 cells; use a fixed, non-scrolling
                  // layout rather than a shrink-wrapped viewport per fading
                  // month. Previous scenes are isolated from new repaints.
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final extent = (constraints.maxWidth / 7)
                          .clamp(0.0, _cellSize)
                          .toDouble();
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var row = 0; row < total ~/ 7; row++)
                            SizedBox(
                              height: extent,
                              child: Row(
                                children: [
                                  for (var col = 0; col < 7; col++)
                                    Expanded(
                                      child: _dayCell(
                                        month,
                                        row * 7 + col - leading + 1,
                                        daysInMonth,
                                        today,
                                        cs,
                                        reduceMotion,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _DueDateAction(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      overlayColor: Colors.transparent,
                      splashFactory: NoSplash.splashFactory,
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: TiltLabel(
                      child: Text(Translations.cancelOf(context)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _DueDateAction(
                  filled: true,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: cs.primary,
                      foregroundColor: cs.onPrimary,
                      splashFactory: NoSplash.splashFactory,
                      overlayColor: Colors.transparent,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 12,
                      ),
                    ),
                    onPressed: () => Navigator.pop(context, _selected),
                    child: TiltLabel(
                      child: Text(
                        Translations.t('done', context, 'Готово'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dayCell(
    DateTime month,
    int day,
    int daysInMonth,
    DateTime today,
    ColorScheme cs,
    bool reduceMotion,
  ) {
    if (day < 1 || day > daysInMonth) return const SizedBox.shrink();
    final date = DateTime(month.year, month.month, day);
    final selected = _sameDay(date, _selected);
    final isToday = _sameDay(date, today);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 425);
    return Padding(
      padding: const EdgeInsets.all(3),
      child: GestureDetector(
        key: ValueKey('day-${date.year}-${date.month}-${date.day}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.select();
          setState(() => _selected = date);
        },
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeInOutCubic,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? cs.primary : Colors.transparent,
            border: isToday && !selected
                ? Border.all(
                    color: cs.primary.withValues(alpha: 0.6),
                    width: 1.2,
                  )
                : null,
          ),
          child: Center(
            child: AnimatedDefaultTextStyle(
              duration: duration,
              curve: Curves.easeInOutCubic,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: (selected ? cs.onPrimary : cs.onSurface).withValues(
                  alpha: .83,
                ),
              ),
              child: Text('$day'),
            ),
          ),
        ),
      ),
    );
  }
}

/// A single label on a stable baseline, without two years being painted over
/// each other or moving the glyphs. During quick navigation, coalesce pending
/// changes while fading out and reveal only the latest requested month.
class _MonthHeading extends StatefulWidget {
  const _MonthHeading({
    required this.label,
    required this.reduceMotion,
    required this.style,
  });

  final String label;
  final bool reduceMotion;
  final TextStyle? style;

  @override
  State<_MonthHeading> createState() => _MonthHeadingState();
}

class _MonthHeadingState extends State<_MonthHeading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _opacity;
  late final Animation<double> _fade;
  late String _displayed;

  @override
  void initState() {
    super.initState();
    _displayed = widget.label;
    _opacity = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 475),
      reverseDuration: const Duration(milliseconds: 380),
      value: 1,
    )..addStatusListener(_onStatus);
    _fade = Tween<double>(
      begin: 0.0,
      end: 1,
    ).animate(CurvedAnimation(parent: _opacity, curve: Curves.easeInOutSine));
  }

  @override
  void didUpdateWidget(covariant _MonthHeading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion) {
      _displayed = widget.label;
      _opacity.value = 1;
    } else if (widget.label != oldWidget.label) {
      if (_displayed == widget.label) {
        // A quick reversal returns to the already displayed date.
        _opacity.forward();
      } else if (_opacity.isDismissed) {
        _displayed = widget.label;
        _opacity.forward();
      } else if (_opacity.status != AnimationStatus.reverse) {
        _opacity.reverse();
      }
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.dismissed || !mounted) return;
    setState(() => _displayed = widget.label);
    _opacity.forward();
  }

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      child: FadeTransition(
        key: const ValueKey('due-date-heading-fade'),
        opacity: _fade,
        child: AnimatedBuilder(
          animation: _fade,
          builder: (context, child) {
            // One line stays on its baseline. A soft gradient leads the
            // reveal and retreats with the old title on rapid reversals.
            final t = _fade.value;
            final edge = Colors.white.withValues(alpha: .24 + .76 * t);
            return ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => LinearGradient(
                colors: [edge, Colors.white, Colors.white, edge],
                stops: [0, .49 * (1 - t), .51 + .49 * t, 1],
              ).createShader(rect),
              child: child,
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: LayoutBuilder(
              builder: (context, bounds) {
                // Reserve the widest local month, including the year suffix.
                final local = MaterialLocalizations.of(context);
                final style = DefaultTextStyle.of(context).style
                    .merge(widget.style)
                    .copyWith(
                      fontFamily: 'Roboto',
                      fontFeatures: const [FontFeature.tabularFigures()],
                      height: 1.75,
                      leadingDistribution: TextLeadingDistribution.even,
                    );
                final scaler = MediaQuery.textScalerOf(context);
                final probe = TextPainter(
                  textDirection: Directionality.of(context),
                  textScaler: scaler,
                  maxLines: 1,
                );
                double width = 0;
                for (var i = 1; i <= 12; i++) {
                  probe.text = TextSpan(
                    text: local.formatMonthYear(DateTime(2088, i)),
                    style: style,
                  );
                  probe.layout();
                  if (probe.width > width) width = probe.width;
                }
                probe.dispose();
                final scale = width > bounds.maxWidth
                    ? bounds.maxWidth / width
                    : 1.0;
                return SizedBox(
                  width: bounds.maxWidth,
                  child: RepaintBoundary(
                    child: Text(
                      _displayed,
                      key: const ValueKey('due-date-month-heading'),
                      softWrap: false,
                      maxLines: 1,
                      overflow: TextOverflow.visible,
                      textScaler: TextScaler.linear(
                        scaler.scale(style.fontSize ?? 14) *
                            scale /
                            (style.fontSize ?? 14),
                      ),
                      textAlign: TextAlign.center,
                      textHeightBehavior: const TextHeightBehavior(
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                      style: style,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

/// Keep only the most recent outgoing scene painted and laid out. Rapid
/// next/previous taps must not stack a growing number of full calendars,
/// and an outgoing month must never receive touches or screen-reader focus.
Widget _latestMonthLayout(Widget? current, List<Widget> previous) {
  Widget layer(Widget child, {required bool outgoing}) => IgnorePointer(
    key: child.key,
    ignoring: outgoing,
    child: ExcludeSemantics(excluding: outgoing, child: child),
  );
  return Stack(
    alignment: Alignment.topCenter,
    children: [
      if (previous.isNotEmpty) layer(previous.last, outgoing: true),
      if (current != null) layer(current, outgoing: false),
    ],
  );
}

/// A single moving surface for the outline, fill and label. Keep a strong
/// physical press response while leaving the full button hit area in place.
class _DueDateAction extends StatelessWidget {
  const _DueDateAction({required this.child, this.filled = false});

  final Widget child;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(999);
    return PressScale(
      pressedScale: .94,
      softTilt: true,
      maxTiltAngle: .16,
      curve: Curves.easeInOutCubic,
      duration: const Duration(milliseconds: 475),
      releaseDuration: const Duration(milliseconds: 560),
      smoothPressOverlay: true,
      pressOverlay: pressTintOverlay(
        radius,
        color: filled
            ? Theme.of(context).colorScheme.onPrimary
            : Theme.of(context).colorScheme.primary,
        strength: filled ? .16 : .10,
      ),
      child: child,
    );
  }
}

class _MonthNavButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _MonthNavButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PressScale(
      pressedScale: 0.92,
      duration: const Duration(milliseconds: 425),
      releaseDuration: const Duration(milliseconds: 420),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: cs.surfaceContainerHighest,
          ),
          child: Icon(icon, size: 20, color: cs.onSurfaceVariant),
        ),
      ),
    );
  }
}
