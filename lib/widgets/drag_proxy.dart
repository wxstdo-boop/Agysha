import 'package:flutter/scheduler.dart';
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

const habitEdgeTravel = 224.0;
const habitLowerTravel = 20.0;

/// The SDK drives both the overlay position and the actual reorder with
/// one controller. Lengthen only its return, keeping the initial lift quick.
/// On SDKs exposing a read-only wrapper, retain the native duration.
void softenDrop(Animation<double> animation) {
  if (animation is AnimationController && animation.reverseDuration == null) {
    animation.reverseDuration = const Duration(milliseconds: 780);
  }
}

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
  softenDrop(animation);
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
  final shadow = RepaintBoundary(
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.primary.withValues(
              alpha: softLift ? .10 : .20,
            ),
            blurStyle: BlurStyle.outer,
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
    ),
  );
  final proxy = AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final t = Curves.easeInOutSine.transform(animation.value.clamp(0.0, 1.0));
      final scale = 1.0 + (softLift ? 0.0 : 0.02) * t;
      final ringAlpha = 0.45 * t;
      return Transform.scale(
        scale: scale,
        child: Stack(
          children: [
            Positioned.fill(
              bottom: softLift ? 8 : 0,
              child: IgnorePointer(
                child: Opacity(opacity: t, child: shadow),
              ),
            ),
            child!,
            Positioned.fill(
              bottom: softLift ? 8 : 0,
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
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(borderRadius),
        clipBehavior: Clip.none,
        child: child,
      ),
    ),
  );
  // Alarms also need the eased flight path, even without a section header.
  return _ProxyPositionReporter(
    animation: animation,
    onPosition: onPosition,
    clampY: clampY,
    child: proxy,
  );
}

Widget smoothDragReturn({
  required Animation<double> animation,
  required Widget child,
}) => _ProxyPositionReporter(
  animation: animation,
  onPosition: null,
  child: child,
);

/// Отслеживает глобальную позицию drag-прокси: репортит верхнюю
/// Y-координату в callback на каждом кадре движения и сбрасывает её
/// в null при снятии прокси — драг кончился (drop ИЛИ отмена).
class _ProxyPositionReporter extends SingleChildRenderObjectWidget {
  final ValueChanged<double?>? onPosition;
  final Rect? Function()? clampY;

  final Animation<double> animation;
  const _ProxyPositionReporter({
    required this.animation,
    required this.onPosition,
    this.clampY,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderProxyPositionReporter(onPosition, clampY, animation);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderProxyPositionReporter renderObject,
  ) {
    renderObject.animation = animation;
    renderObject.onPosition = onPosition;
    renderObject.clampY = clampY;
  }
}

class _RenderProxyPositionReporter extends RenderProxyBox {
  ValueChanged<double?>? onPosition;
  Rect? Function()? clampY;
  double? _lastY;

  Animation<double> animation;
  double? _dragTop;
  double _dragCorrection = 0;
  double? _releaseValue;
  _RenderProxyPositionReporter(this.onPosition, this.clampY, this.animation);

  /// Порог сообщения о сдвиге, px. Заголовки слушаются часто, но не
  /// на каждый пиксель: слишком редкий шаг читался как тормозная
  /// лесенка, слишком частый пересобирал полки на каждом кадре.
  static const double _step = 8.0;

  // Keep the whole card rigid. At the edge, ease only its translation.
  // No velocity is carried through a reversal or into the drop.
  static const _travel = habitEdgeTravel;
  double _target = 0, _offset = 0;
  int? _frame;
  Duration? _stamp;

  void _advance(Duration now) {
    _frame = null;
    if (!attached) return;
    final dt = (now - (_stamp ?? now)).inMicroseconds.clamp(0, 64000);
    _stamp = now;
    _offset += (_target - _offset) * (1 - math.exp(-dt / 106000));
    if ((_target - _offset).abs() < .02) _offset = _target;
    markNeedsPaint();
  }

  double _brake(double pull) {
    if (pull == 0) {
      _offset = _target = 0;
      _stamp = null;
      return 0;
    }
    final limit = pull > 0 ? _travel : habitLowerTravel;
    _target = pull.sign * limit * (1 - math.exp(-pull.abs() / limit));
    if (_target.sign != _offset.sign) _offset = _target * .075;
    if (_target.abs() < _offset.abs()) _offset = _target;
    if (_target != _offset && _frame == null) {
      _stamp = SchedulerBinding.instance.currentFrameTimeStamp;
      _frame = SchedulerBinding.instance.scheduleFrameCallback(_advance);
    }
    return pull - _offset;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final top = localToGlobal(Offset.zero).dy;
    if (!top.isFinite) return;
    final bounds = clampY?.call();
    var pull = 0.0;
    if (bounds != null && size.height > 0) {
      if (top < bounds.top + _travel) {
        pull = bounds.top + _travel - top;
      } else if (top + size.height > bounds.bottom - habitLowerTravel) {
        pull = bounds.bottom - habitLowerTravel - top - size.height;
      }
    }
    double dy;
    if ((animation.status == AnimationStatus.reverse ||
            animation.isDismissed) &&
        _dragTop != null) {
      if (_frame case final id?) {
        SchedulerBinding.instance.cancelFrameCallbackWithId(id);
        _frame = null;
        _stamp = null;
      }
      // Flutter interpolates from the finger's unbounded Y. Return from the
      // last actually painted position instead, with zero speed at touchdown.
      final t = animation.value;
      final raw = Curves.easeOut.transform(t);
      // A quick drop can reverse before the pickup has completed.
      final start = _releaseValue ??= t;
      final smooth = start == 0
          ? 0.0
          : Curves.easeInOutSine.transform((t / start).clamp(0.0, 1.0));
      final delta = _dragTop! - top;
      dy =
          _dragCorrection * smooth +
          (1 - raw < .00001 ? delta : delta * (smooth - raw) / (1 - raw));
    } else {
      _releaseValue = null;
      dy = _brake(pull);
      _dragTop = top;
      _dragCorrection = dy;
    }
    super.paint(context, offset + Offset(0, dy));
    final y = top + dy;
    final report = onPosition;
    if (!y.isFinite || report == null) return;
    if (_lastY != null && (y - _lastY!).abs() < (clampY == null ? _step : 2)) {
      return;
    }
    _lastY = y;
    // Уведомляем вне фазы paint (post-frame): слушатели делают setState,
    // а во время перерисовки это было бы нарушением.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && _lastY == y) report(y);
    });
  }

  @override
  void detach() {
    if (_frame case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    }
    _frame = null;
    _stamp = null;
    // Detach runs during layout/finalization; listeners may rebuild other
    // slivers or already be disposed. Report outside that phase, and let
    // the owner reject a callback from a previous drag.
    super.detach();
    final callback = onPosition;
    if (callback == null) return;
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

class FingerReorderDragStartListener
    extends ReorderableDelayedDragStartListener {
  const FingerReorderDragStartListener({
    super.key,
    required super.index,
    required super.child,
    required this.updateWithoutNativeEdgeScroll,
    this.wholeRow = true,
    this.sectionBounds,
  });

  final void Function(VoidCallback) updateWithoutNativeEdgeScroll;
  final bool wholeRow;
  final Rect? Function()? sectionBounds;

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
        final oversized =
            height != null &&
            height > scrollable.position.viewportDimension * .72;
        final recognizer = oversized || !wholeRow
            ? _FingerDragRecognizer(
                scrollable,
                updateWithoutNativeEdgeScroll,
                sectionBounds,
              )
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
  _FingerDragRecognizer(
    this.scrollable,
    this.updateWithoutNativeEdgeScroll,
    this.sectionBounds,
  );

  final Rect? Function()? sectionBounds;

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
              sectionBounds,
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
    this._sectionBounds,
  );

  final Rect? Function()? _sectionBounds;
  final Drag _delegate;
  final ScrollableState _scrollable;
  final void Function(VoidCallback) _updateWithoutNativeEdgeScroll;
  Offset _finger;
  bool _active = true;
  int? _frame;
  Duration? _lastFrame;
  double _speed = 0;
  static const _edge = 82.0;

  // Touch sampling can exceed the display refresh rate. Reorder scans all
  // mounted rows per update. Keep the full delta but scan once per frame.
  DragUpdateDetails? _pending;

  void _flushMotion() {
    final motion = _pending;
    _pending = null;
    if (motion != null && _scrollable.mounted) {
      _updateWithoutNativeEdgeScroll(() => _delegate.update(motion));
    }
  }

  @override
  void update(DragUpdateDetails details) {
    if (!_active || !_scrollable.mounted) return;
    _finger = details.globalPosition;
    final previous = _pending;
    _pending = previous == null ? details : DragUpdateDetails(
      delta: previous.delta + details.delta,
      sourceTimeStamp: details.sourceTimeStamp,
      globalPosition: _finger,
      localPosition: details.localPosition,
    );
    _schedule();
  }

  void _schedule() {
    if (_active && _frame == null) {
      _frame = SchedulerBinding.instance.scheduleFrameCallback(_scrollAtFinger);
    }
  }

  // One cancellable frame callback. Starting a new animateTo every 48 ms
  // used to compete with reorder, especially while a tall item was removed.
  void _scrollAtFinger(Duration stamp) {
    _frame = null;
    if (!_active || !_scrollable.mounted) return;
    _flushMotion();
    if (!_active || !_scrollable.mounted) return;
    final box = _scrollable.context.findRenderObject();
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        box.size.height < 2) {
      return;
    }
    final y = box.globalToLocal(_finger).dy;
    if (!y.isFinite) return;
    final edge = math.min(_edge, box.size.height / 2);
    final pull =
        ((y - box.size.height + edge) / edge).clamp(0.0, 1.0) -
        ((edge - y) / edge).clamp(0.0, 1.0);
    final bounds = _sectionBounds?.call();
    if (pull == 0 ||
        (bounds != null &&
            ((pull < 0 && _finger.dy <= bounds.top) ||
                (pull > 0 && _finger.dy >= bounds.bottom)))) {
      _speed = 0;
      _lastFrame = null;
      return;
    }
    final pos = _scrollable.position;
    if (!pos.haveDimensions || !pos.hasPixels) return;
    final dt = _lastFrame == null
        ? .016
        : (stamp - _lastFrame!).inMicroseconds.clamp(1, 32000) / 1000000.0;
    _lastFrame = stamp;
    if (_speed * pull < 0) _speed = 0;
    final target = 330 * pull * pull.abs();
    final tau = target.abs() > _speed.abs() ? .14 : .075;
    _speed += (target - _speed) * (1 - math.exp(-dt / tau));
    final next = (pos.pixels + _speed * dt).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if ((next - pos.pixels).abs() < .001) {
      _speed = 0;
      _lastFrame = null;
      return;
    }
    pos.jumpTo(next);
    if (!_active ||
        !_scrollable.mounted ||
        !identical(pos, _scrollable.position)) {
      return;
    }
    _updateWithoutNativeEdgeScroll(
      () => _delegate.update(DragUpdateDetails(globalPosition: _finger)),
    );
    _schedule();
  }

  void _stop() {
    _active = false;
    if (_frame != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(_frame!);
    }
    _frame = null;
  }

  @override
  void end(DragEndDetails details) {
    if (!_active) return;
    _flushMotion();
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
