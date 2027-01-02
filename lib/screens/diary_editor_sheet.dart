import 'package:material_ui/material_ui.dart';

import '../models/diary_entry.dart';
import '../utils/diary_ink.dart';
import '../services/haptics.dart';
import '../widgets/smooth_typing.dart';
import '../widgets/smooth_caret.dart';
import '../widgets/tilt_surface.dart';
import '../utils/context_menu.dart';
import '../utils/page_transitions.dart';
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
    this.bodyInk = const [],
    this.titleInk = const [],
  });

  final String title;
  final String body;
  final DiaryMood mood;
  final DiaryKind kind;
  final List<String> tags;
  final bool pinned;
  final List<TextRange> bodyInk;
  final List<TextRange> titleInk;
}

class DiaryEditorDeleted extends DiaryEditorResult {
  const DiaryEditorDeleted();
}

/// Открывает плавный нижний лист создания или редактирования записи дневника.
Future<bool> confirmDiaryDelete(BuildContext context) async {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return await showDialog<bool>(
        context: context,
        barrierColor: const Color(0x64190738),
        builder: (dialog) => BackPreview(
          child: AlertDialog(
            backgroundColor: dark
                ? const Color(0xff292239)
                : const Color(0xfff6f0ff),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: const BorderSide(color: Color(0x669F83FF), width: 1.5),
            ),
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: Color(0xff9f83ff),
            ),
            title: const Text('Удалить запись?'),
            actions: [
              PressScale(
                pressedScale: .85,
                softTilt: true,
                maxTiltAngle: .16,
                minTapProgress: .5,
                duration: const Duration(milliseconds: 265),
                releaseDuration: const Duration(milliseconds: 440),
                child: TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: TiltLabel(
                    stable: true,
                    child: Text(
                      'Отмена',
                      style: TextStyle(
                        color: dark
                            ? const Color(0xffd5c7ff)
                            : const Color(0xff64449b),
                      ),
                    ),
                  ),
                ),
              ),
              PressScale(
                pressedScale: .85,
                softTilt: true,
                maxTiltAngle: .16,
                minTapProgress: .5,
                duration: const Duration(milliseconds: 265),
                releaseDuration: const Duration(milliseconds: 440),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xff7050b6),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const TiltLabel(stable: true, child: Text('Удалить')),
                ),
              ),
            ],
          ),
        ),
      ) ??
      false;
}

Future<DiaryEditorResult?> showDiaryEditorSheet(
  BuildContext context, {
  DiaryEntry? initial,
  DiaryKind kind = DiaryKind.life,
}) {
  return showGeneralDialog<DiaryEditorResult>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x52190738),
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
    pageBuilder: (_, animation, secondary) => _DiaryKeyboardFrame(
      child: BackPreview(
        child: _DiaryEditorSheet(initial: initial, kind: initial?.kind ?? kind),
      ),
    ),
  );
}

class _DiaryKeyboardFrame extends StatelessWidget {
  const _DiaryKeyboardFrame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.viewPaddingOf(context);
    final height = MediaQuery.sizeOf(context).height;
    final available = (height - safe.vertical - 24).clamp(0.0, height);
    final sheet = (height * .89).clamp(0.0, available);
    final travel = (available - sheet) / 2;
    // The modal barrier stays at screen size while only the form moves.
    return Padding(
      padding: safe + const EdgeInsets.all(12),
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: (inset - safe.bottom).clamp(0.0, travel)),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          builder: (_, lift, form) =>
              Transform.translate(offset: Offset(0, -lift), child: form),
          child: SizedBox(
            height: sheet,
            child: RepaintBoundary(child: child),
          ),
        ),
      ),
    );
  }
}

// Only the scroll extent follows the IME. The form keeps its size and
// TextField still receives system insets for caret visibility.
class _EditorScroll extends StatelessWidget {
  const _EditorScroll({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        17,
        17,
        17,
        17 + (inset - bottom).clamp(0.0, inset),
      ),
      child: child,
    );
  }
}

class _DiaryEditorSheet extends StatefulWidget {
  const _DiaryEditorSheet({this.initial, required this.kind});
  final DiaryKind kind;
  final DiaryEntry? initial;

  @override
  State<_DiaryEditorSheet> createState() => _DiaryEditorSheetState();
}

class _DiaryEditorSheetState extends State<_DiaryEditorSheet> {
  late final DiaryInk _titleCtrl;
  late final DiaryInk _bodyCtrl;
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
    _titleCtrl = DiaryInk(e?.title ?? '', e?.titleInk ?? const []);
    _bodyCtrl = DiaryInk(e?.body ?? '', e?.bodyInk ?? const []);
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
    final clean = raw.replaceAll('#', '').trim();
    if (clean.isEmpty ||
        _tags.length >= DiaryEntry.maxTags ||
        clean.characters.length > DiaryEntry.maxTagLength) {
      return;
    }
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
        titleInk: DiaryInk.slice(
          _titleCtrl.ranges,
          _titleCtrl.text.length - _titleCtrl.text.trimLeft().length,
          _titleCtrl.text.trim().length,
        ),
        bodyInk: DiaryInk.slice(
          _bodyCtrl.ranges,
          0,
          _bodyCtrl.text.trimRight().length,
        ),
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
      borderSide: BorderSide.none,
    );
    return Focus(
      canRequestFocus: false,
      child: Builder(
        builder: (ctx) {
          final active = Focus.of(ctx).hasFocus;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 425),
            curve: Curves.easeInOutSine,
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(21),
              border: Border.all(
                width: active ? 1.85 : 1.35,
                color: active
                    ? const Color(0xA8936BEE)
                    : cs.onSurface.withValues(alpha: .14),
              ),
            ),
            child: SmoothTyping(
              controller: controller,
              smoothCursor: !body || !_longText,
              enabled: !body || !_longText,
              animateHeight: false,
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
                  enabled: !tag || _tags.length < DiaryEntry.maxTags,
                  scrollController: scroll,
                  style: style,
                  magnifierConfiguration: TextMagnifierConfiguration.disabled,
                  showCursor:
                      (body && _longText) || !SmoothTyping.animatedCaret(ctx),
                  selectionControls: SmoothTyping.balls(ctx),
                  contextMenuBuilder: minimalContextMenuBuilder,
                  minLines: body ? 7 : 1,
                  maxLines: body ? 7 : 1,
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
                    hintText: body ? null : hint,
                    hintFadeDuration: const Duration(milliseconds: 320),
                    hint: body
                        ? AnimatedSwitcher(
                            duration: const Duration(milliseconds: 510),
                            switchInCurve: Curves.easeInOutSine,
                            switchOutCurve: Curves.easeInOutSine,
                            layoutBuilder: (current, old) => Stack(
                              alignment: Alignment.centerLeft,
                              children: [...old, ?current],
                            ),
                            child: Text(
                              hint,
                              key: ValueKey(hint),
                              style: TextStyle(
                                fontSize: 19.5,
                                height: 1.24,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface.withValues(alpha: .52),
                              ),
                            ),
                          )
                        : null,
                    hintStyle: TextStyle(
                      color: cs.onSurface.withValues(alpha: .49),
                    ),
                    filled: true,
                    fillColor: cs.onSurface.withValues(alpha: .048),
                    border: border,
                    enabledBorder: border,
                    focusedBorder: border,
                    disabledBorder: border,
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
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final editing = widget.initial != null;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 590,
          maxHeight: MediaQuery.sizeOf(context).height * .91,
        ),
        child: SizedBox(
          width: double.infinity,
          height: double.infinity,
          child: Material(
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            color: Color.alphaBlend(
              const Color(0x245B22BB),
              cs.surfaceContainerLow,
            ).withValues(alpha: .97),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(31),
              side: const BorderSide(color: Color(0x599F83FF), width: 1.35),
            ),
            child: _EditorScroll(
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
                          onTap: () async {
                            if (await confirmDiaryDelete(context) &&
                                context.mounted) {
                              Navigator.pop(
                                context,
                                const DiaryEditorDeleted(),
                              );
                            }
                          },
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
                  _field(
                    _tagCtrl,
                    'Добавить тег',
                    tag: true,
                    limit: DiaryEntry.maxTagLength,
                  ),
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
                                label: TiltLabel(
                                  stable: true,
                                  child: Text(
                                    '#$tag',
                                    overflow: TextOverflow.ellipsis,
                                  ),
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
                    duration: const Duration(milliseconds: 460),
                    releaseDuration: const Duration(milliseconds: 690),
                    curve: Curves.easeInOutSine,
                    releaseCurve: Curves.easeInOutSine,
                    matchTiltTiming: true,
                    completeTapTilt: true,
                    minTapProgress: .55,
                    enabled: _ready,
                    child: TweenAnimationBuilder<double>(
                      duration: const Duration(milliseconds: 590),
                      curve: Curves.easeInOutSine,
                      tween: Tween(end: _ready ? 1.0 : 0.0),
                      builder: (_, t, child) {
                        final ink = Color.lerp(
                          cs.onSurface.withValues(alpha: .44),
                          const Color(0xBDFFFFFF),
                          t,
                        )!;
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: Radii.pillAll,
                            gradient: LinearGradient(
                              colors: [
                                Color.lerp(
                                  Color.alphaBlend(
                                    cs.onSurface.withValues(alpha: .07),
                                    cs.surfaceContainerLow,
                                  ),
                                  const Color(0xff8254d5),
                                  t,
                                )!,
                                Color.lerp(
                                  Color.alphaBlend(
                                    cs.onSurface.withValues(alpha: .09),
                                    cs.surfaceContainerLow,
                                  ),
                                  const Color(0xff5934b4),
                                  t,
                                )!,
                              ],
                            ),
                          ),
                          child: TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 54),
                              backgroundColor: Colors.transparent,
                              disabledBackgroundColor: Colors.transparent,
                              animationDuration: Duration.zero,
                            ),
                            onPressed: _ready ? _submit : null,
                            child: TiltLabel(
                              stable: true,
                              child: Text(
                                editing
                                    ? 'Сохранить изменения'
                                    : 'Сохранить в дневник',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 17,
                                  color: ink,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 15),
                  TiltLabel(
                    stable: true,
                    child: Text(
                      'Новый День — Старый Ты🦊',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface.withValues(alpha: .55),
                      ),
                    ),
                  ),
                ],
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
          color:
              icon == Icons.push_pin_rounded ||
                  icon == Icons.delete_outline_rounded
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
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: Radii.pillAll,
        color: cs.onSurface.withValues(alpha: .052),
        border: Border.all(width: 2.25, color: const Color(0x699F83FF)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: .5,
                    heightFactor: 1,
                    child: TweenAnimationBuilder<double>(
                      duration: const Duration(milliseconds: 545),
                      curve: Curves.easeInOutSine,
                      tween: Tween(end: value == DiaryKind.dream ? 1.0 : 0.0),
                      builder: (_, t, _) => FractionalTranslation(
                        translation: Offset(t, 0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: Radii.pillAll,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color.lerp(
                                  const Color(0x5DA068D7),
                                  const Color(0x596776E9),
                                  t,
                                )!,
                                Color.lerp(
                                  const Color(0x437C51BB),
                                  const Color(0x427C4BCA),
                                  t,
                                )!,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final k in DiaryKind.values)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: value == k,
                      child: PressScale(
                        pressedScale: .954,
                        matchTiltTiming: true,
                        completeTapTilt: true,
                        minTapProgress: .58,
                        smoothPressOverlay: true,
                        curve: Curves.easeInOutSine,
                        releaseCurve: Curves.easeInOutSine,
                        duration: const Duration(milliseconds: 490),
                        releaseDuration: const Duration(milliseconds: 715),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (value != k) {
                              Haptics.select();
                              onChanged(k);
                            }
                          },
                          child: SizedBox(
                            height: 50,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: AnimatedOpacity(
                                  duration: const Duration(milliseconds: 465),
                                  curve: Curves.easeInOutSine,
                                  opacity: value == k ? .90 : .63,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Icon(
                                            k.icon,
                                            size: 22,
                                            color: cs.onSurface,
                                          ),
                                          Positioned(
                                            top: -3,
                                            right: -5,
                                            child: Icon(
                                              k == DiaryKind.dream
                                                  ? Icons.auto_awesome
                                                  : Icons.wb_sunny_rounded,
                                              size: 11,
                                              color: const Color(0xffaa85ff),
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
                                            color: cs.onSurface,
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
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
