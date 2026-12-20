import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../utils/icon_map.dart';
import '../utils/design_tokens.dart';
import '../utils/app_sheet_style.dart';
import '../utils/ambient_loop.dart' show markScrollMotion;

/// Сетка сама просит clamping-инерцию без iOS «мёртвой зоны», но край должен
/// натягиваться: у приложения на Android отключён системный glow ради
/// bouncing-поведения, а сетка с clamping осталась вообще без отклика у края.
class _IconGridScrollBehavior extends MaterialScrollBehavior {
  const _IconGridScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return StretchingOverscrollIndicator(
      axisDirection: details.direction,
      clipBehavior: details.decorationClipBehavior ?? Clip.hardEdge,
      child: child,
    );
  }
}

/// Штатная инерция Android, но без разгона до 8000 px/s: сильный флик
/// пролетал всю сетку за полсекунды. Потолок 2300 оставляет длинный
/// плавный выкат, не обрывая его, как прежние 900 px/s.
class _IconGridPhysics extends ClampingScrollPhysics {
  const _IconGridPhysics({super.parent});

  @override
  double get maxFlingVelocity => 2300;

  @override
  _IconGridPhysics applyTo(ScrollPhysics? ancestor) =>
      _IconGridPhysics(parent: buildParent(ancestor));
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
  final ScrollController _scroll = ScrollController();
  double _gripTravel = 0;
  final _atlas = ValueNotifier<ui.Image?>(null);

  // A single monochrome texture serves every row and both selection colors.
  // Build in small batches while the sheet opens. Early frames can still
  // draw live glyphs before the texture is ready.
  Future<void> _prepareAtlas() async {
    final icons = HabitTaskIconList.picker;
    final rowCount = (icons.length + _atlasColumns - 1) ~/ _atlasColumns;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var index = 0; index < icons.length; index++) {
      if (index % 32 == 0) {
        await SchedulerBinding.instance.endOfFrame;
        if (!mounted) {
          recorder.endRecording().dispose();
          return;
        }
      }
      final glyph = _IconGlyph.of(icons[index], const Color(0xffffffff));
      final center = _atlasCell(index).center;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.scale(_atlasRatio);
      glyph.paint(canvas, Offset(-glyph.width / 2, -glyph.height / 2));
      canvas.restore();
    }
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(
        _atlasColumns * _atlasCellSize,
        rowCount * _atlasCellSize,
      );
      if (mounted) {
        _atlas.value = image;
      } else {
        image.dispose();
      }
    } on Exception {
      // Keep the live glyphs if the graphics backend cannot allocate an atlas.
    } finally {
      picture.dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_prepareAtlas());
    _pressCtrl.addStatusListener((status) {
      // Палец отпущен, сжатие доиграло до нуля — снимаем канал с плитки.
      if (status == AnimationStatus.dismissed) _pressIndex.value = null;
    });
  }

  @override
  void dispose() {
    _atlas.value?.dispose();
    _atlas.dispose();
    _scroll.dispose();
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

  /// Палец поехал — это прокрутка, а не тап. Снимаем плитку сразу, не гоняя
  /// обратную анимацию и накладку поверх каждого кадра листания.
  void _cancelPress(int index) {
    if (_pressIndex.value != index) return;
    _pressCtrl.stop();
    _pressCtrl.value = 0;
    _pressIndex.value = null;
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

  void _selectIndex(int index) {
    _pressIndex.value = null;
    Navigator.pop(context, HabitTaskIconList.picker[index].codePoint);
  }

  /// Сжатая плитка рисуется одной накладкой поверх списка: во время анимации
  /// нажатия не перестраивается и не перерисовывается ни один ряд.
  Widget _buildPressedOverlay({
    required List<IconData> icons,
    required int columns,
    required double tileWidth,
    required double tileHeight,
    required double gap,
    required Color normalFill,
    required Color selectedFill,
    required Color selectedBorder,
    required Color normalIcon,
  }) {
    return ValueListenableBuilder<int?>(
      valueListenable: _pressIndex,
      builder: (context, index, _) {
        if (index == null) return const SizedBox.shrink();
        final icon = icons[index];
        final col = index % columns;
        final row = index ~/ columns;
        final origin = Offset(
          col * (tileWidth + gap),
          row * (tileHeight + gap),
        );
        return Positioned(
          left: 0,
          top: 0,
          width: tileWidth,
          height: tileHeight,
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _scroll,
              builder: (context, child) {
                final offset = _scroll.hasClients ? _scroll.offset : 0.0;
                // Transform двигает только отрисовку: Positioned и размеры
                // постоянны, поэтому Stack и ListView не переразмечаются.
                return Transform.translate(
                  offset: origin - Offset(0, offset),
                  child: child,
                );
              },
              child: ScaleTransition(
                key: const ValueKey('icon_picker_pressed_tile'),
                scale: _pressScale,
                child: _IconTileBox(
                  icon: icon,
                  selected: icon.codePoint == widget.selectedCodePoint,
                  normalFill: normalFill,
                  selectedFill: selectedFill,
                  selectedBorder: selectedBorder,
                  normalIcon: normalIcon,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final icons = HabitTaskIconList.picker;
    final normalFill = scheme.surfaceContainerHighest;
    final selectedFill = scheme.primary.withValues(alpha: 0.2);
    final selectedBorder = scheme.primary;
    final normalIcon = scheme.onSurface;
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
              // Keep stock clamping end to end, including slow drag resumes,
              // and bring back the stretching edge by ourselves.
              behavior: const _IconGridScrollBehavior().copyWith(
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
                  // Each row is ONE custom-painted widget and ONE repaint
                  // boundary: no per-tile State/Animation/Icon/Paragraph is
                  // created while the list scrolls.
                  return Stack(
                    children: [
                      NotificationListener<ScrollNotification>(
                        // Листание сетки поверх живого фона: декор полностью
                        // замолкает на время прокрутки, чтобы не отнимать
                        // кадры у самой сетки.
                        onNotification: (_) {
                          markScrollMotion();
                          return false;
                        },
                        child: ListView.builder(
                          key: const ValueKey('icon_picker_rows'),
                          controller: _scroll,
                          itemExtent: tileHeight + gap,
                          primary: false,
                          padding: EdgeInsets.zero,
                          // Clamping без «мёртвой зоны» iOS, но с потолком
                          // скорости флика (см. _IconGridPhysics).
                          physics: const _IconGridPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          // The glyph texture is already ready when a row
                          // comes into view. Prefetch only nearby row layout.
                          scrollCacheExtent: ScrollCacheExtent.pixels(
                            3 * (tileHeight + gap),
                          ),
                          addAutomaticKeepAlives: false,
                          itemCount: rows,
                          itemBuilder: (context, row) {
                            final first = row * columns;
                            final count = (icons.length - first).clamp(
                              0,
                              columns,
                            );
                            return Padding(
                              key: ValueKey('icon_picker_row_$row'),
                              padding: const EdgeInsets.only(bottom: gap),
                              child: _IconRow(
                                icons: icons,
                                first: first,
                                count: count,
                                tileWidth: tileWidth,
                                tileHeight: tileHeight,
                                gap: gap,
                                selectedCodePoint: widget.selectedCodePoint,
                                pressedIndex: _pressIndex,
                                atlas: _atlas,
                                normalFill: normalFill,
                                selectedFill: selectedFill,
                                selectedBorder: selectedBorder,
                                normalIcon: normalIcon,
                                onPressStart: _startPress,
                                onPressEnd: _endPress,
                                onPressCancel: _cancelPress,
                                onSelect: _selectIndex,
                              ),
                            );
                          },
                        ),
                      ),
                      _buildPressedOverlay(
                        icons: icons,
                        columns: columns,
                        tileWidth: tileWidth,
                        tileHeight: tileHeight,
                        gap: gap,
                        normalFill: normalFill,
                        selectedFill: selectedFill,
                        selectedBorder: selectedBorder,
                        normalIcon: normalIcon,
                      ),
                    ],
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

const double _tileIconSize = 18;
const double _tileRadius = 10;

/// Внешний вид одной плитки для накладки нажатия. Ряды рисуют себя тем же
/// набором цветов и радиусов в [_IconRowPainter].
class _IconTileBox extends StatelessWidget {
  final IconData icon;
  final bool selected;
  final Color normalFill;
  final Color selectedFill;
  final Color selectedBorder;
  final Color normalIcon;

  const _IconTileBox({
    required this.icon,
    required this.selected,
    required this.normalFill,
    required this.selectedFill,
    required this.selectedBorder,
    required this.normalIcon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: selected ? selectedFill : normalFill,
        borderRadius: BorderRadius.circular(_tileRadius),
        border: selected ? Border.all(color: selectedBorder, width: 2) : null,
      ),
      child: Icon(
        icon,
        size: _tileIconSize,
        color: selected ? selectedBorder : normalIcon,
      ),
    );
  }
}

/// Один ряд сетки: восемь иконок рисуются одним [CustomPaint] и одним
/// [RepaintBoundary] списка. При прокрутке создаётся только этот лёгкий
/// виджет на ряд, а не восемь State/Listener/Icon на каждую новую строку.
class _IconRow extends StatefulWidget {
  final List<IconData> icons;
  final ValueListenable<ui.Image?> atlas;
  final int first;
  final int count;
  final double tileWidth;
  final double tileHeight;
  final double gap;
  final int selectedCodePoint;
  final ValueListenable<int?> pressedIndex;
  final Color normalFill;
  final Color selectedFill;
  final Color selectedBorder;
  final Color normalIcon;
  final void Function(int index) onPressStart;
  final void Function(int index) onPressEnd;
  final void Function(int index) onPressCancel;
  final void Function(int index) onSelect;

  const _IconRow({
    required this.icons,
    required this.atlas,
    required this.first,
    required this.count,
    required this.tileWidth,
    required this.tileHeight,
    required this.gap,
    required this.selectedCodePoint,
    required this.pressedIndex,
    required this.normalFill,
    required this.selectedFill,
    required this.selectedBorder,
    required this.normalIcon,
    required this.onPressStart,
    required this.onPressEnd,
    required this.onPressCancel,
    required this.onSelect,
  });

  @override
  State<_IconRow> createState() => _IconRowState();
}

class _IconRowState extends State<_IconRow> {
  /// Локальный индекс сжатой плитки в этом ряду (или null). Уведомляет
  /// только CustomPainter своего ряда, поэтому анимация нажатия не трогает
  /// остальные ряды и не вызывает setState.
  final ValueNotifier<int?> _pressedLocal = ValueNotifier<int?>(null);
  int? _feedbackPointer;
  Offset _feedbackOrigin = Offset.zero;
  int? _feedbackIndex;

  @override
  void initState() {
    super.initState();
    widget.pressedIndex.addListener(_syncPressed);
    _syncPressed();
  }

  @override
  void didUpdateWidget(covariant _IconRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pressedIndex != widget.pressedIndex) {
      oldWidget.pressedIndex.removeListener(_syncPressed);
      widget.pressedIndex.addListener(_syncPressed);
    }
    _syncPressed();
  }

  void _syncPressed() {
    final index = widget.pressedIndex.value;
    final local =
        index != null &&
            index >= widget.first &&
            index < widget.first + widget.count
        ? index - widget.first
        : null;
    if (_pressedLocal.value != local) _pressedLocal.value = local;
  }

  @override
  void dispose() {
    widget.pressedIndex.removeListener(_syncPressed);
    _pressedLocal.dispose();
    super.dispose();
  }

  int? _columnAt(Offset local) {
    final stride = widget.tileWidth + widget.gap;
    if (local.dy < 0 ||
        local.dy > widget.tileHeight ||
        local.dx < 0 ||
        stride <= 0) {
      return null;
    }
    final col = local.dx ~/ stride;
    if (col >= widget.count) return null;
    if (local.dx - col * stride > widget.tileWidth) return null;
    return col;
  }

  void _endFeedback(int pointer, {bool cancel = false}) {
    if (_feedbackPointer != pointer) return;
    _feedbackPointer = null;
    final index = _feedbackIndex;
    _feedbackIndex = null;
    if (index == null) return;
    if (cancel) {
      widget.onPressCancel(index);
    } else {
      widget.onPressEnd(index);
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton || _feedbackPointer != null) {
      return;
    }
    final col = _columnAt(event.localPosition);
    if (col == null) return;
    final index = widget.first + col;
    _feedbackPointer = event.pointer;
    _feedbackOrigin = event.position;
    _feedbackIndex = index;
    widget.onPressStart(index);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if ((event.position - _feedbackOrigin).distanceSquared > 49) {
      _endFeedback(event.pointer, cancel: true);
    }
  }

  void _onTapUp(TapUpDetails details) {
    final col = _columnAt(details.localPosition);
    if (col == null) return;
    widget.onSelect(widget.first + col);
  }

  @override
  Widget build(BuildContext context) {
    final rowWidth =
        widget.count * widget.tileWidth +
        (widget.count - 1).clamp(0, 7) * widget.gap;
    return Listener(
      behavior: HitTestBehavior.opaque,
      // This is visual feedback only: the tap and scroll still arbitrate
      // normally. Respond immediately instead of waiting for the tap deadline.
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (event) => _endFeedback(event.pointer),
      onPointerCancel: (event) => _endFeedback(event.pointer),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _onTapUp,
        child: CustomPaint(
          size: Size(rowWidth, widget.tileHeight),
          painter: _IconRowPainter(
            icons: widget.icons,
            atlas: widget.atlas,
            first: widget.first,
            count: widget.count,
            tileWidth: widget.tileWidth,
            tileHeight: widget.tileHeight,
            gap: widget.gap,
            selectedCodePoint: widget.selectedCodePoint,
            pressedLocal: _pressedLocal,
            normalFill: widget.normalFill,
            selectedFill: widget.selectedFill,
            selectedBorder: widget.selectedBorder,
            normalIcon: widget.normalIcon,
            onSelect: widget.onSelect,
          ),
        ),
      ),
    );
  }
}

class _IconRowPainter extends CustomPainter {
  final List<IconData> icons;
  final ValueListenable<ui.Image?> atlas;
  final int first;
  final int count;
  final double tileWidth;
  final double tileHeight;
  final double gap;
  final int selectedCodePoint;
  final ValueListenable<int?> pressedLocal;
  final Color normalFill;
  final Color selectedFill;
  final Color selectedBorder;
  final Color normalIcon;
  final void Function(int index) onSelect;

  _IconRowPainter({
    required this.icons,
    required this.atlas,
    required this.first,
    required this.count,
    required this.tileWidth,
    required this.tileHeight,
    required this.gap,
    required this.selectedCodePoint,
    required this.pressedLocal,
    required this.normalFill,
    required this.selectedFill,
    required this.selectedBorder,
    required this.normalIcon,
    required this.onSelect,
  }) : super(repaint: Listenable.merge([pressedLocal, atlas]));

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..style = PaintingStyle.fill;
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final pressed = pressedLocal.value;
    final image = atlas.value;
    final glyphPaint = Paint()..filterQuality = FilterQuality.low;
    for (var col = 0; col < count; col++) {
      // Сжатую плитку поверх ряда рисует накладка нажатия.
      if (col == pressed) continue;
      final rect = Rect.fromLTWH(
        col * (tileWidth + gap),
        0,
        tileWidth,
        tileHeight,
      );
      final icon = icons[first + col];
      final selected = icon.codePoint == selectedCodePoint;
      fill.color = selected ? selectedFill : normalFill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(_tileRadius)),
        fill,
      );
      if (selected) {
        border.color = selectedBorder;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect.deflate(1),
            const Radius.circular(_tileRadius - 1),
          ),
          border,
        );
      }
      final ink = selected ? selectedBorder : normalIcon;
      if (image != null) {
        glyphPaint.colorFilter = ColorFilter.mode(ink, BlendMode.srcIn);
        canvas.drawImageRect(
          image,
          _atlasCell(first + col),
          Rect.fromCenter(center: rect.center, width: 24, height: 24),
          glyphPaint,
        );
      } else {
        final glyph = _IconGlyph.of(icon, ink);
        glyph.paint(
          canvas,
          rect.center - Offset(glyph.width / 2, glyph.height / 2),
        );
      }
    }
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
    return <CustomPainterSemantics>[
      for (var col = 0; col < count; col++)
        CustomPainterSemantics(
          key: ValueKey<int>(first + col),
          rect: Rect.fromLTWH(
            col * (tileWidth + gap),
            0,
            tileWidth,
            tileHeight,
          ),
          properties: SemanticsProperties(
            button: true,
            selected: icons[first + col].codePoint == selectedCodePoint,
            onTap: () => onSelect(first + col),
          ),
        ),
    ];
  };

  @override
  bool shouldRepaint(covariant _IconRowPainter oldDelegate) {
    return oldDelegate.atlas != atlas ||
        oldDelegate.icons != icons ||
        oldDelegate.first != first ||
        oldDelegate.count != count ||
        oldDelegate.tileWidth != tileWidth ||
        oldDelegate.tileHeight != tileHeight ||
        oldDelegate.gap != gap ||
        oldDelegate.selectedCodePoint != selectedCodePoint ||
        oldDelegate.normalFill != normalFill ||
        oldDelegate.selectedFill != selectedFill ||
        oldDelegate.selectedBorder != selectedBorder ||
        oldDelegate.normalIcon != normalIcon;
  }
}

const _atlasColumns = 16;
const _atlasRatio = 3.0;
const _atlasCellSize = 72;
Rect _atlasCell(int index) => Rect.fromLTWH(
  (index % _atlasColumns * _atlasCellSize).toDouble(),
  (index ~/ _atlasColumns * _atlasCellSize).toDouble(),
  _atlasCellSize.toDouble(),
  _atlasCellSize.toDouble(),
);

/// Готовые [TextPainter] для глифов MaterialIcons. Раскладка каждого глифа
/// считается один раз на цвет, а не при каждом входе ряда в видимую область.
class _IconGlyph {
  static final Map<(int, String?, String?, int), TextPainter> _cache = {};

  static TextPainter of(IconData icon, Color color) {
    final key = (
      icon.codePoint,
      icon.fontFamily,
      icon.fontPackage,
      color.toARGB32(),
    );
    final cached = _cache[key];
    if (cached != null) return cached;
    return _cache[key] = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          inherit: false,
          color: color,
          fontSize: _tileIconSize,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontFamilyFallback: icon.fontFamilyFallback,
          height: 1.0,
          leadingDistribution: TextLeadingDistribution.even,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
  }
}
