import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart' show Simulation;
import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../utils/icon_map.dart';
import '../utils/design_tokens.dart';
import '../utils/app_sheet_style.dart';

/// Keep grid drags attached to the finger. Only limit inertial travel after
/// release: a fast flick should not skip several screens of small icons.
class _IconGridPhysics extends BouncingScrollPhysics {
  const _IconGridPhysics({super.parent});

  @override
  _IconGridPhysics applyTo(ScrollPhysics? ancestor) =>
      _IconGridPhysics(parent: buildParent(ancestor));

  @override
  double get maxFlingVelocity => 820;

  @override
  double carriedMomentum(double existingVelocity) => 0;

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final tolerance = toleranceFor(position);
    if (position.outOfRange || velocity.abs() < tolerance.velocity) {
      return super.createBallisticSimulation(position, velocity);
    }
    // The fast preset brakes hard (and stiffens the overscroll). Keep the
    // normal edge response and bleed off fling speed more gradually instead.
    return BouncingScrollSimulation(
      position: position.pixels,
      velocity: velocity,
      leadingExtent: position.minScrollExtent,
      trailingExtent: position.maxScrollExtent,
      spring: spring,
      constantDeceleration: 360,
      tolerance: tolerance,
    );
  }
}

class IconPickerSheet extends StatefulWidget {
  final int selectedCodePoint;
  const IconPickerSheet({super.key, required this.selectedCodePoint});

  static Future<int?> show(BuildContext context, int currentCodePoint) {
    return showModalBottomSheet<int>(
      context: context,
      // Высоту задаём САМИ и заранее: сетка иконок обязана оставаться
      // ленивой (см. ниже). Без этого шторка ужималась под содержимое.
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      // Та же пружинная шторка, что у мини-чата Ады.
      sheetAnimationStyle: appSheetStyle(),
      // Закрываем фокус и НЕ вызываем requestFocus после выбора —
      // иначе системная клавиатура всплывает над списком, куда пользователь
      // вернулся (раньше это «дёргало» глаза после подбора иконки).
      builder: (ctx) => SizedBox(
        // Прежняя максимальная высота обычной шторки (9/16 экрана) — вид
        // не меняется, но теперь у сетки есть ограниченная высота.
        height: MediaQuery.sizeOf(ctx).height * 0.5625,
        child: IconPickerSheet(selectedCodePoint: currentCodePoint),
      ),
    );
  }

  @override
  State<IconPickerSheet> createState() => _IconPickerSheetState();
}

class _IconPickerSheetState extends State<IconPickerSheet>
    with SingleTickerProviderStateMixin {
  /// ОДИН канал нажатия на всю сетку: масштабируется только та плитка, по
  /// которой палец. Раньше каждая построенная плитка несла свой
  /// `AnimatedScale` (неявный контроллер + тикер), а сетка ленивая: при
  /// прокрутке плитки непрерывно создаются и уничтожаются, и контроллеры
  /// едут вместе с ними — отсюда «жутко стопорится» при листании значков.
  /// С общим контроллером в живых остаётся максимум один тикер, и во время
  /// анимации ни одна плитка не перестраивается — двигается только
  /// RenderTransform.
  late final AnimationController _pressCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 130),
  );
  late final Animation<double> _pressScale =
      Tween<double>(begin: 1.0, end: 0.92).animate(
        CurvedAnimation(
          parent: _pressCtrl,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeOutCubic,
        ),
      );

  /// Индекс плитки, к которой сейчас применён канал нажатия. Индекс, а не
  /// сама иконка: порядок `HabitTaskIconList.picker` за время жизни шторки
  /// не меняется.
  final ValueNotifier<int?> _pressIndex = ValueNotifier<int?>(null);

  @override
  void initState() {
    super.initState();
    _pressCtrl.addStatusListener((status) {
      // Палец отпущен, сжатие доиграло до нуля — снимаем канал с плитки.
      if (status == AnimationStatus.dismissed) _pressIndex.value = null;
    });
  }

  @override
  void dispose() {
    _pressCtrl.dispose();
    _pressIndex.dispose();
    super.dispose();
  }

  void _startPress(int index) {
    final differentTile = _pressIndex.value != index;
    // Resume from the current scale on a quick re-press of the same tile.
    if (differentTile) {
      _pressCtrl.forward(from: 0);
    } else {
      _pressCtrl.forward();
    }
    // forward(from: 0) may synchronously dismiss the old animation.
    _pressIndex.value = index;
  }

  void _endPress(int index) {
    if (_pressIndex.value != index) return;
    if (_pressCtrl.value > 0 || _pressCtrl.isAnimating) {
      _pressCtrl.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icons = HabitTaskIconList.picker;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              // Ручка — полупрозрачная КРАСНАЯ, а не серым и не акцентом
              // темы: на кровавой/розовой теме серая полоска выпадала из
              // палитры шита, а primary на «зелёной» теме давал не тот цвет.
              color: BrandColors.blood.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Text(
            Translations.t('chooseIcon', context),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          Flexible(
            child: GridView.builder(
              // НЕ shrinkWrap: он заставлял сетку строить ВСЕ 488 плиток при
              // открытии шторки, чтобы измерить себя. Отсюда «лаги при
              // листании»: каждая прокрутка пересобирала/перекладывала
              // сотни плиток. Высота задана шторкой (см. show), поэтому
              // builder остаётся ленивым — живут только видимые плитки.
              shrinkWrap: false,
              padding: EdgeInsets.zero,
              physics: const _IconGridPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              addAutomaticKeepAlives: false,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 8,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 1.05,
              ),
              itemCount: icons.length,
              itemBuilder: (context, i) {
                final icon = icons[i];
                return _IconTile(
                  icon: icon,
                  selected: icon.codePoint == widget.selectedCodePoint,
                  index: i,
                  pressedIndex: _pressIndex,
                  press: _pressScale,
                  onPressStart: () => _startPress(i),
                  onPressEnd: () => _endPress(i),
                  onTap: () => Navigator.pop(context, icon.codePoint),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// Плитка иконки: при зажатии — только плавное сжатие самой кнопки
/// (общая анимация шторки, [press]), фон не мигает. Выделение показывается
/// только у выбранной иконки (заливка + рамка).
class _IconTile extends StatefulWidget {
  final IconData icon;
  final bool selected;
  final int index;
  final ValueListenable<int?> pressedIndex;
  final Animation<double> press;
  final VoidCallback onPressStart;
  final VoidCallback onPressEnd;
  final VoidCallback onTap;
  const _IconTile({
    required this.icon,
    required this.selected,
    required this.index,
    required this.pressedIndex,
    required this.press,
    required this.onPressStart,
    required this.onPressEnd,
    required this.onTap,
  });

  @override
  State<_IconTile> createState() => _IconTileState();
}

class _IconTileState extends State<_IconTile> {
  late bool _pressed;

  @override
  void initState() {
    super.initState();
    _pressed = widget.index == widget.pressedIndex.value;
    widget.pressedIndex.addListener(_syncPress);
  }

  @override
  void didUpdateWidget(covariant _IconTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pressedIndex != widget.pressedIndex) {
      oldWidget.pressedIndex.removeListener(_syncPress);
      widget.pressedIndex.addListener(_syncPress);
    }
    _pressed = widget.index == widget.pressedIndex.value;
  }

  void _syncPress() {
    final next = widget.index == widget.pressedIndex.value;
    // A scroll gesture cancelling a tap must not rebuild the whole grid.
    if (next != _pressed) setState(() => _pressed = next);
  }

  @override
  void dispose() {
    widget.pressedIndex.removeListener(_syncPress);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = widget.selected;
    // Обычный Container, а не AnimatedContainer: заливка/рамка тут не
    // анимируются (выделение видно только до закрытия шторки), а сотни
    // неявных анимаций на открытом пикере — лишние контроллеры и
    // перестройки на каждом кадре прокрутки.
    final box = Container(
      decoration: BoxDecoration(
        color: selected
            ? theme.colorScheme.primary.withValues(alpha: 0.2)
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: selected
            ? Border.all(color: theme.colorScheme.primary, width: 2)
            : null,
      ),
      child: Icon(
        widget.icon,
        size: 18,
        color: selected
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurface,
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => widget.onPressStart(),
      onTapUp: (_) => widget.onPressEnd(),
      onTapCancel: widget.onPressEnd,
      onTap: widget.onTap,
      child: _pressed ? ScaleTransition(scale: widget.press, child: box) : box,
    );
  }
}
