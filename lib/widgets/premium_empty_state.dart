import 'package:material_ui/material_ui.dart';

import 'press_scale.dart';
import 'tilt_surface.dart';
import 'section_pill.dart' show kSectionTopInset, sectionBottomInset;

/// Внешний отступ карточки пустого состояния — один на привычки, задачи и
/// будильники: 16 по бокам (общая сетка страницы), 12 сверху и 32 снизу.
/// Держим его здесь, чтобы пустые состояния трёх разделов нельзя было
/// развести по разным значениям.
const EdgeInsets kEmptyStatePadding = EdgeInsets.fromLTRB(16, 12, 16, 32);

/// Карточка пустого состояния: иконка в круге, заголовок, подсказка, совет и
/// кнопка действия. Вынесена отдельно от [PremiumEmptyState], потому что её
/// переиспользуют и как элемент прокрутки (внутри header'а списка задач), где
/// нельзя держать Expanded/свой скролл.
class PremiumEmptyCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;
  final String advice;
  final String actionLabel;
  final VoidCallback onPressed;
  final Color? accent;

  const PremiumEmptyCard({
    super.key,
    required this.icon,
    required this.title,
    required this.hint,
    required this.advice,
    required this.actionLabel,
    required this.onPressed,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tint = accent ?? cs.primary;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: tint.withValues(alpha: 0.10)),
          boxShadow: [
            BoxShadow(
              color: cs.shadow.withValues(alpha: 0.08),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: Colors.white.withValues(
                alpha: theme.brightness == Brightness.light ? 0.60 : 0.03,
              ),
              blurRadius: 1,
              offset: const Offset(0, -1),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tint.withValues(alpha: 0.12),
                border: Border.all(color: tint.withValues(alpha: 0.16)),
                boxShadow: [
                  BoxShadow(
                    color: tint.withValues(alpha: 0.13),
                    blurRadius: 18,
                    offset: const Offset(0, 7),
                  ),
                ],
              ),
              child: Icon(icon, size: 42, color: tint),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.35,
              ),
            ),
            const SizedBox(height: 9),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lightbulb_outline_rounded, size: 19, color: tint),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Text(
                      advice,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: PressScale(
                pressedScale: 0.97,
                pressedOpacity: 0.94,
                child: FilledButton.icon(
                  onPressed: onPressed,
                  icon: const Icon(Icons.add_rounded),
                  label: TiltLabel(child: Text(actionLabel)),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: tint,
                    foregroundColor: cs.onPrimary,
                    elevation: 1,
                    shadowColor: tint.withValues(alpha: 0.25),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A calm, elevated empty state used when a section has no user content yet.
class PremiumEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;
  final String advice;
  final String actionLabel;
  final VoidCallback onPressed;
  final Color? accent;

  /// Содержимое над карточкой (таблетка разделов) — скроллится вместе
  /// с пустым состоянием, чтобы таблетка «листалась как контент».
  final Widget? header;

  const PremiumEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.hint,
    required this.advice,
    required this.actionLabel,
    required this.onPressed,
    this.accent,
    this.header,
  });

  @override
  Widget build(BuildContext context) {
    final card = PremiumEmptyCard(
      icon: icon,
      title: title,
      hint: hint,
      advice: advice,
      actionLabel: actionLabel,
      onPressed: onPressed,
      accent: accent,
    );

    // Карточка стоит в общем скролле экрана и прижата к верху, как и список:
    // раньше она центрировалась в собственном SingleChildScrollView, и при
    // смене «список ↔ пусто» контент уезжал вниз-вверх — это и читалось как
    // «пустой экран растягивается». Вложенный скролл убран заодно: жест
    // теперь всегда забирает внешний список.
    // Центрируем только на широких экранах: у карточки предел 360, и без
    // Center она липла бы к левому краю, в отличие от того же пустого
    // состояния в задачах.
    final paddedCard = Padding(
      padding: kEmptyStatePadding,
      child: Center(child: card),
    );

    final header = this.header;
    if (header == null) return paddedCard;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [header, paddedCard],
    );
  }
}

const sectionEmptyMotionCurve = Curves.easeInOutSine;

Duration sectionEmptyMotionDuration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 480);

/// Cross-fade keyed section content and its empty card on one timeline.
/// A quick reversal reuses the same two viewport elements and does not
/// reset either opacity. Only the current stage can receive input.
class SectionEmptySwitcher extends StatefulWidget {
  const SectionEmptySwitcher({
    super.key,
    required this.child,
    this.revealExtent = false,
  });

  final Widget child;
  final bool revealExtent;

  @override
  State<SectionEmptySwitcher> createState() => _SectionEmptySwitcherState();
}

class _SectionEmptySwitcherState extends State<SectionEmptySwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _mix = AnimationController(
    vsync: this,
    value: 1,
  )..addStatusListener(_finish);
  late final Animation<double> _forward = _mix.drive(
    CurveTween(curve: sectionEmptyMotionCurve),
  );
  late final Animation<double> _backward = ReverseAnimation(_forward);
  late _SectionEmptyStage _current = _SectionEmptyStage(widget.child);
  _SectionEmptyStage? _outgoing;
  bool _currentForward = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = sectionEmptyMotionDuration(context);
    _mix.duration = duration;
    if (duration == Duration.zero && _outgoing != null) _snap();
  }

  @override
  void didUpdateWidget(covariant SectionEmptySwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (Widget.canUpdate(_current.child, widget.child)) {
      _current.child = widget.child;
      return;
    }
    final outgoing = _outgoing;
    if (outgoing != null && Widget.canUpdate(outgoing.child, widget.child)) {
      outgoing.child = widget.child;
      _outgoing = _current;
      _current = outgoing;
      _currentForward = !_currentForward;
      if (_mix.duration == Duration.zero) {
        _snap();
      } else if (_currentForward) {
        _mix.forward();
      } else {
        _mix.reverse();
      }
      return;
    }
    _outgoing = _current;
    _current = _SectionEmptyStage(widget.child);
    _currentForward = true;
    if (_mix.duration == Duration.zero) {
      _snap();
    } else {
      _mix.forward(from: 0);
    }
  }

  void _snap() {
    _outgoing = null;
    _currentForward = true;
    _mix.value = 1;
  }

  void _finish(AnimationStatus status) {
    if (_outgoing == null) return;
    if ((_currentForward && status == AnimationStatus.completed) ||
        (!_currentForward && status == AnimationStatus.dismissed)) {
      setState(() => _outgoing = null);
    }
  }

  @override
  void dispose() {
    _mix.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outgoing = _outgoing;
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        if (outgoing != null)
          _stage(
            outgoing,
            _currentForward ? _backward : _forward,
            active: false,
          ),
        _stage(_current, _currentForward ? _forward : _backward, active: true),
      ],
    );
  }

  Widget _stage(
    _SectionEmptyStage stage,
    Animation<double> opacity, {
    required bool active,
  }) {
    final fade = FadeTransition(
      opacity: opacity,
      child: RepaintBoundary(child: stage.child),
    );
    return IgnorePointer(
      key: ObjectKey(stage),
      ignoring: !active,
      child: ExcludeSemantics(
        excluding: !active,
        child: widget.revealExtent
            ? SizeTransition(
                sizeFactor: opacity,
                alignment: Alignment.topCenter,
                child: fade,
              )
            : fade,
      ),
    );
  }
}

class _SectionEmptyStage {
  _SectionEmptyStage(this.child);

  Widget child;
}

/// Единая обёртка пустого состояния раздела — привычки, задачи, будильники
/// используют именно её, поэтому карточка во всех трёх стоит в одном и том
/// же месте: по центру свободной области под слотом таблетки разделов.
/// Скролл нужен для pull-to-refresh и для низких экранов, где карточка выше
/// свободного места.
class SectionEmptyState extends StatelessWidget {
  final Widget child;

  const SectionEmptyState({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final bottom = sectionBottomInset(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final free = constraints.maxHeight - kSectionTopInset - bottom;
        return SingleChildScrollView(
          key: const ValueKey('empty_state'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(top: kSectionTopInset, bottom: bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: free > 0 ? free : 0),
            child: Center(child: child),
          ),
        );
      },
    );
  }
}
