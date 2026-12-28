import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../utils/context_menu.dart';

/// Красивые ручки выделения текста: кружок в цвете темы с белой обводкой
/// («обводочка») и мягкой тенью — вместо дефолтных тонких полосок.
class BeautifulSelectionControls extends TextSelectionControls {
  BeautifulSelectionControls();

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    final cs = Theme.of(context).colorScheme;
    // Шарик висит ПОД концом строки, а не в её середине: иначе круг
    // наполовину уходит под заливку пузыря и под фон чата.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(
          scale: 0.84 + 0.16 * t,
          alignment: Alignment.topCenter,
          child: child,
        ),
      ),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 22,
          height: 28,
          child: Center(
            child: Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cs.surface,
                border: Border.all(color: cs.primary, width: 2.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.55),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildToolbar(
    BuildContext context,
    Rect globalEditableRegion,
    double textLineHeight,
    Offset selectionMidpoint,
    List<TextSelectionPoint> endpoints,
    TextSelectionDelegate delegate,
    ValueListenable<ClipboardStatus>? clipboardStatus,
    Offset? lastSecondaryTapDownPosition,
  ) {
    // При перетаскивании ручек панель та же, что и по долгому нажатию —
    // РОВНО «Копировать». «Выделить всё» здесь возвращало случайное
    // выделение всего пузыря и перебивало ручной выбор.
    if (delegate is! EditableTextState) {
      return const SizedBox.shrink();
    }
    final editable = delegate;
    return SmoothSelectionMenu(
      anchors: editable.contextMenuAnchors,
      buttonItems: <ContextMenuButtonItem>[
        if (editable.copyEnabled)
          ContextMenuButtonItem(
            type: ContextMenuButtonType.copy,
            onPressed: () {
              editable.copySelection(SelectionChangedCause.toolbar);
              editable.hideToolbar();
            },
          ),
      ],
    );
  }

  @override
  Size getHandleSize(double textLineHeight) => const Size(22, 28);

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) {
    // Центр шарика — точка захвата. Иначе при ведении круг уезжает
    // от пальца и ныряет под заливку пузыря.
    return const Offset(11, 14);
  }
}

/// Лента сообщений в своём оверлее. Шарики выделения Flutter кладёт в
/// ближайший [Overlay] и рисует их после пузырей, а не под их фоном.
class SelectionAbove extends StatefulWidget {
  const SelectionAbove({super.key, required this.child});

  final Widget child;

  @override
  State<SelectionAbove> createState() => _SelectionAboveState();
}

class _SelectionAboveState extends State<SelectionAbove> {
  late final OverlayEntry _entry = OverlayEntry(
    builder: (_) => widget.child,
  );

  @override
  void didUpdateWidget(covariant SelectionAbove oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) {
    return Overlay(clipBehavior: Clip.none, initialEntries: [_entry]);
  }
}

/// Тулбар выделения в чате: Копировать / Выделить всё.
/// Без «Поделиться», «Спросить Copilot» и прочих пунктов системного меню.
/// Адаптивный (Android/iOS), кнопки стандартные — вид остаётся системным,
/// а «красоту» дают ручки [BeautifulSelectionControls].
Widget buildChatSelectionMenu(
  BuildContext context,
  EditableTextState editableTextState,
) {
  return SmoothSelectionMenu(
    anchors: editableTextState.contextMenuAnchors,
    buttonItems: <ContextMenuButtonItem>[
      ContextMenuButtonItem(
        type: ContextMenuButtonType.copy,
        onPressed: () {
          editableTextState.copySelection(SelectionChangedCause.toolbar);
          editableTextState.hideToolbar();
        },
      ),
      ContextMenuButtonItem(
        type: ContextMenuButtonType.selectAll,
        onPressed: () {
          editableTextState.selectAll(SelectionChangedCause.toolbar);
        },
      ),
    ],
  );
}
