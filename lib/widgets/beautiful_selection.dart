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
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.72 + 0.28 * t, child: child),
      ),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: cs.primary,
            border: Border.all(color: Colors.white, width: 1.6),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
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
  Size getHandleSize(double textLineHeight) => const Size(16, 16);

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) {
    return const Offset(8, 8);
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
