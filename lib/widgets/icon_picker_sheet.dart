import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../utils/icon_map.dart';
import '../utils/design_tokens.dart';
import '../utils/app_sheet_style.dart';

/// Use Android's standard inertial model, with the speed cap applied to
/// the release gesture only. The sheet grip, not the grid, owns dismissal.
class _IconGridPhysics extends ClampingScrollPhysics {
  const _IconGridPhysics({super.parent});

  @override
  _IconGridPhysics applyTo(ScrollPhysics? ancestor) =>
      _IconGridPhysics(parent: buildParent(ancestor));

  @override
  double get maxFlingVelocity => 900;
}

class IconPickerSheet extends StatefulWidget {
  final int selectedCodePoint;
  final VoidCallback? onDismissGrip;
  const IconPickerSheet({
    super.key,
    required this.selectedCodePoint,
    this.onDismissGrip,
  });

  static Future<int?> show(BuildContext context, int currentCodePoint) {
    return showModalBottomSheet<int>(
      context: context,
      // Высоту задаём САМИ и заранее: сетка иконок обязана оставаться
      // ленивой (см. ниже). Без этого шторка ужималась под содержимое.
      isScrollControlled: true,
      // Give grid scroll and route dismissal separate gesture surfaces.
      enableDrag: false,
      showDragHandle: false,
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
        child: IconPickerSheet(
          selectedCodePoint: currentCodePoint,
          onDismissGrip: () => Navigator.pop(ctx),
        ),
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
    duration: const Duration(milliseconds: 95),
    reverseDuration: const Duration(milliseconds: 125),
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
  double _gripTravel = 0;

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

  Widget _buildGrip(BuildContext context) {
    final dismiss = widget.onDismissGrip;
    final grip = SizedBox(
      width: 96,
      height: 36,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: BrandColors.blood.withValues(alpha: 0.45),
              borderRadius: const BorderRadius.all(Radius.circular(2)),
            ),
            child: const SizedBox(
              key: ValueKey('icon_picker_red_grip'),
              width: 40,
              height: 4,
            ),
          ),
        ),
      ),
    );
    if (dismiss == null) return grip;
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: dismiss,
        onVerticalDragStart: (_) => _gripTravel = 0,
        onVerticalDragUpdate: (details) {
          _gripTravel += details.primaryDelta ?? 0;
        },
        onVerticalDragEnd: (details) {
          if (_gripTravel > 34 ||
              (_gripTravel > 0 && (details.primaryVelocity ?? 0) > 540)) {
            dismiss();
          }
        },
        child: grip,
      ),
    );
  }

  Widget _buildTile(IconData icon, int index) => _IconTile(
    icon: icon,
    selected: icon.codePoint == widget.selectedCodePoint,
    index: index,
    pressedIndex: _pressIndex,
    press: _pressScale,
    onPressStart: () => _startPress(index),
    onPressEnd: () => _endPress(index),
    onTap: () => Navigator.pop(context, icon.codePoint),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icons = HabitTaskIconList.picker;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildGrip(context),
          Text(
            Translations.t('chooseIcon', context),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          Flexible(
            child: ScrollConfiguration(
              // A Scrollable appends its inherited physics to the local
              // chain. The app-wide bouncing behavior was adding iOS's
              // restart dead zone and carried fling momentum to this grid.
              // Keep stock clamping end to end, including slow drag resumes.
              behavior: ScrollConfiguration.of(context).copyWith(
                physics: const ClampingScrollPhysics(),
                // A stretched Android edge snaps back on release and adds
                // a full-viewport transform. The picker needs neither.
                overscroll: false,
                scrollbars: false,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const columns = 8;
                  const gap = 6.0;
                  final tileWidth =
                      ((constraints.maxWidth - gap * (columns - 1)) / columns)
                          .clamp(0.0, double.infinity);
                  final tileHeight = tileWidth / 1.05;
                  final rows = (icons.length + columns - 1) ~/ columns;
                  // A uniform row extent enables fixed-extent sliver layout.
                  // ListView retains ONE repaint boundary per row, compared
                  // to eight competing raster/cache layers in GridView.
                  return ListView.builder(
                    key: const ValueKey('icon_picker_rows'),
                    itemExtent: tileHeight + gap,
                    primary: false,
                    padding: EdgeInsets.zero,
                    physics: const _IconGridPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    scrollCacheExtent: ScrollCacheExtent.pixels(
                      3 * (tileHeight + gap),
                    ),
                    addAutomaticKeepAlives: false,
                    itemCount: rows,
                    itemBuilder: (context, row) {
                      final first = row * columns;
                      final count = (icons.length - first).clamp(0, columns);
                      return Padding(
                        key: ValueKey('icon_picker_row_$row'),
                        padding: const EdgeInsets.only(bottom: gap),
                        child: Row(
                          children: [
                            for (var col = 0; col < count; col++) ...[
                              if (col > 0) const SizedBox(width: gap),
                              SizedBox(
                                width: tileWidth,
                                height: tileHeight,
                                child: _buildTile(
                                  icons[first + col],
                                  first + col,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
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
  int? _feedbackPointer;
  Offset _feedbackOrigin = Offset.zero;

  void _endFeedback(int pointer) {
    if (_feedbackPointer != pointer) return;
    _feedbackPointer = null;
    widget.onPressEnd();
  }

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
    return Listener(
      // This is visual feedback only: the tap and scroll still arbitrate
      // normally. Respond immediately instead of waiting for the tap deadline.
      onPointerDown: (event) {
        if (event.buttons != kPrimaryButton || _feedbackPointer != null) {
          return;
        }
        _feedbackPointer = event.pointer;
        _feedbackOrigin = event.position;
        widget.onPressStart();
      },
      onPointerMove: (event) {
        if ((event.position - _feedbackOrigin).distanceSquared > 49) {
          _endFeedback(event.pointer);
        }
      },
      onPointerUp: (event) => _endFeedback(event.pointer),
      onPointerCancel: (event) => _endFeedback(event.pointer),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: _pressed
            ? ScaleTransition(scale: widget.press, child: box)
            : box,
      ),
    );
  }
}
