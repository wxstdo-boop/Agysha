import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        DelayedMultiDragGestureRecognizer,
        Drag,
        DragEndDetails,
        DragUpdateDetails,
        GestureMultiDragStartCallback;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import 'smooth_hover.dart';
import 'stagger_in.dart';

/// Красивый drag-proxy для ReorderableListView.
///
/// Главное правило: прокси рисует карточку РОВНО в тех же габаритах, что и
/// в списке — ни сужения, ни сдвига. Иначе текст с мягким переносом
/// (softWrap) ПЕРЕТЕКАЕТ на другие строки прямо во время драга (визуально
/// «строки меняют расположение»), а при отпускании карточка «прыгает»
/// обратно в исходную раскладку.
///
/// Обводка-«кольцо» рисуется через foregroundDecoration ПОВЕРХ карточки —
/// она не участвует в layout и не меняет ширину. Подъём — лёгкий scale
/// 1.02 с той же кривой easeOut, что у drop-анимации ReorderableListView,
/// поэтому при отпускании масштаб и скольжение на место движутся синхронно.
Widget buildDragProxy(
  Widget child,
  ThemeData theme,
  Animation<double> animation, {
  double borderRadius = 20,
  bool softLift = false,
  // Если задан — прокси репортит свою глобальную Y-координату на каждом
  // кадре движения и сбрасывает её в null при размонтировании (конец
  // драга, включая отмену). Экран использует это, чтобы заголовки секций
  // мягко «расступались», когда карточка проходит сквозь них.
  ValueChanged<double?>? onPosition,
  // Глобальная полоса, за которую карточка не выезжает. Нужна секциям
  // привычек: палец может уйти в чужой список, сама карточка — нет.
  Rect? Function()? clampY,
}) {
  // Перетаскиваемый элемент монтируется в оверлее ЗАНОВО (новые State),
  // поэтому каскадная входная анимация (StaggerIn) проигрывалась бы ещё
  // раз прямо во время драга. Подавляем вход на время монтирования прокси
  // и снимаем флаг после кадра.
  StaggerIn.suppressEntrance = true;
  // Прокси-копия карточки стартует БЕЗ эффекта нажатия SmoothHover,
  // а живая карточка в списке сбрасывает своё зажатие (см. SmoothHover).
  SmoothHover.dragProxyCount.value++;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    StaggerIn.suppressEntrance = false;
    SmoothHover.dragProxyCount.value--;
  });
  // САМА КАРТОЧКА СТАТИЧНА, АНИМИРУЕТСЯ ТОЛЬКО МАСШТАБ И АЛЬФА КОЛЬЦА.
  //
  // Раньше тень, обводка и содержимое пересобирались и перерисовывались
  // КАЖДЫЙ кадр драга (Material.elevation + border + child в одном билдере
  // AnimatedBuilder). На слабом GPU размытая тень и обводка, перерисованные
  // 60 раз в секунду, и читались как «при драге подтормаживает».
  //
  // Теперь оформление карточки (тень, фон, содержимое) собрано ОДИН раз в
  // [RepaintBoundary] и передано как `child` — AnimatedBuilder на каждом
  // кадре лишь меняет матрицу Transform.scale и альфу кольца. Тяжёлое
  // поддерево при этом НЕ пересобирается.
  //
  // Кольцо-выделение живёт ОТДЕЛЬНЫМ слоем поверх карточки: раньше оно было
  // постоянным и «вспыхивало» мгновенно, а при отпускании гасло рывком —
  // именно это читалось как «выделение неплавное». Теперь его альфа едет
  // вместе с анимацией подъёма/возврата (0 → 0.45 → 0), поэтому и появление,
  // и отпускание идут мягко. Сама карточка остаётся непрозрачной: на
  // отпускании прокси скользит к своему месту, и просвечивающая живая
  // карточка «двоилась» бы.
  final proxy = AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final t = Curves.easeInOutCubic.transform(
        (softLift ? animation.value : animation.value).clamp(0.0, 1.0),
      );
      final scale = 1.0 + (softLift ? 0.006 : 0.02) * t;
      final ringAlpha = 0.45 * (softLift ? t : animation.value);
      return Transform.scale(
        scale: scale,
        child: Stack(
          children: [
            child!,
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(borderRadius),
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(
                        alpha: ringAlpha,
                      ),
                      width: 2,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
    child: RepaintBoundary(
      // Никакой сплошной подложки под карточкой: Material с заливкой
      // рисовал непрозрачный прямоугольник ПОД содержимым, и при зажатии
      // карточка теряла свой фон (градиент/стекло) — «фон глотается».
      // Тень даёт только скруглённая тень, а сам вид карточки остаётся
      // ровно таким, каким он был в списке.
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: theme.colorScheme.primary.withValues(alpha: 0.20),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(borderRadius),
          clipBehavior: Clip.none,
          child: child,
        ),
      ),
    ),
  );
  if (onPosition == null && clampY == null) return proxy;
  return _ProxyPositionReporter(
    onPosition: onPosition ?? (_) {},
    clampY: clampY,
    child: proxy,
  );
}

/// Отслеживает глобальную позицию drag-прокси: репортит верхнюю
/// Y-координату в callback на каждом кадре движения и сбрасывает её
/// в null при снятии прокси — драг кончился (drop ИЛИ отмена).
class _ProxyPositionReporter extends SingleChildRenderObjectWidget {
  final ValueChanged<double?> onPosition;
  final Rect? Function()? clampY;

  const _ProxyPositionReporter({
    required this.onPosition,
    this.clampY,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderProxyPositionReporter(onPosition, clampY);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderProxyPositionReporter renderObject,
  ) {
    renderObject.onPosition = onPosition;
    renderObject.clampY = clampY;
  }
}

class _RenderProxyPositionReporter extends RenderProxyBox {
  ValueChanged<double?> onPosition;
  Rect? Function()? clampY;
  double? _lastY;

  _RenderProxyPositionReporter(this.onPosition, this.clampY);

  /// Порог сообщения о сдвиге, px. Заголовки «расступаются» по Y прокси, и
  /// дёргать их на каждый пиксель незачем: слушатели (ValueListenableBuilder
  /// на каждом заголовке + AnimatedOpacity) пересобираются на КАЖДОМ
  /// уведомлении. Шаг в 4 px снимает большую часть пересборок при драге —
  /// именно это читалось как «драг привычек тормозит».
  static const double _step = 4.0;

  /// Резиновый запас за границей секции. Первые пиксели почти следуют
  /// за пальцем, дальше карточка вязнет и не уезжает в чужой список.
  static double _rubber(double over) {
    const reach = 26.0;
    return reach * (1 - math.exp(-over.abs() / 84));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var dy = 0.0;
    var pull = 0.0;
    var anchorTop = true;
    final bounds = clampY?.call();
    if (bounds != null && attached && size.height > 0) {
      final top = localToGlobal(Offset.zero).dy;
      final bottom = top + size.height;
      // Мёртвая зона: погрешность оверлея в несколько пикселей не должна
      // дёргать карточку в момент захвата.
      const slack = 16.0;
      if (bounds.top.isFinite && top < bounds.top - slack) {
        final over = (bounds.top - slack) - top;
        dy = _rubber(over);
        pull = dy;
        anchorTop = false;
      }
      if (bounds.bottom.isFinite && bottom + dy > bounds.bottom + slack) {
        final over = (bottom + dy) - (bounds.bottom + slack);
        final give = _rubber(over);
        dy -= give;
        pull = give;
        anchorTop = true;
      }
    }
    if (pull < 0.6) {
      super.paint(context, offset + Offset(0, dy));
    } else {
      // У границы карточка тянется, а не упирается в стену: чуть уже
      // по ширине и длиннее от края секции, углы уезжают мягко.
      final t = (pull / 28).clamp(0.0, 1.0);
      final sx = 1 - 0.04 * t;
      final sy = 1 + 0.075 * t;
      final pivot = anchorTop ? 0.0 : size.height;
      final matrix = Matrix4.identity()
        ..translateByDouble(size.width / 2, pivot, 0, 1)
        ..scaleByDouble(sx, sy, 1, 1)
        ..translateByDouble(-size.width / 2, -pivot, 0, 1);
      context.pushTransform(
        needsCompositing,
        offset + Offset(0, dy),
        matrix,
        super.paint,
      );
    }
    final y = localToGlobal(Offset.zero).dy + dy;
    if (!y.isFinite) return;
    if (_lastY != null && (y - _lastY!).abs() < _step) return;
    _lastY = y;
    // Уведомляем вне фазы paint (post-frame): слушатели делают setState,
    // а во время перерисовки это было бы нарушением.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && _lastY == y) onPosition(y);
    });
  }

  @override
  void detach() {
    // Detach runs during layout/finalization; listeners may rebuild other
    // slivers or already be disposed. Report outside that phase, and let
    // the owner reject a callback from a previous drag.
    super.detach();
    final callback = onPosition;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!attached) callback(null);
    });
  }
}

/// The Flutter sliver wraps the caller's key in a GlobalObjectKey. Passing
/// that outer key to a comparison against ValueKey silently loses moves.
int? dragChildIndex(Key key, Map<String, int> indices, String prefix) {
  final childKey = key is GlobalObjectKey ? key.value : key;
  if (childKey is! ValueKey<String>) return null;
  final value = childKey.value;
  if (!value.startsWith(prefix)) return null;
  return indices[value.substring(prefix.length)];
}

/// A drag overlay may be removed by cancellation, an unchanged drop, or
/// navigation without onReorderItem. Reset session-local caches on unmount.
class DragProxyLifetime extends StatefulWidget {
  const DragProxyLifetime({
    super.key,
    required this.onUnmounted,
    required this.child,
  });

  final VoidCallback onUnmounted;
  final Widget child;

  @override
  State<DragProxyLifetime> createState() => _DragProxyLifetimeState();
}

class _DragProxyLifetimeState extends State<DragProxyLifetime> {
  @override
  void dispose() {
    final callback = widget.onUnmounted;
    WidgetsBinding.instance.addPostFrameCallback((_) => callback());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The stock edge scroller uses the whole proxy rect as its target. A card
/// taller than the viewport therefore overshoots both edges even while the
/// finger is stationary in the middle (and the framework asserts in debug).
/// Keep the built-in gap/drop animation, but opt out of its edge driver
/// while the task handle is driving the same scroll position by the finger.
class FingerReorderScrollPhysics extends AlwaysScrollableScrollPhysics {
  const FingerReorderScrollPhysics(this.skipNativeEdgeScroll, {super.parent});

  final bool Function() skipNativeEdgeScroll;

  @override
  FingerReorderScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      FingerReorderScrollPhysics(
        skipNativeEdgeScroll,
        parent: buildParent(ancestor),
      );

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      !skipNativeEdgeScroll();
}

class FingerReorderDragStartListener extends ReorderableDelayedDragStartListener {
  const FingerReorderDragStartListener({
    super.key,
    required super.index,
    required super.child,
    required this.updateWithoutNativeEdgeScroll,
    this.wholeRow = true,
  });

  final void Function(VoidCallback) updateWithoutNativeEdgeScroll;
  final bool wholeRow;

  double? _rowHeight(BuildContext context) {
    if (wholeRow) return context.size?.height;
    // The habit handle is inside the card; use the full row height, not
    // the 22 dp icon's hitbox.
    double? height;
    context.visitAncestorElements((element) {
      if (element.widget is Card) {
        final box = element.renderObject;
        if (box is RenderBox && box.hasSize) height = box.size.height;
        return false;
      }
      return true;
    });
    return height;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        // A task is reparented by a GlobalKey through the overlay.
        // Never capture ScrollableState or disable this listener during the
        // overlay's build: the same widget returns to the list on cancel/drop.
        final list = SliverReorderableList.maybeOf(context);
        final scrollable = Scrollable.maybeOf(context);
        if (list == null || scrollable == null) return;
        final height = _rowHeight(context);
        final oversized = height != null &&
            height > scrollable.position.viewportDimension * .72;
        final recognizer = oversized
            ? _FingerDragRecognizer(scrollable, updateWithoutNativeEdgeScroll)
            : super.createRecognizer();
        list.startItemDragReorder(
          index: index,
          event: event,
          recognizer: recognizer
            ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context),
        );
      },
      child: child,
    );
  }
}

class _FingerDragRecognizer extends DelayedMultiDragGestureRecognizer {
  _FingerDragRecognizer(this.scrollable, this.updateWithoutNativeEdgeScroll);

  final ScrollableState scrollable;
  final void Function(VoidCallback) updateWithoutNativeEdgeScroll;
  _FingerDrag? _activeDrag;

  @override
  set onStart(GestureMultiDragStartCallback? callback) {
    super.onStart = callback == null
        ? null
        : (position) {
            final drag = callback(position);
            if (drag == null) return null;
            return _activeDrag = _FingerDrag(
              drag,
              scrollable,
              position,
              updateWithoutNativeEdgeScroll,
            );
          };
  }

  @override
  void dispose() {
    // When the list resets its reorder state (e.g. filter changes), the
    // framework disposes the recognizer without forwarding a drag cancel.
    // Recognizer disposal may be inside the framework's own drag reset.
    // Never re-enter scrolling or its listeners from that phase.
    _activeDrag?._stop();
    _activeDrag = null;
    super.dispose();
  }
}

class _FingerDrag extends Drag {
  _FingerDrag(
    this._delegate,
    this._scrollable,
    this._finger,
    this._updateWithoutNativeEdgeScroll,
  );

  final Drag _delegate;
  final ScrollableState _scrollable;
  final void Function(VoidCallback) _updateWithoutNativeEdgeScroll;
  Offset _finger;
  bool _active = true;
  bool _scrolling = false;
  static const _edge = 82.0;

  @override
  void update(DragUpdateDetails details) {
    if (!_active) return;
    _finger = details.globalPosition;
    _updateWithoutNativeEdgeScroll(() => _delegate.update(details));
    if (!_scrolling) unawaited(_scrollAtFinger());
  }

  Future<void> _scrollAtFinger() async {
    _scrolling = true;
    try {
      while (_active && _scrollable.mounted) {
        final box = _scrollable.context.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize || box.size.height < 2) {
          break;
        }
        final localY = box.globalToLocal(_finger).dy;
        if (!localY.isFinite) break;
        final edge = _edge.clamp(1.0, box.size.height / 2);
        final pull =
            ((localY - (box.size.height - edge)) / edge).clamp(0.0, 1.0) -
            ((edge - localY) / edge).clamp(0.0, 1.0);
        final position = _scrollable.position;
        if (!position.haveDimensions) break;
        // A squared ramp avoids a jump at the edge of the active zone.
        final next = (position.pixels + pull * pull.abs() * 16.2).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
        if ((next - position.pixels).abs() < .3) break;
        await position.animateTo(
          next,
          duration: const Duration(milliseconds: 48),
          curve: Curves.linear,
        );
        if (!_active ||
            !_scrollable.mounted ||
            !identical(position, _scrollable.position)) {
          break;
        }
        // Re-evaluate the drop gap after the viewport moves without nudging
        // the overlay, exactly the same as a stationary finger should behave.
        _updateWithoutNativeEdgeScroll(() {
          _delegate.update(DragUpdateDetails(globalPosition: _finger));
        });
      }
    } finally {
      _scrolling = false;
    }
  }

  void _stop() {
    // Let the current short edge step settle. Calling goIdle synchronously
    // from recognizer disposal dispatches notifications while the framework
    // is resetting its drag state. No new step is scheduled after this flag.
    _active = false;
  }

  @override
  void end(DragEndDetails details) {
    if (!_active) return;
    _stop();
    _delegate.end(details);
  }

  @override
  void cancel() {
    if (!_active) return;
    _stop();
    _delegate.cancel();
  }
}

