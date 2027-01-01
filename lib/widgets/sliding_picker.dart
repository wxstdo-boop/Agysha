import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import '../widgets/item_reveal.dart';
import '../widgets/page_spring.dart';
import '../widgets/press_scale.dart';

/// Скользящий выбор «по пунктам»: горизонтальная карусель с центральной
/// привязкой. Свайп влево/вправо плавно переключает пункты; текущий пункт
/// выделен и слегка увеличен, соседние чуть приглушены.
///
/// Применение пункта:
/// - тап по пункту — применяется СРАЗУ (явное намерение), карусель плавно
///   подъезжает к нему;
/// - свайп — применяется, когда карусель ДЕЙСТВИТЕЛЬНО встала. После
///   отпускания ждём баллистику; любой новый скролл-тик отменяет применение
///   и ждёт финальной остановки.
///   Так быстрый флип через несколько пунктов применяет только финальный,
///   а «доезжающая» карусель не применяет промежуточные.
class SlidingPicker<T> extends StatefulWidget {
  final List<T> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool matchDrag;
  final Widget Function(BuildContext context, T item, bool selected)
  itemBuilder;
  final double viewportFraction;
  final double height;

  /// Use false when the item supplies its own full-surface press response.
  final bool pressFeedback;

  const SlidingPicker({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    required this.itemBuilder,
    this.viewportFraction = 0.6,
    this.height = 68,
    this.pressFeedback = true,
    this.matchDrag = false,
  });

  @override
  State<SlidingPicker<T>> createState() => _SlidingPickerState<T>();
}

class _SlidingPickerState<T> extends State<SlidingPicker<T>>
    with SingleTickerProviderStateMixin {
  late final PageController _ctrl = PageController(
    initialPage: _selectedIndex,
    keepPage: false,
    viewportFraction: widget.viewportFraction,
  );
  // Пружина вместо animateToPage: при быстрых тапах по двум пунктам движение
  // не «перезапускается» с нуля, а доворачивает с текущей скоростью.
  late final PageSpring _spring = PageSpring(
    vsync: this,
    controller: _ctrl,
    stiffness: widget.matchDrag ? 270 : 238,
    onSettled: widget.matchDrag ? _applySettledPage : null,
    dampingRatio: 1.0,
  );
  // Палец сейчас ведёт карусель (dragDetails != null): в этом случае
  // didUpdateWidget не «дёргает» контроллер к выбранному пункту — иначе
  // живое применение во время драга конфликтовало бы с пальцем.
  bool _userDragging = false;
  Timer? _applyTimer;
  // Пункт, на который ТОЛЬКО ЧТО тапнули (но карусель ещё едет к нему):
  // подсветка прилипает к нему МГНОВЕННО, не дожидаясь, пока карусель
  // доедет и встанет по центру. Так тап не ощущается «с задержкой».

  int get _selectedIndex {
    final i = widget.items.indexOf(widget.selected);
    return i < 0 ? 0 : i;
  }

  int? _pendingSelect;
  int? _lastAppliedIndex;

  // Когда список пунктов изменился в последний раз (категорию создали или
  // удалили). В этом окне таблетки карусели проявляются заново — смягчая
  // сдвиг строки, поэтому появление/исчезновение не выглядит рывком.
  DateTime _itemsChangedAt = DateTime.fromMillisecondsSinceEpoch(0);

  static const Duration _revealWindow = Duration(milliseconds: 700);

  /// Список пунктов отличается от предыдущего (состав или порядок)?
  bool _sameItems(List<T> a, List<T> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Карусель доехала до намеченного тапом пункта — подсветку можно
  /// передать живой логике (она и так держит этот пункт).
  void _maybeClearPending() {
    final p = _pendingSelect;
    if (p == null || !_ctrl.hasClients) return;
    final page = _ctrl.page;
    if (page != null && (page - p).abs() < 0.02) {
      setState(() => _pendingSelect = null);
    }
  }

  @override
  void initState() {
    super.initState();
    _lastAppliedIndex = _selectedIndex;
    _ctrl.addListener(_maybeClearPending);
  }

  /// Тап по пункту: применяем сразу (пользователь явно выбрал), карусель
  /// плавно подъезжает к нему.
  void _selectPage(int i) {
    _applyTimer?.cancel();
    _applyTimer = null;
    if (widget.matchDrag && _ctrl.hasClients) {
      // Подсветка прилипает к тапнутому пункту, пока пружина везёт к нему
      // карусель. Без этого выбранным на мгновение становился КАЖДЫЙ
      // промежуточный пункт, через который проезжал центр, — обводки
      // категорий мигали одна за другой. Снимает подсветку либо конец
      // движения ([_maybeClearPending]), либо начало свайпа пальцем
      // (ScrollStartNotification ниже).
      final item = widget.items[i];
      if (item != widget.selected ||
          (_pendingSelect != null && _pendingSelect != i)) {
        setState(() => _pendingSelect = i);
      }
      if (item != widget.selected && _lastAppliedIndex != i) {
        _lastAppliedIndex = i;
        widget.onChanged(item);
      }
      _animateTo(i);
      return;
    }
    final item = widget.items[i];
    if (item == widget.selected) {
      // Уже выбран — просто доводим карусель на место (мягко, а не рывком).
      if (_ctrl.hasClients) _animateTo(i);
      return;
    }
    // МГНОВЕННОЕ применение: список задач переключается сразу, без
    // задержки и без «анимации исчезновения» (AnimatedSwitcher убран).
    // Карусель плавно подъезжает к выбранному пункту уже ПОСЛЕ —
    // на отклик это не влияет.
    setState(() => _pendingSelect = i);
    _lastAppliedIndex = i;
    widget.onChanged(item);
    if (_ctrl.hasClients) _animateTo(i);
  }

  /// Мягко доводит карусель до пункта [i]. Скорость ведёт пружина: повторный
  /// тап (или тап по другой таблетке) лишь меняет цель, поэтому быстрое
  /// «тапание туда-сюда» не выглядит медленным перекатыванием и не заедает.
  void _animateTo(int i) {
    _spring.to(i.toDouble(), maxPage: (widget.items.length - 1).toDouble());
  }

  /// Карусель закончила движение (отпускание пальца или конец баллистики).
  void _onScrollEnd({required bool ballisticEnd}) {
    _applyTimer?.cancel();
    // После отпускания можно ещё начаться баллистика. Даём ей стартовать,
    // а каждый ScrollUpdate отменит это применение. На конце баллистики
    // выбираем конечную страницу сразу.
    _applyTimer = Timer(
      ballisticEnd || widget.matchDrag
          ? Duration.zero
          : const Duration(milliseconds: 150),
      _applySettledPage,
    );
  }

  /// Карусель снова движется — отменяем отложенное применение: промежуточные
  /// позиции при флипе не должны применяться.
  void _cancelPendingApply() {
    _applyTimer?.cancel();
    _applyTimer = null;
  }

  /// Применяет пункт, на котором карусель стоит СЕЙЧАС (с дедупом).
  void _applySettledPage() {
    _applyTimer = null;
    if (!mounted || !_ctrl.hasClients) return;
    final page = _ctrl.page;
    if (page == null) return;
    final j = page.round().clamp(0, widget.items.length - 1);
    if (_lastAppliedIndex == j) return;
    final item = widget.items[j];
    if (item == widget.selected) return;
    _lastAppliedIndex = j;
    widget.onChanged(item);
  }

  @override
  void didUpdateWidget(covariant SlidingPicker<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameItems(oldWidget.items, widget.items)) {
      // Состав пунктов поменялся: запоминаем момент, чтобы таблетки
      // проявились мягко, а не «выскочили» на новых местах.
      _itemsChangedAt = DateTime.now();
    }
    final target = _selectedIndex;
    if (oldWidget.selected != widget.selected) _lastAppliedIndex = target;
    final page = _ctrl.hasClients ? _ctrl.page : null;
    // Пока палец ведёт карусель — не дёргаем контроллер: применённый
    // (живой) пункт совпадёт с позицией карусели, когда палец отпустят.
    // И не перезапускаем анимацию, если карусель уже едет к пункту,
    // выбранному ТАПОМ: раньше два animateToPage (тап + этот) боролись друг
    // с другом, и при частых тапах карусель «заедала» на полпути.
    if (!_userDragging &&
        _pendingSelect == null &&
        page != null &&
        (page - target).abs() > 0.01) {
      _spring.to(
        target.toDouble(),
        maxPage: (widget.items.length - 1).toDouble(),
      );
    }
  }

  @override
  void dispose() {
    _applyTimer?.cancel();
    _spring.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: widget.height,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollStartNotification) {
            _userDragging = notification.dragDetails != null;
            _cancelPendingApply();
            // Палец повёл карусель — пружина уступает место жесту.
            if (_userDragging) _spring.stop();
            // Пользователь сам ведёт карусель — отменяем «намеченную тапом»
            // подсветку, её место занимает живая подсветка под пальцем.
            // Старт пружины (dragDetails == null) намеченную подсветку НЕ
            // снимает: иначе она гасла на первом же кадре движения, и, пока
            // карусель ехала к тапнутому пункту, выбранным на мгновение
            // становился каждый промежуточный — обводки мигали.
            if (_userDragging && _pendingSelect != null) {
              setState(() => _pendingSelect = null);
            }
          } else if (notification is ScrollUpdateNotification) {
            if (notification.dragDetails != null) {
              // Во время тяги позиция не является конечным выбором.
              _userDragging = true;
            } else {
              _cancelPendingApply();
              // The first ballistic delta gives the direction in page
              // coordinates. PageScrollPhysics snaps to the next integer
              // in that direction. Do not wait for the long spring tail.
              if (widget.matchDrag && _userDragging && !_spring.isRunning &&
                  _ctrl.hasClients && (notification.scrollDelta ?? 0) != 0) {
                final page = _ctrl.page;
                if (page != null) {
                  final target = (notification.scrollDelta! > 0 ? page.ceil() : page.floor())
                      .clamp(0, widget.items.length - 1);
                  if (target != _lastAppliedIndex && widget.items[target] != widget.selected) {
                    _lastAppliedIndex = target;
                    widget.onChanged(widget.items[target]);
                  }
                }
              }
            }
          } else if (notification is ScrollEndNotification) {
            _userDragging = false;
            // Пружина ведёт карусель: её покадровые «концы скролла» — не повод
            // применять ПРОМЕЖУТОЧНЫЙ пункт (иначе список мигал бы назад на
            // старте движения). Финальный пункт применяется сам: живое
            // применение у границы + onChanged из тапа.
            if (_spring.isRunning) return false;
            // dragDetails != null — ScrollEnd от отпускания пальца (дальше
            // может поехать баллистика); null — баллистика встала на место.
            _onScrollEnd(ballisticEnd: notification.dragDetails == null);
          }
          return false;
        },
        child: PageView.builder(
          physics: widget.matchDrag ? const _CategoryPhysics() : null,
          pageSnapping: !widget.matchDrag,
          controller: _ctrl,
          itemCount: widget.items.length,
          // Карусель подхватывает палец СРАЗУ при касании (а не после
          // порога в 20 px): «зажал и повёл» работает как ожидается —
          // можно протащить категории через все пункты, не отпуская.
          dragStartBehavior: DragStartBehavior.down,
          itemBuilder: (context, i) => _PickerCell<T>(
            index: i,
            item: widget.items[i],
            controller: _ctrl,
            pendingSelect: _pendingSelect,
            // Проявляем заново только сразу после смены состава
            // пунктов: таблетки, приехавшие во время обычного
            // свайпа, появляются мгновенно, без лишнего мигания.
            animate: DateTime.now().difference(_itemsChangedAt) < _revealWindow,
            itemBuilder: widget.itemBuilder,
            pressFeedback: widget.pressFeedback,
            onTap: () => _selectPage(i),
          ),
        ),
      ),
    );
  }
}

/// Одна таблетка карусели.
///
/// Кадровые масштаб и прозрачность считаются здесь, а СОДЕРЖИМОЕ
/// (itemBuilder → PressScale → ItemReveal) отдаётся builder'у готовым
/// `child`: оно пересобирается только когда меняется сама подсветка, а
/// не каждый кадр прокрутки. Раньше itemBuilder вызывался на каждом тике
/// карусели — на экране звуков это была перекладка текста и AnimatedContainer
/// у всех видимых карточек сразу (владелец: «при листании лагает»).
class _PickerCell<T> extends StatefulWidget {
  const _PickerCell({
    required this.index,
    required this.item,
    required this.controller,
    required this.pendingSelect,
    required this.animate,
    required this.itemBuilder,
    required this.pressFeedback,
    required this.onTap,
  });

  final int index;
  final T item;
  final PageController controller;
  final int? pendingSelect;
  final bool animate;
  final bool pressFeedback;
  final Widget Function(BuildContext context, T item, bool selected)
  itemBuilder;
  final VoidCallback onTap;

  @override
  State<_PickerCell<T>> createState() => _PickerCellState<T>();
}

class _PickerCellState<T> extends State<_PickerCell<T>> {
  bool _selected = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncSelection);
  }

  @override
  void didUpdateWidget(covariant _PickerCell<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncSelection);
      widget.controller.addListener(_syncSelection);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncSelection);
    super.dispose();
  }

  // The first layout builds the cells before PageMetrics.page is available.
  // Use the requested initial page for both styling and geometry.
  double get _page {
    final controller = widget.controller;
    final page = controller.hasClients ? controller.page : null;
    return page ?? controller.initialPage.toDouble();
  }

  bool _computeSelected() {
    final pos = _page;
    final pending = widget.pendingSelect;
    return pending != null
        ? widget.index == pending
        : (widget.index - pos).abs() < 0.5;
  }

  void _syncSelection() {
    if (!mounted) return;
    if (_computeSelected() == _selected) return;
    // Контроллер уведомляет и из фазы раскладки: setState там запрещён,
    // поэтому пересборку откладываем на конец кадра.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _computeSelected() != _selected) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Пересчитываем и здесь: родитель мог сменить pendingSelect/состав.
    _selected = _computeSelected();
    final revealed = ItemReveal(
      key: ValueKey<Object>('picker_cell_${widget.item}'),
      animate: widget.animate,
      child: widget.itemBuilder(context, widget.item, _selected),
    );
    final content = widget.pressFeedback
        ? PressScale(
            pressedScale: 0.96,
            duration: const Duration(milliseconds: 200),
            child: revealed,
          )
        : revealed;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onLongPress: widget.onTap,
      child: AnimatedBuilder(
        animation: widget.controller,
        child: content,
        builder: (context, child) {
          // Масштаб/прозрачность по мере приближения к центру.
          final pos = _page;
          final delta = (widget.index - pos).abs().clamp(0.0, 1.0);
          // Keep the same element tree at the centre and at the edges:
          // removing Transform at delta zero remounted the label and its ink.
          final t = Curves.easeInOutSine.transform(delta);
          return Opacity(
            opacity: 1 - .18 * t,
            child: Transform.scale(
              scale: 1 - .06 * t,
              filterQuality: FilterQuality.medium,
              alignment: Alignment.center,
              child: child,
            ),
          );
        },
      ),
    );
  }
}

class _CategoryPhysics extends PageScrollPhysics {
  const _CategoryPhysics({super.parent});
  @override
  _CategoryPhysics applyTo(ScrollPhysics? ancestor) =>
      _CategoryPhysics(parent: buildParent(ancestor));
  @override
  SpringDescription get spring =>
      SpringDescription.withDampingRatio(mass: 1, stiffness: 270, ratio: 1);
  @override
  double get maxFlingVelocity => 1250;
}
