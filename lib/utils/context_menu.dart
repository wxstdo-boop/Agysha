import 'italic_controller.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/scheduler.dart';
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

/// Flutter owns selection/handles and the lifetime of this anchor. The menu
/// itself has a single retained overlay throughout entry, exit and reopening.
/// Rebuilding a second toolbar when the native overlay disappears caused a
/// visible jump (its anchors/layout could differ) and overlapping bubbles.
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

class _SmoothSelectionMenuState extends State<SmoothSelectionMenu> {
  static final _sessions = Expando<_SelectionMenuSession>();
  final Object _owner = Object();
  _SelectionMenuSession? _session;
  Animation<double>? _nativeVisibility;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay != null && _session?.overlay != overlay) {
      _session?.release(_owner);
      _session = _sessions[overlay] ??= _SelectionMenuSession(overlay);
    }
    // The nearest native wrapper also fades while a selection handle is
    // dragged or scrolled off screen; do not leave our menu floating there.
    final visibility =
        context.findAncestorWidgetOfExactType<FadeTransition>()?.opacity;
    if (visibility != _nativeVisibility) {
      _nativeVisibility?.removeListener(_visibilityChanged);
      _nativeVisibility = visibility;
      visibility?.addListener(_visibilityChanged);
    }
  }

  void _visibilityChanged() {
    final session = _session;
    if (session != null) {
      session.updateVisibility(_owner, _nativeVisibility?.value ?? 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (session != null) {
      final reduce = MotionPrefs.shouldReduceMotion ||
          MediaQuery.disableAnimationsOf(context);
      final themes = InheritedTheme.capture(
        from: context,
        to: session.overlay.context,
      );
      final media = MediaQuery.of(context);
      final direction = Directionality.of(context);
      final anchors = widget.anchors;
      final buttons = widget.buttonItems;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _session != session || !session.overlay.mounted) return;
        session.show(
          _owner,
          anchors: anchors,
          buttons: buttons,
          themes: themes,
          media: media,
          direction: direction,
          reduced: reduce,
          visibility: _nativeVisibility?.value ?? 1,
        );
      });
    }
    // Preserve the framework's selection overlay lifecycle, but never paint
    // a duplicate AdaptiveTextSelectionToolbar inside that overlay.
    return const SizedBox.shrink();
  }

  @override
  void dispose() {
    _nativeVisibility?.removeListener(_visibilityChanged);
    _session?.release(_owner);
    super.dispose();
  }
}

/// One overlay entry per Navigator. It owns one toolbar and one animation.
/// A new owner reverses the existing exit, rather than making a ghost copy.
class _SelectionMenuSession extends ChangeNotifier {
  _SelectionMenuSession(this.overlay);

  final OverlayState overlay;
  OverlayEntry? _entry;
  Object? owner;
  bool reduced = false;
  double visibility = 1;
  Widget? content;
  VoidCallback? beginExit;

  void show(
    Object token, {
    required TextSelectionToolbarAnchors anchors,
    required List<ContextMenuButtonItem> buttons,
    required CapturedThemes themes,
    required MediaQueryData media,
    required TextDirection direction,
    required bool reduced,
    required double visibility,
  }) {
    if (buttons.isEmpty) {
      release(token);
      return;
    }
    owner = token;
    this.reduced = reduced;
    this.visibility = visibility;
    // Keep callbacks valid only while this editor owns the visible menu.
    final guarded = buttons.map((item) {
      final action = item.onPressed;
      return ContextMenuButtonItem(
        type: item.type,
        label: item.label,
        onPressed: action == null
            ? null
            : () {
                if (owner == token) action();
              },
      );
    }).toList(growable: false);
    content = themes.wrap(MediaQuery(
      data: media,
      child: Directionality(
        textDirection: direction,
        child: AdaptiveTextSelectionToolbar.buttonItems(
          anchors: anchors,
          buttonItems: guarded,
        ),
      ),
    ));
    if (_entry == null) {
      _entry = OverlayEntry(builder: (_) => _RetainedSelectionMenu(session: this));
      overlay.insert(_entry!);
    } else {
      notifyListeners();
    }
  }

  void updateVisibility(Object token, double value) {
    if (owner != token || visibility == value) return;
    visibility = value;
    // A native animation may change while building its own overlay.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (overlay.mounted && owner == token) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  void release(Object token) {
    if (owner != token) return;
    owner = null;
    // Start the retained ticker at removal, not a frame later. A call
    // transition may itself schedule a new frame before the next tick.
    if (!reduced) beginExit?.call();
    // Disposal of the native overlay occurs during the build/layout phase.
    // Notify only after the frame, while action guards already reject taps.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (overlay.mounted && owner == null) notifyListeners();
    });
  }

  void removeIfIdle() {
    if (owner != null) return;
    final entry = _entry;
    _entry = null;
    content = null;
    if (entry != null && overlay.mounted) {
      entry.remove();
      entry.dispose();
    }
  }
}

class _RetainedSelectionMenu extends StatefulWidget {
  const _RetainedSelectionMenu({required this.session});

  final _SelectionMenuSession session;

  @override
  State<_RetainedSelectionMenu> createState() => _RetainedSelectionMenuState();
}

class _SelectionMenuTicker implements TickerProvider {
  const _SelectionMenuTicker();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

class _RetainedSelectionMenuState extends State<_RetainedSelectionMenu> {
  late final AnimationController _animation;
  late final Animation<double> _fade;
  bool _active = true;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: const _SelectionMenuTicker(),
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 200),
    )..addStatusListener(_status);
    _fade = CurveTween(curve: Curves.easeInOutSine).animate(_animation);
    widget.session.addListener(_changed);
    widget.session.beginExit = _sync;
    _sync();
  }

  void _status(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && widget.session.owner == null) {
      // A ticker completion runs before the frame's build/paint. Remove
      // immediately so the dismissed menu cannot survive one extra frame.
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.transientCallbacks) {
        widget.session.removeIfIdle();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.session.removeIfIdle();
        });
      }
    }
  }

  void _sync() {
    final session = widget.session;
    final active = session.owner != null;
    if (session.reduced) {
      _animation.value = active ? 1 : 0;
      if (!active) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) session.removeIfIdle();
        });
      }
    } else if (active && _animation.status != AnimationStatus.forward &&
        _animation.status != AnimationStatus.completed) {
      _animation.forward();
    } else if (!active && _animation.status != AnimationStatus.reverse) {
      _animation.reverse();
      if (_animation.isDismissed) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) session.removeIfIdle();
        });
      }
    }
    _active = active;
  }

  void _changed() {
    if (!mounted) return;
    _sync();
    setState(() {});
  }

  @override
  void dispose() {
    widget.session.removeListener(_changed);
    if (widget.session.beginExit == _sync) widget.session.beginExit = null;
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    // Keep the SAME FadeTransition and toolbar tree for the whole lifecycle.
    // Native visibility multiplies the one fade while handles are moving.
    final visibility = session.visibility.clamp(0.0, 1.0).toDouble();
    return IgnorePointer(
      ignoring: !_active || visibility == 0,
      child: ExcludeSemantics(
        excluding: !_active || visibility == 0,
        child: ExcludeFocus(
          excluding: !_active,
          child: TapRegion(
            groupId: SelectableRegion,
            child: TextFieldTapRegion(
              child: Opacity(
                opacity: visibility,
                child: FadeTransition(
                  key: const ValueKey('selection_menu'),
                  opacity: _fade,
                  child: session.content ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
