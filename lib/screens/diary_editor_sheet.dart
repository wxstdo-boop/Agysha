import 'package:material_ui/material_ui.dart';

import '../models/diary_entry.dart';
import '../services/haptics.dart';
import '../utils/app_sheet_style.dart';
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
    required this.mood,
    required this.tags,
    required this.pinned,
  });

  final String title;
  final String body;
  final DiaryMood mood;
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
}) {
  return showModalBottomSheet<DiaryEditorResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: appSheetStyle(),
    builder: (_) => _DiaryEditorSheet(initial: initial),
  );
}

class _DiaryEditorSheet extends StatefulWidget {
  const _DiaryEditorSheet({this.initial});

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

  static const _suggestedTags = <String>[
    'мысли',
    'идея',
    'сон',
    'фокус',
    'благодарность',
    'итоги',
  ];

  @override
  void initState() {
    super.initState();
    final e = widget.initial;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _bodyCtrl = TextEditingController(text: e?.body ?? '');
    _tagCtrl = TextEditingController();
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

  void _toggleSuggestedTag(String tag) {
    Haptics.select();
    setState(() {
      if (_tags.contains(tag)) {
        _tags.remove(tag);
      } else {
        _tags.add(tag);
      }
    });
  }

  void _submit() {
    if (!_canSave) return;
    Haptics.medium();
    Navigator.of(context).pop(
      DiaryEditorSaved(
        title: _titleCtrl.text,
        body: _bodyCtrl.text,
        mood: _mood,
        tags: _tags,
        pinned: _pinned,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final sheetBg = Color.alphaBlend(
      const Color(0x365b22bb),
      cs.surfaceContainerLow,
    );

    return Container(
      margin: EdgeInsets.only(top: Spacing.xl),
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: Radii.sheetTop,
        border: Border.all(
          color: const Color(0x559F83FF),
          width: 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x404F25CF),
            blurRadius: 28,
            offset: Offset(0, -6),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: Radii.sheetTop,
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.95),
                    radius: 1.15,
                    colors: [
                      const Color(0xFF975AFF).withValues(alpha: 0.16),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              Spacing.lg,
              Spacing.sm,
              Spacing.lg,
              Spacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: Spacing.md),
                    decoration: BoxDecoration(
                      color: cs.onSurface.withValues(alpha: 0.24),
                      borderRadius: Radii.pillAll,
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.initial == null
                            ? 'Новая запись'
                            : 'Редактировать запись',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: _pinned ? 'Открепить' : 'Закрепить',
                      onPressed: () {
                        Haptics.select();
                        setState(() => _pinned = !_pinned);
                      },
                      icon: Icon(
                        _pinned
                            ? Icons.push_pin_rounded
                            : Icons.push_pin_outlined,
                        color: _pinned
                            ? const Color(0xFFB388FF)
                            : cs.onSurfaceVariant,
                      ),
                    ),
                    if (widget.initial != null)
                      IconButton(
                        tooltip: 'Удалить запись',
                        onPressed: () {
                          Haptics.medium();
                          Navigator.of(context).pop(const DiaryEditorDeleted());
                        },
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          color: cs.error.withValues(alpha: 0.9),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: Spacing.sm),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final mood in DiaryMood.values)
                        Padding(
                          padding: const EdgeInsets.only(right: Spacing.xs),
                          child: _MoodPill(
                            mood: mood,
                            selected: _mood == mood,
                            onTap: () {
                              Haptics.select();
                              setState(() => _mood = mood);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: Spacing.md),
                TextField(
                  controller: _titleCtrl,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Заголовок (необязательно)',
                    filled: true,
                    fillColor: cs.surface.withValues(alpha: 0.42),
                    border: OutlineInputBorder(
                      borderRadius: Radii.mdAll,
                      borderSide: BorderSide(
                        color: cs.onSurface.withValues(alpha: 0.10),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: Radii.mdAll,
                      borderSide: BorderSide(
                        color: cs.onSurface.withValues(alpha: 0.10),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: Radii.mdAll,
                      borderSide: const BorderSide(
                        color: Color(0xFF9F83FF),
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.sm),
                TextField(
                  controller: _bodyCtrl,
                  autofocus: widget.initial == null,
                  minLines: 6,
                  maxLines: 14,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
                  decoration: InputDecoration(
                    hintText: 'О чём думаешь сейчас? Запиши всё, что важно…',
                    filled: true,
                    fillColor: cs.surface.withValues(alpha: 0.42),
                    border: OutlineInputBorder(
                      borderRadius: Radii.mdAll,
                      borderSide: BorderSide(
                        color: cs.onSurface.withValues(alpha: 0.10),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: Radii.mdAll,
                      borderSide: BorderSide(
                        color: cs.onSurface.withValues(alpha: 0.10),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: Radii.mdAll,
                      borderSide: const BorderSide(
                        color: Color(0xFF9F83FF),
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.md),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _tagCtrl,
                        textInputAction: TextInputAction.done,
                        onSubmitted: _addTag,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Добавить тег…',
                          prefixIcon: const Icon(Icons.tag_rounded, size: 18),
                          filled: true,
                          fillColor: cs.surface.withValues(alpha: 0.34),
                          border: OutlineInputBorder(
                            borderRadius: Radii.pillAll,
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: Spacing.xs),
                    IconButton.filledTonal(
                      onPressed: () => _addTag(_tagCtrl.text),
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0x389F83FF),
                      ),
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: Spacing.sm),
                Wrap(
                  spacing: Spacing.xs,
                  runSpacing: Spacing.xs,
                  children: [
                    for (final tag in {..._tags, ..._suggestedTags})
                      FilterChip(
                        label: Text('#$tag'),
                        selected: _tags.contains(tag),
                        onSelected: (_) => _toggleSuggestedTag(tag),
                        selectedColor: const Color(0x459F83FF),
                        side: BorderSide(
                          color: _tags.contains(tag)
                              ? const Color(0x889F83FF)
                              : cs.onSurface.withValues(alpha: 0.12),
                        ),
                        shape: const RoundedRectangleBorder(
                          borderRadius: Radii.pillAll,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: Spacing.lg),
                PressScale(
                  pressedScale: 0.96,
                  duration: Motion.normal,
                  child: SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: _canSave ? _submit : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF7B4DFF),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor:
                            cs.onSurface.withValues(alpha: 0.12),
                        shape: const RoundedRectangleBorder(
                          borderRadius: Radii.lgAll,
                        ),
                      ),
                      icon: const Icon(Icons.check_rounded),
                      label: Text(
                        widget.initial == null
                            ? 'Сохранить в дневник'
                            : 'Обновить запись',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MoodPill extends StatelessWidget {
  const _MoodPill({
    required this.mood,
    required this.selected,
    required this.onTap,
  });

  final DiaryMood mood;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.fast,
        curve: Motion.standard,
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.sm,
          vertical: Spacing.xs,
        ),
        decoration: BoxDecoration(
          borderRadius: Radii.pillAll,
          color: selected
              ? mood.accent.withValues(alpha: 0.28)
              : cs.surface.withValues(alpha: 0.36),
          border: Border.all(
            color: selected
                ? mood.accent.withValues(alpha: 0.85)
                : cs.onSurface.withValues(alpha: 0.10),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              mood.icon,
              size: 16,
              color: selected ? mood.accent : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              mood.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? cs.onSurface : cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
