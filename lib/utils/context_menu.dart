import 'italic_controller.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import 'motion_prefs.dart';

/// Поля задач пробуждения: никакого контекстного меню вообще.
///
/// Ответ нужно набрать с клавиатуры, а не вставить из буфера и не «скопировать
/// чужой ответ». Вместе с `enableInteractiveSelection: false` это убирает и
/// выделение, и всплывающую панель «Копировать / Вставить / Вырезать», и
/// долгое нажатие-вставку на Android.
Widget noContextMenuBuilder(
  BuildContext context,
  EditableTextState editableTextState,
) => const SizedBox.shrink();

/// Оборачивает выделенный фрагмент в markdown-маркеры курсива `*…*`
/// (или снимает их, если фрагмент уже в них) — без иконки, чисто текст.
/// В чате Ады такие фрагменты рендерятся настоящим курсивом через
/// parseMarkdownSpans.
void _toggleItalic(EditableTextState editableTextState) {
  final controller = editableTextState.widget.controller;
  if (controller is ItalicController) {
    controller.toggleItalic();
    return;
  }
  final value = controller.value;
  final sel = value.selection;
  if (!sel.isValid || sel.isCollapsed) return;
  final text = value.text;
  final start = sel.start;
  final end = sel.end;
  if (start < 0 || end > text.length || end <= start) return;
  final selected = text.substring(start, end);
  // Уже в курсивных маркерах — снимаем их.
  if (selected.length >= 2 &&
      selected.startsWith('*') &&
      selected.endsWith('*')) {
    controller.value = TextEditingValue(
      text:
          text.substring(0, start) +
          selected.substring(1, selected.length - 1) +
          text.substring(end),
      selection: TextSelection(baseOffset: start, extentOffset: end - 2),
    );
  } else {
    controller.value = TextEditingValue(
      text: '${text.substring(0, start)}*$selected*${text.substring(end)}',
      selection: TextSelection(baseOffset: start, extentOffset: end + 2),
    );
  }
}

/// Выделение в сообщениях чата: только «Копировать».
///
/// В пузырях агента и пользователя нужен ровно один пункт — скопировать
/// фрагмент. «Выделить всё» и «Поделиться» там только мешают: выделение
/// целого пузыря одним тапом читалось как случайное и перебивало ручное.
Widget copyOnlyContextMenuBuilder(
  BuildContext context,
  EditableTextState editableTextState,
) {
  final items = <ContextMenuButtonItem>[];
  if (editableTextState.copyEnabled) {
    items.add(
      ContextMenuButtonItem(
        onPressed: () =>
            editableTextState.copySelection(SelectionChangedCause.toolbar),
        type: ContextMenuButtonType.copy,
      ),
    );
  }
  if (items.isEmpty) {
    // Копировать нечего (пустое выделение) — панель не показываем вовсе.
    editableTextState.hideToolbar();
    return const SizedBox.shrink();
  }
  return SmoothSelectionMenu(
    anchors: editableTextState.contextMenuAnchors,
    buttonItems: items,
  );
}

/// Вставляет текст из буфера в [editableTextState] вместо выделения.
///
/// Поле ввода Ады `readOnly` (системный IME не поднимается, ввод идёт своей
/// панелью), а Flutter для `readOnly` отключает и «Вставить»: `pasteEnabled`
/// возвращает false и `pasteText` не сработает. Поэтому вставляем сами —
/// прямо в контроллер, который слушает и отрисовка поля.
Future<void> _pasteInto(EditableTextState editableTextState) async {
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  final insert = data?.text;
  if (insert == null || insert.isEmpty) {
    editableTextState.hideToolbar();
    return;
  }
  final value = editableTextState.textEditingValue;
  final sel = value.selection;
  final text = value.text;
  final start = sel.isValid
      ? sel.start.clamp(0, text.length).toInt()
      : text.length;
  final end = sel.isValid
      ? sel.end.clamp(start, text.length).toInt()
      : text.length;
  final next = text.substring(0, start) + insert + text.substring(end);
  editableTextState.userUpdateTextEditingValue(
    TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + insert.length),
    ),
    SelectionChangedCause.toolbar,
  );
  editableTextState.hideToolbar();
}

/// Копирует выделение, а если его нет — весь текст поля: в чате Ады
/// пользователь часто хочет забрать свой черновик целиком.
Future<void> _copyFrom(EditableTextState editableTextState) async {
  final value = editableTextState.textEditingValue;
  final sel = value.selection;
  final text = value.text;
  if (text.isEmpty) return;
  final hasSelection = sel.isValid && !sel.isCollapsed;
  final start = hasSelection ? sel.start.clamp(0, text.length).toInt() : 0;
  final end = hasSelection
      ? sel.end.clamp(start, text.length).toInt()
      : text.length;
  await Clipboard.setData(ClipboardData(text: text.substring(start, end)));
  editableTextState.hideToolbar();
}

/// Копирует выделение и убирает его из поля (readOnly-полю «Вырезать»
/// системное меню тоже не показывает).
Future<void> _cutFrom(EditableTextState editableTextState) async {
  final value = editableTextState.textEditingValue;
  final sel = value.selection;
  final text = value.text;
  if (!sel.isValid || sel.isCollapsed) return;
  final start = sel.start.clamp(0, text.length).toInt();
  final end = sel.end.clamp(start, text.length).toInt();
  if (end <= start) return;
  final cut = text.substring(start, end);
  await Clipboard.setData(ClipboardData(text: cut));
  editableTextState.userUpdateTextEditingValue(
    TextEditingValue(
      text: text.substring(0, start) + text.substring(end),
      selection: TextSelection.collapsed(offset: start),
    ),
    SelectionChangedCause.toolbar,
  );
  editableTextState.hideToolbar();
}

/// Меню поля ввода Ады: «Копировать», «Вставить», «Вырезать», «Курсив».
///
/// От [minimalContextMenuBuilder] отличается тем, что «Вставить» доступно
/// всегда, даже в `readOnly`-поле: системная панель там его не показывает,
/// и владелец видел поле без copy/paste вовсе.
Widget adaInputContextMenuBuilder(
  BuildContext context,
  EditableTextState editableTextState,
) {
  final buttonItems = <ContextMenuButtonItem>[];
  final sel = editableTextState.textEditingValue.selection;
  final hasSelection = sel.isValid && !sel.isCollapsed;

  if (editableTextState.textEditingValue.text.isNotEmpty) {
    buttonItems.add(
      ContextMenuButtonItem(
        onPressed: () => _copyFrom(editableTextState),
        type: ContextMenuButtonType.copy,
      ),
    );
  }
  buttonItems.add(
    ContextMenuButtonItem(
      onPressed: () => _pasteInto(editableTextState),
      type: ContextMenuButtonType.paste,
    ),
  );
  if (hasSelection) {
    buttonItems.add(
      ContextMenuButtonItem(
        onPressed: () => _cutFrom(editableTextState),
        type: ContextMenuButtonType.cut,
      ),
    );
    buttonItems.add(
      ContextMenuButtonItem(
        label: Translations.t('italic', context, 'Курсив'),
        onPressed: () {
          _toggleItalic(editableTextState);
          editableTextState.hideToolbar();
        },
      ),
    );
  }

  return SmoothSelectionMenu(
    anchors: editableTextState.contextMenuAnchors,
    buttonItems: buttonItems,
  );
}

/// Builds a minimal text selection context menu that only shows Copy, Paste,
/// Cut and Italic (Курсив). Use it as the [TextField.contextMenuBuilder] for
/// input fields.
Widget minimalContextMenuBuilder(
  BuildContext context,
  EditableTextState editableTextState,
) {
  final buttonItems = <ContextMenuButtonItem>[];

  if (editableTextState.copyEnabled) {
    buttonItems.add(
      ContextMenuButtonItem(
        onPressed: () =>
            editableTextState.copySelection(SelectionChangedCause.toolbar),
        type: ContextMenuButtonType.copy,
      ),
    );
  }
  if (editableTextState.pasteEnabled) {
    buttonItems.add(
      ContextMenuButtonItem(
        onPressed: () =>
            editableTextState.pasteText(SelectionChangedCause.toolbar),
        type: ContextMenuButtonType.paste,
      ),
    );
  }
  if (editableTextState.cutEnabled) {
    buttonItems.add(
      ContextMenuButtonItem(
        onPressed: () =>
            editableTextState.cutSelection(SelectionChangedCause.toolbar),
        type: ContextMenuButtonType.cut,
      ),
    );
  }
  // Курсив: выделенный фрагмент оборачивается в *…* (в чате рендерится
  // настоящим курсивом). Без иконки — только текст.
  final sel = editableTextState.textEditingValue.selection;
  if (sel.isValid && !sel.isCollapsed) {
    buttonItems.add(
      ContextMenuButtonItem(
        label: Translations.t('italic', context, 'Курсив'),
        onPressed: () {
          _toggleItalic(editableTextState);
          editableTextState.hideToolbar();
        },
      ),
    );
  }

  return SmoothSelectionMenu(
    anchors: editableTextState.contextMenuAnchors,
    buttonItems: buttonItems,
  );
}

/// The framework removes its whole toolbar overlay immediately on hide.
/// Keep the native selection/anchor lifecycle for input, and fade out only
/// a non-interactive presentation of the last toolbar after that removal.
class SmoothSelectionMenu extends StatefulWidget {
  const SmoothSelectionMenu({
    super.key,
    required this.anchors,
    required this.buttonItems,
  });

  final TextSelectionToolbarAnchors anchors;
  final List<ContextMenuButtonItem> buttonItems;

  @override
  State<SmoothSelectionMenu> createState() => _SmoothSelectionMenuState();
}

class _SmoothSelectionMenuState extends State<SmoothSelectionMenu>
    with SingleTickerProviderStateMixin {
  static final _generations = Expando<int>();
  static final _outgoing = Expando<VoidCallback>();
  late final AnimationController _enter;
  OverlayState? _overlay;
  CapturedThemes? _themes;
  MediaQueryData? _media;
  TextDirection? _direction;
  int _generation = 0;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (_overlay != overlay && overlay != null) {
      _overlay = overlay;
      _generation = (_generations[overlay] ?? 0) + 1;
      _generations[overlay] = _generation;
      // A new native menu replaces the old visual immediately; never allow
      // two overlapping menus or let an old completion remove a new one.
      final previous = _outgoing[overlay];
      _outgoing[overlay] = null;
      previous?.call();
    }
    _reduced = reduce;
    if (reduce) {
      _enter.value = 1;
    } else if (_enter.value == 0 && !_enter.isAnimating) {
      _enter.forward();
    }
    if (overlay != null) {
      _themes = InheritedTheme.capture(from: context, to: overlay.context);
      _media = MediaQuery.of(context);
      _direction = Directionality.of(context);
    }
  }

  double get _opacity => Curves.easeInOutSine.transform(_enter.value);

  @override
  void dispose() {
    final overlay = _overlay;
    final themes = _themes;
    final media = _media;
    final direction = _direction;
    final generation = _generation;
    final opacity = _opacity;
    final anchors = widget.anchors;
    // Do not retain actionable callbacks after the editor has gone away.
    final buttons = widget.buttonItems
        .map((item) => ContextMenuButtonItem(
              type: item.type,
              label: item.label,
              onPressed: item.onPressed == null ? null : () {},
            ))
        .toList(growable: false);
    if (!_reduced &&
        opacity > 0 &&
        buttons.isNotEmpty &&
        overlay != null &&
        themes != null &&
        media != null &&
        direction != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!overlay.mounted || _generations[overlay] != generation) return;
        late final OverlayEntry entry;
        var removed = false;
        void remove() {
          if (removed) return;
          removed = true;
          if (_generations[overlay] == generation) _outgoing[overlay] = null;
          if (overlay.mounted) {
            entry.remove();
            entry.dispose();
          }
        }
        entry = OverlayEntry(
          builder: (_) => IgnorePointer(
            child: ExcludeSemantics(
              child: themes.wrap(MediaQuery(
                data: media,
                child: Directionality(
                  textDirection: direction,
                  child: _LeavingSelectionMenu(
                    opacity: opacity,
                    onDone: remove,
                    child: AdaptiveTextSelectionToolbar.buttonItems(
                      anchors: anchors,
                      buttonItems: buttons,
                    ),
                  ),
                ),
              )),
            ),
          ),
        );
        _outgoing[overlay] = remove;
        overlay.insert(entry);
      });
    }
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    key: const ValueKey('selection_menu_enter'),
    opacity: CurveTween(curve: Curves.easeInOutSine).animate(_enter),
    child: AdaptiveTextSelectionToolbar.buttonItems(
      anchors: widget.anchors,
      buttonItems: widget.buttonItems,
    ),
  );
}

class _LeavingSelectionMenu extends StatefulWidget {
  const _LeavingSelectionMenu({
    required this.opacity,
    required this.onDone,
    required this.child,
  });

  final double opacity;
  final VoidCallback onDone;
  final Widget child;

  @override
  State<_LeavingSelectionMenu> createState() => _LeavingSelectionMenuState();
}

class _LeavingSelectionMenuState extends State<_LeavingSelectionMenu>
    with SingleTickerProviderStateMixin {
  late final AnimationController _exit;

  @override
  void initState() {
    super.initState();
    _exit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1,
    );
    _exit.reverse().then((_) {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    key: const ValueKey('selection_menu_exit'),
    opacity: Tween<double>(begin: 0, end: widget.opacity).animate(
      CurveTween(curve: Curves.easeInOutSine).animate(_exit),
    ),
    child: widget.child,
  );
}
