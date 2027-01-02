import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/rendering.dart'
    show RenderFlex, FlexParentData, PaintingContext, PipelineOwner;
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../utils/icon_map.dart';
import '../utils/design_tokens.dart';
import '../utils/app_sheet_style.dart';
import '../utils/steady_scroll_physics.dart';
import '../utils/ambient_loop.dart' show markScrollMotion;

const _columns = 8;
const _rowsPerBlock = 6;
const _blockSize = _columns * _rowsPerBlock;
const _pickerImage = ExactAssetImage('assets/picker.webp');

/// The dense catalogue is read by scanning, not paging across a timeline.
/// Retain direct drag motion and the native edge spring, but never stack the
/// momentum of successive flicks. Cap the release (not the finger speed).
class _PickerScrollPhysics extends SteadyScrollPhysics {
  const _PickerScrollPhysics({super.parent});

  @override
  _PickerScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _PickerScrollPhysics(parent: buildParent(ancestor));

  @override
  double get maxFlingVelocity => 1140;

  @override
  double carriedMomentum(double existingVelocity) => 0;
}

/// Keep the ten small display lists alive without laying out a sliver on
/// every drag tick. Only switch the submitted layers at block boundaries.
class _AtlasColumn extends MultiChildRenderObjectWidget {
  const _AtlasColumn({
    required this.scroll,
    required this.extent,
    required this.viewport,
    required super.children,
  });
  final ScrollController scroll;
  final double extent;
  final double viewport;
  @override
  _RenderAtlasColumn createRenderObject(BuildContext context) =>
      _RenderAtlasColumn(scroll, extent, viewport);
  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAtlasColumn renderObject,
  ) {
    renderObject.configure(scroll, extent, viewport);
  }
}

class _RenderAtlasColumn extends RenderFlex {
  _RenderAtlasColumn(this._scroll, this._extent, this._viewport)
    : super(
        direction: Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
      );
  ScrollController _scroll;
  double _extent;
  double _viewport;
  (int, int)? _painted;

  @override
  bool get isRepaintBoundary => true;
  (int, int) get _window {
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    return (
      ((offset - _extent * .32) / _extent).floor(),
      ((offset + _viewport + _extent * .32) / _extent).ceil(),
    );
  }

  void _moved() {
    if (_painted != _window) markNeedsPaint();
  }

  void configure(ScrollController scroll, double extent, double viewport) {
    if (_scroll != scroll && attached) {
      _scroll.removeListener(_moved);
      scroll.addListener(_moved);
    }
    _scroll = scroll;
    _extent = extent;
    _viewport = viewport;
    _moved();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scroll.addListener(_moved);
  }

  @override
  void detach() {
    _scroll.removeListener(_moved);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final window = _window;
    _painted = window;
    var child = firstChild;
    for (var i = 0; child != null && i < window.$2; i++) {
      final data = child.parentData! as FlexParentData;
      if (i >= window.$1) context.paintChild(child, offset + data.offset);
      child = data.nextSibling;
    }
  }
}

class IconPickerSheet extends StatefulWidget {
  final int selectedCodePoint;
  final VoidCallback? onDismissGrip;
  const IconPickerSheet({
    super.key,
    required this.selectedCodePoint,
    this.onDismissGrip,
  });

  // Decode the sheet atlas while the editor is idle, before the first tap.
  static void warmUp(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) {
        precacheImage(_pickerImage, context, onError: (_, _) {});
    }
    });
  }

  static Future<int?> show(BuildContext context, int currentCodePoint) {
    // Start decoding before the first frame of the route transition.
    precacheImage(_pickerImage, context, onError: (_, _) {});
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      // Give grid scroll and route dismissal separate gesture surfaces.
      enableDrag: false,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      // Та же пружинная шторка, что у мини-чата Ады.
      sheetAnimationStyle: appSheetStyle().copyWith(
        duration: const Duration(milliseconds: 450),
        reverseDuration: const Duration(milliseconds: 360),
        curve: Curves.easeInOutSine,
        reverseCurve: Curves.easeInOutSine,
      ),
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
  // Only the pressed tile needs an animation controller.
  late final AnimationController _pressCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    reverseDuration: const Duration(milliseconds: 470),
  );
  late final Animation<double> _pressScale =
      Tween<double>(begin: 1.0, end: 0.87).animate(
        CurvedAnimation(
          parent: _pressCtrl,
          curve: Curves.easeInOutSine,
          reverseCurve: Curves.easeInOutSine,
        ),
      );

  /// Индекс плитки, к которой сейчас применён канал нажатия. Индекс, а не
  /// сама иконка: порядок `HabitTaskIconList.picker` за время жизни шторки
  /// не меняется.
  final ValueNotifier<int?> _pressIndex = ValueNotifier<int?>(null);
  final ScrollController _scroll = ScrollController();
  double _gripTravel = 0;
  // The framework image cache shares the decoded atlas between sheets.
  // Never lay out the whole font catalogue during a drag.
  late final ImageStream _stream;
  late final ImageStreamListener _listener;
  ImageInfo? _atlas;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _stream = _pickerImage.resolve(ImageConfiguration.empty);
    _listener = ImageStreamListener(
      (info, synchronous) {
        _atlas?.dispose();
        _atlas = info;
        if (!synchronous) setState(() {});
      },
      onError: (error, stack) {
        setState(() => _failed = true);
      },
    );
    _stream.addListener(_listener);
    _pressCtrl.addStatusListener((status) {
      // Палец отпущен, сжатие доиграло до нуля — снимаем канал с плитки.
      if (status == AnimationStatus.dismissed) _pressIndex.value = null;
    });
  }

  @override
  void dispose() {
    _stream.removeListener(_listener);
    _atlas?.dispose();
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

  /// При длинном зажатии плавно отпускаем. У быстрого свайпа сжатие незаметно.
  void _cancelPress(int index) {
    if (_pressIndex.value != index) return;
    if (_pressCtrl.value > .12) {
      _endPress(index);
      return;
    }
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
                child: ExcludeSemantics(
                  child: CustomPaint(
                    painter: _IconBlockPainter(
                      icons: icons,
                      atlas: _atlas?.image,
                      fallback: _failed,
                      first: index,
                      count: 1,
                      tileWidth: tileWidth,
                      tileHeight: tileHeight,
                      gap: gap,
                      selectedCodePoint: widget.selectedCodePoint,
                      pressedLocal: null,
                      normalFill: normalFill,
                      selectedFill: selectedFill,
                      selectedBorder: selectedBorder,
                      normalIcon: normalIcon,
                      onSelect: _selectIndex,
                    ),
                  ),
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
    final selectedFill = Color.alphaBlend(
      scheme.primary.withValues(alpha: 0.2),
      scheme.surface,
    );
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
            child: LayoutBuilder(
              builder: (context, constraints) {
                const columns = _columns;
                const gap = 6.0;
                final tileWidth =
                    ((constraints.maxWidth - gap * (columns - 1)) / columns)
                        .clamp(0.0, double.infinity);
                final tileHeight = tileWidth / 1.05;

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
                      child: SingleChildScrollView(
                        key: const ValueKey('icon_picker_rows'),
                        controller: _scroll,
                        primary: false,
                        physics: const _PickerScrollPhysics(
                          parent: BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                        ),
                        child: _AtlasColumn(
                          scroll: _scroll,
                          viewport: constraints.maxHeight,
                          extent: _rowsPerBlock * (tileHeight + gap),
                          children: [
                            for (
                              var first = 0;
                              first < icons.length;
                              first += _blockSize
                            )
                              RepaintBoundary(
                                key: ValueKey('icon_picker_block_$first'),
                                child: _IconBlock(
                                  icons: icons,
                                  first: first,
                                  count: (icons.length - first).clamp(
                                    0,
                                    _blockSize,
                                  ),
                                  tileWidth: tileWidth,
                                  tileHeight: tileHeight,
                                  gap: gap,
                                  selectedCodePoint: widget.selectedCodePoint,
                                  pressedIndex: _pressIndex,
                                  atlas: _atlas?.image,
                                  fallback: _failed,
                                  normalFill: normalFill,
                                  selectedFill: selectedFill,
                                  selectedBorder: selectedBorder,
                                  normalIcon: normalIcon,
                                  onPressStart: _startPress,
                                  onPressEnd: _endPress,
                                  onPressCancel: _cancelPress,
                                  onSelect: _selectIndex,
                                ),
                              ),
                          ],
                        ),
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
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

const double _tileIconSize = 18;
const double _tileRadius = 10;

/// A block isolates press feedback from the rest of the catalogue.
class _IconBlock extends StatefulWidget {
  final List<IconData> icons;
  final ui.Image? atlas;
  final bool fallback;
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

  const _IconBlock({
    required this.icons,
    required this.atlas,
    required this.fallback,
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
  State<_IconBlock> createState() => _IconBlockState();
}

class _IconBlockState extends State<_IconBlock> {
  /// Локальный индекс сжатой плитки в блоке (или null). Уведомляет
  /// только CustomPainter своего блока, поэтому анимация нажатия не трогает
  /// остальные блоки и не вызывает setState.
  final ValueNotifier<int?> _pressedLocal = ValueNotifier<int?>(null);
  int? _feedbackPointer;
  Offset _feedbackOrigin = Offset.zero;
  int? _feedbackIndex;
  int? _tapIndex;

  @override
  void initState() {
    super.initState();
    widget.pressedIndex.addListener(_syncPressed);
    _syncPressed();
  }

  @override
  void didUpdateWidget(covariant _IconBlock oldWidget) {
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

  int? _indexAt(Offset local) {
    final dx = widget.tileWidth + widget.gap;
    final dy = widget.tileHeight + widget.gap;
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx % dx >= widget.tileWidth ||
        local.dy % dy >= widget.tileHeight) {
      return null;
    }
    final col = local.dx ~/ dx;
    final index = (local.dy ~/ dy) * _columns + col;
    return col < _columns && index < widget.count ? widget.first + index : null;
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
    final index = _tapIndex = _indexAt(event.localPosition);
    if (index == null) return;
    _feedbackPointer = event.pointer;
    _feedbackOrigin = event.position;
    _feedbackIndex = index;
    widget.onPressStart(index);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_feedbackPointer == event.pointer &&
        (event.position - _feedbackOrigin).distanceSquared > 49) {
      _tapIndex = null;
      _endFeedback(event.pointer, cancel: true);
    }
  }

  void _onTapUp(TapUpDetails details) {
    final index = _indexAt(details.localPosition);
    if (index != null && index == _tapIndex) widget.onSelect(index);
    _tapIndex = null;
  }

  @override
  Widget build(BuildContext context) {
    final rows = (widget.count + _columns - 1) ~/ _columns;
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
        onTapCancel: () => _tapIndex = null,
        child: CustomPaint(
          isComplex: true,
          size: Size(double.infinity, rows * (widget.tileHeight + widget.gap)),
          painter: _IconBlockPainter(
            icons: widget.icons,
            atlas: widget.atlas,
            fallback: widget.fallback,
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

class _IconBlockPainter extends CustomPainter {
  final List<IconData> icons;
  final ui.Image? atlas;
  final bool fallback;
  final int first;
  final int count;
  final double tileWidth;
  final double tileHeight;
  final double gap;
  final int selectedCodePoint;
  final ValueListenable<int?>? pressedLocal;
  final Color normalFill;
  final Color selectedFill;
  final Color selectedBorder;
  final Color normalIcon;
  final void Function(int index) onSelect;

  _IconBlockPainter({
    required this.icons,
    required this.atlas,
    required this.fallback,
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
  }) : super(repaint: pressedLocal);

  // Prepack backgrounds and glyphs into one native batch per block. A
  // cancelled press changes only the alpha of that tile's sprites.
  late final _batch = _pack();
  int? _hidden;
  final _paint = Paint()..filterQuality = FilterQuality.low;

  (Float32List, Float32List, Int32List, List<int>) _pack() {
    final starts = <int>[];
    final length = count * 2 + (icons.skip(first).take(count).where(
      (icon) => icon.codePoint == selectedCodePoint,
    ).length);
    final transforms = Float32List(length * 4);
    final sources = Float32List(length * 4);
    final colors = Int32List(length);
    var n = 0;
    void sprite(Rect source, double scale, Offset origin, Color color) {
      final k = n * 4;
      transforms[k] = scale;
      transforms[k + 2] = origin.dx;
      transforms[k + 3] = origin.dy;
      sources[k] = source.left;
      sources[k + 1] = source.top;
      sources[k + 2] = source.right;
      sources[k + 3] = source.bottom;
      colors[n++] = color.toARGB32();
    }
    for (var i = 0; i < count; i++) {
      starts.add(n);
      final r = _tileRect(i);
      final selected = icons[first + i].codePoint == selectedCodePoint;
      if (selected) sprite(_atlasTile, r.width / 68, r.topLeft, selectedBorder);
      final tile = selected ? r.deflate(2) : r;
      sprite(_atlasTile, tile.width / 68, tile.topLeft,
          selected ? selectedFill : normalFill);
      sprite(_atlasCell(first + i), 1 / 3, r.center - const Offset(12, 12),
          selected ? selectedBorder : normalIcon);
    }
    starts.add(n);
    return (transforms, sources, colors, starts);
  }

  late final _colors = Int32List.fromList(_batch.$3);

  @override
  void paint(Canvas canvas, Size size) {
    final pressed = pressedLocal?.value;
    final image = atlas;
    if (image != null) {
      final (transforms, sources, colors, starts) = _batch;
      if (_hidden != pressed) {
        if (_hidden != null) _colors.setAll(0, colors);
        if (pressed != null) {
          _colors.fillRange(starts[pressed], starts[pressed + 1], 0);
        }
        _hidden = pressed;
      }
      canvas.drawRawAtlas(image, transforms, sources, _colors,
          BlendMode.modulate, null, _paint);
      return;
    }
    final fill = Paint();
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var i = 0; i < count; i++) {
      if (i == pressed) continue;
      final rect = _tileRect(i);
      final icon = icons[first + i];
      final selected = icon.codePoint == selectedCodePoint;
      final ink = selected ? selectedBorder : normalIcon;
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
      if (!fallback) continue;
      final glyph = _IconGlyph.of(icon, ink);
      glyph.paint(
        canvas,
        rect.center - Offset(glyph.width / 2, glyph.height / 2),
      );
    }
  }

  Rect _tileRect(int index) => Rect.fromLTWH(
    index % _columns * (tileWidth + gap),
    index ~/ _columns * (tileHeight + gap),
    tileWidth,
    tileHeight,
  );

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
    return <CustomPainterSemantics>[
      for (var col = 0; col < count; col++)
        CustomPainterSemantics(
          key: ValueKey<int>(first + col),
          rect: _tileRect(col),
          properties: SemanticsProperties(
            button: true,
            selected: icons[first + col].codePoint == selectedCodePoint,
            onTap: () => onSelect(first + col),
          ),
        ),
    ];
  };

  @override
  bool shouldRepaint(covariant _IconBlockPainter oldDelegate) {
    return oldDelegate.atlas != atlas ||
        oldDelegate.fallback != fallback ||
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

final _atlasTile =
    _atlasCell(HabitTaskIconList.picker.length).topLeft + const Offset(2, 2) &
    const Size(68, 68 / 1.05);

const _atlasColumns = 24;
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
