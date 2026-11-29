import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Подъём содержимого при появлении клавиатуры.
///
/// По умолчанию Scaffold сжимает body мгновенно (resizeToAvoidBottomInset)
/// — форма «сползает» одним рывком. Здесь содержимое сохраняет полную
/// высоту окна и лишь прокручивается вверх на высоту клавиатуры.
///
/// ВАЖНО про стабильность дерева: структура виджета НЕ зависит от того,
/// открыта клавиатура или нет. Раньше при `bottom == 0` возвращался голый
/// child, а при появлении клавиатуры он же оказывался внутри
/// SingleChildScrollView. Смена структуры в одном кадре пересоздавала
/// поддерево, TextField терял связь с IME, клавиатура тут же закрывалась,
/// дерево возвращалось обратно — владелец видел «клавиатура появилась на
/// миллисекунду и исчезла, все экраны мигают». Теперь обёртка одна и та же
/// всегда: меняется только отступ прокрутки.
///
/// Поверх этого экран сам доводит поле ввода до видимой части: когда
/// клавиатура перестала расти, содержимое плавно доезжает так, чтобы поле
/// было над клавиатурой с отступом [revealMargin]. Раньше приходилось
/// прокручивать вручную: поле оставалось наполовину скрытым.
///
/// Использование: у Scaffold поставить `resizeToAvoidBottomInset: false`,
/// а body обернуть: `body: SmoothKeyboardBody(child: ...)`.
class SmoothKeyboardBody extends StatefulWidget {
  final Widget child;

  /// Подложка ПОД отступом клавиатуры. По умолчанию — цвет scaffold.
  ///
  /// На экранах со своим градиентом (задачи пробуждения) сюда отдают
  /// [Colors.transparent] и вешают `DecoratedBox` НАД этой обёрткой.
  final Color? background;

  /// Сколько оставить между нижней кромкой поля ввода и клавиатурой.
  final double revealMargin;

  const SmoothKeyboardBody({
    super.key,
    required this.child,
    this.background,
    this.revealMargin = 16,
  });

  @override
  State<SmoothKeyboardBody> createState() => _SmoothKeyboardBodyState();
}

class _SmoothKeyboardBodyState extends State<SmoothKeyboardBody> {
  final ScrollController _scroll = ScrollController();

  /// Текущий системный отступ клавиатуры (он же нижний padding).
  double _bottom = 0;

  /// Клавиатура приезжает кадрами. Доводим поле, когда inset перестал
  /// меняться: иначе цель пересчитывалась бы каждый кадр и анимация
  /// начиналась бы заново — та же дёрганость, только в прокрутке.
  Timer? _revealSettle;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    if (bottom == _bottom) return;
    _bottom = bottom;
    _revealSettle?.cancel();
    // Проверку фокуса делаем внутри таймера, а не здесь: в
    // didChangeDependencies ещё нельзя обходить детей (build идёт), а поле
    // ищется именно среди них.
    _revealSettle = Timer(const Duration(milliseconds: 50), () {
      if (!mounted || !_scroll.hasClients) return;
      if (_bottom <= 0) {
        // Клавиатура ушла: возвращаем содержимое на место тем же мягким
        // движением, иначе отступ схлопывается кадром.
        if (_scroll.offset > 0) {
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          );
        }
        return;
      }
      if (_focusedEditable() != null) _reveal(animate: true);
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChanged);
    _revealSettle?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_focusedEditable() == null) return;
    // Клавиатура уже открыта (перешли на другое поле) — доводим сразу.
    // Если она только начинает подниматься, ждём её остановки в
    // didChangeDependencies: цель ещё неизвестна.
    if (_bottom > 0) _reveal(animate: true);
  }

  /// EditableText поля в фокусе.
  ///
  /// Ищем ПРЕДКА узла фокуса: `EditableText` оборачивает `Focus`, а не
  /// наоборот, поэтому обход детей ничего не находил и доводка не
  /// запускалась.
  Element? _focusedEditable() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return null;
    Element? found;
    ctx.visitAncestorElements((e) {
      if (e.widget is EditableText) {
        found = e;
        return false;
      }
      return true;
    });
    return found;
  }

  /// Прямоугольник поля в фокусе.
  ///
  /// Берём не сам EditableText (он уже внутри декорации и ниже её края на
  /// высоту подписи), а ближайший TextField: доводить надо до видимого
  /// края поля вместе с рамкой.
  RenderBox? _focusedFieldBox() {
    final editable = _focusedEditable();
    if (editable == null) return null;
    RenderBox? box;
    editable.visitAncestorElements((e) {
      if (e.widget is TextField) {
        final r = e.renderObject;
        if (r is RenderBox && r.hasSize) box = r;
        return false;
      }
      return true;
    });
    return box ??
        (editable.renderObject is RenderBox
            ? editable.renderObject as RenderBox
            : null);
  }

  void _reveal({required bool animate}) {
    // Ждём кадр: после нового inset дерево ещё не переложено, и старые
    // прямоугольники дали бы неверную цель.
    //
    // Кадр заказываем САМИ. `addPostFrameCallback` его не планирует, а после
    // остановки клавиатуры новых кадров может не быть вовсе (курсор мигает
    // раз в полсекунды): колбэк тогда не выполнялся, и на устройстве поле
    // оставалось под клавиатурой — владелец докручивал экран руками.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        final editable = _focusedEditable();
        final box = _focusedFieldBox();
        final viewport = context.findRenderObject();
        if (editable == null || box == null) return;
        if (viewport is! RenderBox || !viewport.hasSize) return;

        final screenBottom = MediaQuery.sizeOf(context).height;
        final viewportBottom = viewport
            .localToGlobal(Offset(0, viewport.size.height))
            .dy;
        final visibleBottom = math.min(viewportBottom, screenBottom - _bottom);
        final fieldBottom = box.localToGlobal(Offset(0, box.size.height)).dy;
        var need = fieldBottom + widget.revealMargin - visibleBottom;
        if (need <= 0.5) return;

        // Нужный сдвиг раздаём по ВСЕМ прокручиваемым предкам поля — от
        // ближайшего (внутренний список экрана) к внешней обёртке. Раньше
        // двигалась только своя прокрутка: в длинном списке поле лежало ниже
        // её предела, и доехать до него было нечем.
        // Обходим предков не самого EditableText, а его TextField: внутри
        // поля есть своя прокрутка текста (многострочное поле), и её сдвиг
        // «съел» бы весь нужный ход, не показав само поле.
        Element? fieldElement;
        editable.visitAncestorElements((e) {
          if (e.widget is TextField) {
            fieldElement = e;
            return false;
          }
          return true;
        });
        final scrollables = <ScrollableState>[];
        (fieldElement ?? editable).visitAncestorElements((e) {
          final state = e is StatefulElement ? e.state : null;
          if (state is ScrollableState) scrollables.add(state);
          return true;
        });

        for (final s in scrollables) {
          if (need <= 0.5) break;
          final pos = s.position;
          if (!pos.hasPixels || !pos.hasContentDimensions) continue;
          final available = pos.maxScrollExtent - pos.pixels;
          if (available <= 0.5) continue;
          final step = math.min(need, available);
          final target = pos.pixels + step;
          if (animate) {
            pos.animateTo(
              target,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
            );
          } else {
            pos.jumpTo(target);
          }
          need -= step;
        }
      })
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.background ?? Theme.of(context).scaffoldBackgroundColor;
    return ColoredBox(
      color: bg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          return SingleChildScrollView(
            controller: _scroll,
            padding: EdgeInsets.only(bottom: _bottom),
            physics: const ClampingScrollPhysics(),
            child: SizedBox(
              width: constraints.maxWidth,
              height: height.isFinite ? height : null,
              child: widget.child,
            ),
          );
        },
      ),
    );
  }
}
