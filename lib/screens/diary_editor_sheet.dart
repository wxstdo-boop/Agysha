import 'package:material_ui/material_ui.dart';

import '../models/diary_entry.dart';
import '../services/haptics.dart';
import '../widgets/smooth_typing.dart';
import '../widgets/smooth_caret.dart';
import '../widgets/tilt_surface.dart';
import '../utils/context_menu.dart';
import '../utils/design_tokens.dart';
import '../widgets/press_scale.dart';

/// Результат работы нижнего листа редактора записи дневника.
sealed class DiaryEditorResult {
  const DiaryEditorResult();
}

class DiaryEditorSaved extends DiaryEditorResult {
  const DiaryEditorSaved({
    required this.title,
    required this.body,
    required this.kind,
    required this.mood,
    required this.tags,
    required this.pinned,
  });

  final String title;
  final String body;
  final DiaryMood mood;
  final DiaryKind kind;
  final List<String> tags;
  final bool pinned;
}

class DiaryEditorDeleted extends DiaryEditorResult {
  const DiaryEditorDeleted();
}

/// Открывает плавный нижний лист создания или редактирования записи дневника.
Future<DiaryEditorResult?> showDiaryEditorSheet(
  BuildContext context, {
  DiaryEntry? initial,
  DiaryKind kind = DiaryKind.life,
}) {
  return showGeneralDialog<DiaryEditorResult>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x68190738),
    transitionDuration: const Duration(milliseconds: 480),
    transitionBuilder: (_, animation, secondary, child) {
      final fade = animation.drive(CurveTween(curve: Curves.easeInOutSine));
      return FadeTransition(
        opacity: fade,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .035),
            end: Offset.zero,
          ).animate(fade),
          child: ScaleTransition(
            scale: Tween(begin: .92, end: 1.0).animate(fade),
            child: child,
          ),
        ),
      );
    },
    pageBuilder: (_, animation, secondary) =>
        _DiaryEditorSheet(initial: initial, kind: initial?.kind ?? kind),
  );
}

class _DiaryEditorSheet extends StatefulWidget {
  const _DiaryEditorSheet({this.initial, required this.kind});
  final DiaryKind kind;
  final DiaryEntry? initial;

  @override
  State<_DiaryEditorSheet> createState() => _DiaryEditorSheetState();
}

class _DiaryEditorSheetState extends State<_DiaryEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _bodyCtrl;
  late final TextEditingController _tagCtrl;
  late DiaryMood _mood;
  late List<String> _tags;
  late bool _pinned;

  late DiaryKind _kind = widget.kind;
  final _removing = <String>{};
  bool _longText = false;
  bool _ready = false;
  void _changed() {
    final long = _bodyCtrl.text.length > 2400;
    final ready = _canSave;
    if (long != _longText || ready != _ready) {
      setState(() {
        _longText = long;
        _ready = ready;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    final e = widget.initial;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _bodyCtrl = TextEditingController(text: e?.body ?? '');
    _tagCtrl = TextEditingController();
    _ready = _canSave;
    _longText = _bodyCtrl.text.length > 2400;
    _titleCtrl.addListener(_changed);
    _bodyCtrl.addListener(_changed);
    _mood = e?.mood ?? DiaryMood.calm;
    _tags = List<String>.from(e?.tags ?? const <String>[]);
    _pinned = e?.pinned ?? false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _tagCtrl.dispose();
    super.dispose();
  }

  bool get _canSave =>
      _titleCtrl.text.trim().isNotEmpty || _bodyCtrl.text.trim().isNotEmpty;

  void _addTag(String raw) {
    final clean = raw.trim().replaceAll('#', '');
    if (clean.isEmpty) return;
    if (_tags.any((t) => t.toLowerCase() == clean.toLowerCase())) {
      _tagCtrl.clear();
      return;
    }
    Haptics.select();
    setState(() {
      _tags.add(clean);
      _tagCtrl.clear();
    });
  }

  Future<void> _removeTag(String tag) async {
    if (_removing.contains(tag)) return;
    Haptics.select();
    setState(() => _removing.add(tag));
    await Future<void>.delayed(const Duration(milliseconds: 330));
    if (mounted) {
      setState(() {
        _tags.remove(tag);
        _removing.remove(tag);
      });
    }
  }

  void _submit() {
    if (!_canSave) return;
    Haptics.medium();
    Navigator.of(context).pop(
      DiaryEditorSaved(
        title: _titleCtrl.text,
        body: _bodyCtrl.text,
        mood: _mood,
        tags: _tags.where((t) => !_removing.contains(t)).toList(),
        kind: _kind,
        pinned: _pinned,
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String hint, {
    int? limit,
    bool body = false,
    bool tag = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(21),
      borderSide: BorderSide(
        color: cs.onSurface.withValues(alpha: .14),
        width: 1.35,
      ),
    );
    return SmoothTyping(
      controller: controller,
      smoothCursor: true,
      enabled: !body || !_longText,
      animateHeight: !tag && !_longText,
      glyphLimit: body ? 2400 : null,
      style: TextStyle(
        fontSize: body ? 17 : 18,
        height: 1.4,
        fontWeight: body ? FontWeight.w500 : FontWeight.w600,
        color: cs.onSurface.withValues(alpha: .83),
      ),
      builder: (style) => SmoothCaret(
        builder: (ctx, scroll) => TextField(
          controller: controller,
          scrollController: scroll,
          style: style,
          magnifierConfiguration: TextMagnifierConfiguration.disabled,
          showCursor: !SmoothTyping.animatedCaret(ctx),
          selectionControls: SmoothTyping.balls(ctx),
          contextMenuBuilder: minimalContextMenuBuilder,
          minLines: body ? 6 : 1,
          maxLines: body
              ? 12
              : tag
              ? 1
              : 3,
          maxLength: limit,
          buildCounter:
              (
                _, {
                required currentLength,
                required isFocused,
                required maxLength,
              }) => null,
          onSubmitted: tag ? _addTag : null,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: cs.onSurface.withValues(alpha: .49)),
            filled: true,
            fillColor: cs.onSurface.withValues(alpha: .048),
            enabledBorder: border,
            focusedBorder: border.copyWith(
              borderSide: const BorderSide(
                color: Color(0xA8936BEE),
                width: 1.8,
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            suffixIcon: tag
                ? DiaryAction(
                    icon: Icons.add_rounded,
                    label: 'Добавить тег',
                    onTap: () => _addTag(_tagCtrl.text),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final editing = widget.initial != null;
    return SafeArea(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.fromLTRB(
          12,
          10,
          12,
          10 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 590,
              maxHeight: MediaQuery.sizeOf(context).height * .91,
            ),
            child: Material(
              elevation: 10,
              shadowColor: const Color(0x67572B88),
              clipBehavior: Clip.antiAlias,
              color: Color.alphaBlend(
                const Color(0x245B22BB),
                cs.surfaceContainerLow,
              ).withValues(alpha: .97),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(31),
                side: const BorderSide(color: Color(0x599F83FF), width: 1.35),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(17),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TiltLabel(
                            stable: true,
                            child: Text(
                              editing ? 'Изменить запись' : 'Новая запись',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: cs.onSurface.withValues(alpha: .78),
                              ),
                            ),
                          ),
                        ),
                        DiaryAction(
                          icon: _pinned
                              ? Icons.push_pin_rounded
                              : Icons.push_pin_outlined,
                          label: _pinned ? 'Открепить' : 'Закрепить',
                          onTap: () => setState(() => _pinned = !_pinned),
                        ),
                        if (editing)
                          DiaryAction(
                            icon: Icons.delete_outline_rounded,
                            label: 'Удалить запись',
                            onTap: () => Navigator.pop(
                              context,
                              const DiaryEditorDeleted(),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    DiaryKinds(
                      value: _kind,
                      onChanged: (v) => setState(() => _kind = v),
                    ),
                    const SizedBox(height: 16),
                    _field(_titleCtrl, 'Заголовок', limit: DiaryEntry.maxTitle),
                    const SizedBox(height: 12),
                    _field(
                      _bodyCtrl,
                      _kind == DiaryKind.dream
                          ? 'Что тебе приснилось?'
                          : 'Что хочется запомнить?',
                      limit: DiaryEntry.maxBody,
                      body: true,
                    ),
                    const SizedBox(height: 12),
                    _field(_tagCtrl, 'Добавить тег', tag: true),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 380),
                      curve: Curves.easeInOutSine,
                      alignment: Alignment.topLeft,
                      child: Wrap(
                        spacing: 6,
                        children: [
                          for (final tag in _tags)
                            TweenAnimationBuilder<double>(
                              key: ValueKey(tag),
                              duration: const Duration(milliseconds: 320),
                              curve: Curves.easeInOutSine,
                              tween: Tween(
                                begin: 0,
                                end: _removing.contains(tag) ? 0.0 : 1.0,
                              ),
                              builder: (_, t, child) => Opacity(
                                opacity: t,
                                child: Transform.scale(
                                  scale: .88 + .12 * t,
                                  child: child,
                                ),
                              ),
                              child: GestureDetector(
                                onLongPress: () => _removeTag(tag),
                                child: Chip(
                                  label: Text(
                                    '#$tag',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  side: BorderSide.none,
                                  backgroundColor: const Color(0x269F83FF),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    PressScale(
                      pressedScale: .94,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xE56E43D5),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 52),
                        ),
                        onPressed: _ready ? _submit : null,
                        child: Text(
                          editing
                              ? 'Сохранить изменения'
                              : 'Сохранить в дневник',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DiaryAction extends StatelessWidget {
  const DiaryAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => PressScale(
    pressedScale: .81,
    minTapProgress: .40,
    duration: const Duration(milliseconds: 235),
    releaseDuration: const Duration(milliseconds: 410),
    child: IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 340),
        switchInCurve: Curves.easeInOutSine,
        switchOutCurve: Curves.easeInOutSine,
        child: Icon(
          icon,
          key: ValueKey(icon),
          size: 21,
          color: icon == Icons.push_pin_rounded
              ? const Color(0xFF9F83FF)
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}

class DiaryKinds extends StatelessWidget {
  const DiaryKinds({super.key, required this.value, required this.onChanged});
  final DiaryKind value;
  final ValueChanged<DiaryKind> onChanged;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        for (final k in DiaryKind.values) ...[
          if (k == DiaryKind.dream) const SizedBox(width: 8),
          Expanded(
            child: PressScale(
              pressedScale: .94,
              child: Semantics(
                button: true,
                selected: value == k,
                child: GestureDetector(
                  onTap: () {
                    if (value != k) {
                      Haptics.select();
                      onChanged(k);
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeInOutSine,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    height: 55,
                    decoration: BoxDecoration(
                      borderRadius: Radii.pillAll,
                      color: value == k
                          ? const Color(0x426F42DF)
                          : cs.onSurface.withValues(alpha: .05),
                      border: Border.all(
                        width: 1.4,
                        color: value == k
                            ? const Color(0x999F83FF)
                            : cs.onSurface.withValues(alpha: .10),
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                k.icon,
                                size: 22,
                                color: cs.onSurface.withValues(alpha: .76),
                              ),
                              Positioned(
                                top: -3,
                                right: -5,
                                child: Icon(
                                  k == DiaryKind.dream
                                      ? Icons.auto_awesome
                                      : Icons.wb_sunny_rounded,
                                  size: 10,
                                  color: const Color(0xFFAC86FF),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 10),
                          TiltLabel(
                            stable: true,
                            child: Text(
                              k.label,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: cs.onSurface.withValues(alpha: .82),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
