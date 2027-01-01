import 'package:material_ui/material_ui.dart';

import '../models/diary_entry.dart';
import '../services/diary_service.dart';
import '../services/haptics.dart';
import '../utils/design_tokens.dart';
import '../utils/motion_prefs.dart';
import '../utils/page_transitions.dart';
import '../utils/snackbar.dart';
import '../utils/steady_scroll_physics.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../widgets/rolling_counter.dart';
import 'diary_editor_sheet.dart';

/// Личный дневник «Атараксия» в стиле профиля и кошелька,
/// с мягкой фиолетовой отсветкой внутри.
class DiaryScreen extends StatefulWidget {
  const DiaryScreen({super.key, this.service});

  final DiaryService? service;

  @override
  State<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends State<DiaryScreen>
    with SingleTickerProviderStateMixin {
  late final DiaryService _diary;
  late final AnimationController _glowCtrl;
  DiaryKind _kind = DiaryKind.life;
  DiaryKind _visible = DiaryKind.life;
  final _deleting = <String>{};
  int _switchId = 0;
  String? _inserting;
  int _count = 0;

  Future<void> _switch(DiaryKind kind) async {
    final id = ++_switchId;
    setState(() => _kind = kind);
    if (!MotionPrefs.shouldReduceMotion) {
      await Future<void>.delayed(const Duration(milliseconds: 155));
    }
    if (mounted && id == _switchId) setState(() => _visible = kind);
  }

  bool _hasSpace() {
    if (_diary.totalCount < DiaryService.maxEntries) return true;
    showBeautifulSnackBar(
      context,
      message: 'Дневник заполнен. Освободи место для записи.',
      icon: Icons.book_outlined,
      iconColor: _violetCore,
    );
    return false;
  }

  static const _violetTint = Color(0x325b22bb);
  static const _violetCore = Color(0xFF9F83FF);
  static const _violetDeep = Color(0xFF5B22BB);

  @override
  void initState() {
    super.initState();
    _diary = widget.service ?? DiaryService();
    _count = _diary.totalCount;
    _diary.addListener(_onChanged);
    if (!_diary.isLoaded) {
      _diary.load();
    }
    _glowCtrl = AnimationController(
      vsync: MotionPrefs.ambient(this),
      duration: const Duration(milliseconds: 3600),
    );
    MotionPrefs.enabled.addListener(_syncGlow);
    _syncGlow();
  }

  void _syncGlow() {
    if (MotionPrefs.shouldReduceMotion) {
      _glowCtrl.stop();
      _glowCtrl.value = 0.5;
    } else if (!_glowCtrl.isAnimating) {
      _glowCtrl.repeat(reverse: true);
    }
  }

  void _onChanged() {
    if (_diary.totalCount == _count + 1) {
      final id = _diary.entries
          .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b)
          .id;
      _inserting ??= id;
      WidgetsBinding.instance.addPostFrameCallback((_) => _inserting = null);
    }
    _count = _diary.totalCount;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    MotionPrefs.enabled.removeListener(_syncGlow);
    _glowCtrl.dispose();
    _diary.removeListener(_onChanged);
    super.dispose();
  }

  Future<void> _createEntry() async {
    if (!_hasSpace()) return;
    Haptics.light();
    final res = await showDiaryEditorSheet(context, kind: _kind);
    if (res is DiaryEditorSaved && mounted && _hasSpace()) {
      _switchId++;
      _kind = _visible = res.kind;
      await _diary.addEntry(
        kind: res.kind,
        title: res.title,
        body: res.body,
        mood: res.mood,
        tags: res.tags,
        pinned: res.pinned,
      );
      if (mounted) {
        showBeautifulSnackBar(
          context,
          message: 'Запись сохранена в дневник',
          icon: Icons.auto_awesome_rounded,
          iconColor: _violetCore,
        );
      }
    }
  }

  Future<void> _editEntry(DiaryEntry entry) async {
    Haptics.light();
    final res = await showDiaryEditorSheet(context, initial: entry);
    if (res is DiaryEditorSaved) {
      _switchId++;
      _kind = _visible = res.kind;
      await _diary.updateEntry(
        entry.copyWith(
          kind: res.kind,
          title: res.title.trim(),
          body: res.body.trimRight(),
          mood: res.mood,
          tags: res.tags,
          pinned: res.pinned,
        ),
      );
    } else if (res is DiaryEditorDeleted) {
      await _deleteWithUndo(entry);
    }
  }

  Future<void> _deleteWithUndo(DiaryEntry entry) async {
    if (!mounted || !_deleting.add(entry.id)) return;
    setState(() {});
    await Future<void>.delayed(const Duration(milliseconds: 360));
    final removed = await _diary.deleteEntry(entry.id);
    _deleting.remove(entry.id);
    if (removed == null || !mounted) return;
    showBeautifulSnackBar(
      context,
      message: 'Запись удалена',
      icon: Icons.delete_outline_rounded,
      iconColor: _violetCore,
      actionLabel: 'Отменить',
      onAction: () {
        if (mounted && _hasSpace()) {
          _inserting = removed.id;
          _diary.restoreEntry(removed);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final violetSurface = Color.alphaBlend(_violetTint, cs.surface);
    final entries = _diary.entries
        .where((e) => e.kind == _visible)
        .toList(growable: false);

    return RouteSurface(
      color: violetSurface,
      child: Scaffold(
        backgroundColor: violetSurface,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          centerTitle: true,
          title: Text('Дневник', style: cs.sectionHeading),
        ),
        body: Stack(
          children: [
            // Мягкая фиолетовая отсветка внутри экрана — парная к алой в кошельке.
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _glowCtrl,
                  builder: (context, _) {
                    final pulse = 0.85 + 0.15 * _glowCtrl.value;
                    return Stack(
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: const Alignment(-0.75, -0.88),
                              radius: 1.05,
                              colors: [
                                _violetCore.withValues(alpha: 0.16 * pulse),
                                _violetDeep.withValues(alpha: 0.08 * pulse),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: const SizedBox.expand(),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: const Alignment(0.85, 0.78),
                              radius: 0.95,
                              colors: [
                                const Color(
                                  0xFF7B4DFF,
                                ).withValues(alpha: 0.12 * pulse),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            CustomScrollView(
              physics: const SteadyScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    Spacing.md,
                    Spacing.xs,
                    Spacing.md,
                    Spacing.md,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      children: [
                        _heroSummaryCard(theme),
                        const SizedBox(height: Spacing.md),
                        DiaryKinds(value: _kind, onChanged: _switch),
                      ],
                    ),
                  ),
                ),
                SliverAnimatedOpacity(
                  opacity: _visible == _kind ? 1 : 0,
                  duration: Duration(
                    milliseconds: _visible == _kind ? 310 : 155,
                  ),
                  curve: Curves.easeInOutSine,
                  sliver: SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      Spacing.md,
                      0,
                      Spacing.md,
                      96,
                    ),
                    sliver: entries.isEmpty
                        ? SliverToBoxAdapter(
                            child: _diary.isLoaded
                                ? _emptyState(theme)
                                : const Center(
                                    child: CircularProgressIndicator(),
                                  ),
                          )
                        : SliverList.builder(
                            itemCount: entries.length,
                            findChildIndexCallback: (key) {
                              if (key is! ValueKey<String>) return null;
                              final i = entries.indexWhere(
                                (e) => e.id == key.value,
                              );
                              return i < 0 ? null : i;
                            },
                            itemBuilder: (_, i) {
                              final entry = entries[i];
                              return TweenAnimationBuilder<double>(
                                key: ValueKey(entry.id),
                                duration: const Duration(milliseconds: 350),
                                curve: Curves.easeInOutSine,
                                tween: Tween(
                                  begin: _inserting == entry.id ? 0.0 : 1.0,
                                  end: _deleting.contains(entry.id) ? 0.0 : 1.0,
                                ),
                                builder: (_, t, child) => ClipRect(
                                  child: Align(
                                    alignment: Alignment.topCenter,
                                    heightFactor: t,
                                    child: Opacity(opacity: t, child: child),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: Spacing.sm,
                                  ),
                                  child: _DiaryEntryCard(
                                    entry: entry,
                                    onTap: () => _editEntry(entry),
                                    onTogglePin: () {
                                      Haptics.select();
                                      _diary.togglePin(entry.id);
                                    },
                                    onDelete: () => _deleteWithUndo(entry),
                                  ),
                                ),
                              );
                            },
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

  Widget _heroSummaryCard(ThemeData theme) {
    final cs = theme.colorScheme;
    final total = _diary.totalCount;
    final week = _diary.entriesThisWeek;
    final streak = _diary.currentStreakDays;

    return Container(
      decoration: BoxDecoration(
        borderRadius: Radii.xlAll,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(const Color(0x526E35E8), cs.surfaceContainerHigh),
            Color.alphaBlend(const Color(0x3D43168F), cs.surfaceContainer),
          ],
        ),
        border: Border.all(
          color: _violetCore.withValues(alpha: 0.36),
          width: 1.1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x344F25CF),
            blurRadius: 22,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: Radii.xlAll,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.8, -0.7),
                      radius: 1.1,
                      colors: [
                        _violetCore.withValues(alpha: 0.22),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Spacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: Radii.pillAll,
                              color: _violetCore.withValues(alpha: 0.20),
                              border: Border.all(
                                color: _violetCore.withValues(alpha: 0.42),
                              ),
                            ),
                            child: Text(
                              'Твоя Атараксия🍬',
                              style: theme.textTheme.labelSmall?.copyWith(
                                letterSpacing: .2,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFD6C8FF),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'AES-256',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Spacing.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      AnimatedCounter(
                        duration: const Duration(milliseconds: 650),
                        curve: Curves.easeInOutSine,
                        value: total.toDouble(),
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                          height: 1,
                        ),
                      ),
                      const SizedBox(width: Spacing.xs),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 380),
                          child: Text(
                            _pluralEntries(total),
                            key: ValueKey(_pluralEntries(total)),
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: cs.onSurface.withValues(alpha: .68),
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Spacing.md),
                  Wrap(
                    runSpacing: 6,
                    children: [
                      _StatBadge(
                        value: streak,
                        icon: Icons.local_fire_department_rounded,
                        label: '${_pluralDays(streak)} подряд',
                      ),
                      const SizedBox(width: Spacing.sm),
                      _StatBadge(
                        icon: Icons.calendar_today_rounded,
                        value: week,
                        label: 'за неделю',
                      ),
                    ],
                  ),
                  const SizedBox(height: Spacing.lg),
                  PressScale(
                    pressedScale: 0.96,
                    duration: Motion.normal,
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton.icon(
                        onPressed: _createEntry,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF7B4DFF),
                          foregroundColor: const Color(0xDAFFFFFF),
                          shape: const RoundedRectangleBorder(
                            borderRadius: Radii.mdAll,
                          ),
                        ),
                        icon: const Icon(Icons.edit_note_rounded),
                        label: const Text(
                          'Новая запись',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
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
      ),
    );
  }

  Widget _emptyState(ThemeData theme) {
    final cs = theme.colorScheme;
    final hasFilter = _visible == DiaryKind.dream;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.xl,
        vertical: Spacing.xxl,
      ),
      decoration: BoxDecoration(
        borderRadius: Radii.lgAll,
        color: cs.surfaceContainerHigh.withValues(alpha: 0.34),
        border: Border.all(color: _violetCore.withValues(alpha: 0.22)),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _violetCore.withValues(alpha: 0.16),
              border: Border.all(color: _violetCore.withValues(alpha: 0.35)),
            ),
            child: const Icon(
              Icons.menu_book_rounded,
              color: _violetCore,
              size: 28,
            ),
          ),
          const SizedBox(height: Spacing.md),
          Text(
            hasFilter ? 'Здесь будут твои сны' : 'Страницы пока чисты',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: Spacing.xs),
          Text(
            hasFilter
                ? 'Запиши сон сразу после пробуждения, пока помнишь детали.'
                : 'Здесь удобно фиксировать мысли, сны, идеи и моменты спокойствия. Всё шифруется на устройстве.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  static String _pluralEntries(int n) {
    final mod100 = n % 100;
    if (mod100 >= 11 && mod100 <= 14) return 'записей';
    return switch (n % 10) {
      1 => 'запись',
      2 || 3 || 4 => 'записи',
      _ => 'записей',
    };
  }

  static String _pluralDays(int n) {
    final mod100 = n % 100;
    if (mod100 >= 11 && mod100 <= 14) return 'дней';
    return switch (n % 10) {
      1 => 'день',
      2 || 3 || 4 => 'дня',
      _ => 'дней',
    };
  }
}

class _StatBadge extends StatelessWidget {
  const _StatBadge({
    required this.icon,
    required this.label,
    required this.value,
  });
  final int value;

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: Radii.pillAll,
        color: Colors.black.withValues(alpha: 0.18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFFD6C8FF)),
          const SizedBox(width: 6),
          AnimatedCounter(
            value: value.toDouble(),
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeInOutSine,
            style: theme.textTheme.labelMedium?.copyWith(
              color: const Color(0xFFEDE6FF),
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: const Color(0xFFEDE6FF),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DiaryEntryCard extends StatelessWidget {
  const _DiaryEntryCard({
    required this.entry,
    required this.onTap,
    required this.onTogglePin,
    required this.onDelete,
  });

  final DiaryEntry entry;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;
  final VoidCallback onDelete;

  static const _months = <String>[
    'янв',
    'фев',
    'мар',
    'апр',
    'мая',
    'июн',
    'июл',
    'авг',
    'сен',
    'окт',
    'ноя',
    'дек',
  ];

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(dt.year, dt.month, dt.day);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (date == today) return 'Сегодня, $hh:$mm';
    if (date == today.subtract(const Duration(days: 1))) {
      return 'Вчера, $hh:$mm';
    }
    return '${dt.day} ${_months[dt.month - 1]}, $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accent = entry.mood.accent;

    return PressScale(
      pressedScale: .968,
      liquidCard: true,
      matchTiltTiming: true,
      softTilt: true,
      deferToChildPress: true,
      duration: const Duration(milliseconds: 530),
      releaseDuration: const Duration(milliseconds: 720),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: Radii.lgAll,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: Radii.lgAll,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    accent.withValues(alpha: entry.pinned ? 0.18 : 0.10),
                    cs.surfaceContainerHigh.withValues(alpha: 0.56),
                  ),
                  cs.surfaceContainerHigh.withValues(alpha: 0.38),
                ],
              ),
              border: Border.all(
                color: entry.pinned
                    ? accent.withValues(alpha: 0.52)
                    : cs.onSurface.withValues(alpha: 0.09),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(Spacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: Radii.pillAll,
                          color: accent.withValues(alpha: 0.20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(entry.kind.icon, size: 13, color: accent),
                            const SizedBox(width: 5),
                            Text(
                              entry.kind.label,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Spacing.xs),
                      Expanded(
                        child: Text(
                          _formatDate(entry.createdAt),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DiaryAction(
                        icon: entry.pinned
                            ? Icons.push_pin_rounded
                            : Icons.push_pin_outlined,
                        label: entry.pinned ? 'Открепить' : 'Закрепить',
                        onTap: onTogglePin,
                      ),
                      DiaryAction(
                        icon: Icons.delete_outline_rounded,
                        label: 'Удалить',
                        onTap: onDelete,
                      ),
                    ],
                  ),
                  const SizedBox(height: Spacing.xs),
                  TiltLabel(
                    stable: true,
                    child: Text(
                      entry.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (entry.body.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    TiltLabel(
                      stable: true,
                      child: Text(
                        entry.body.trimLeft().characters.take(320).toString(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurface.withValues(alpha: 0.84),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                  if (entry.tags.isNotEmpty) ...[
                    const SizedBox(height: Spacing.sm),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tag in entry.tags)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: Radii.pillAll,
                              color: cs.surface.withValues(alpha: 0.36),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Text(
                              '#$tag',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: const Color(0xFFD6C8FF),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
