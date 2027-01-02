import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart'
    show
        OverflowBoxFit,
        RenderSliverMultiBoxAdaptor,
        SliverMultiBoxAdaptorParentData;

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
  DiaryKind _kind = DiaryKind.life;
  DiaryKind _visible = DiaryKind.life;
  final _deleting = <String>{};
  int _switchId = 0;
  String? _inserting;
  int _count = 0;
  final _listKey = GlobalKey();
  List<DiaryEntry>? _source;
  final _sections = <DiaryKind, List<DiaryEntry>>{};
  final _indices = <DiaryKind, Map<String, int>>{};
  DateTime? _summaryDay;
  int _week = 0;
  int _streak = 0;
  final _scroll = ScrollController(keepScrollOffset: false);
  late final _pin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 510),
    value: 1,
  );
  final Map<String, double> _offsets = {};
  final _expanded = <String>{};
  final _drag = ValueNotifier<double>(0);
  double _distance = 0;

  void _toggle(DiaryEntry entry, List<DiaryEntry> entries) {
    if (_deleting.contains(entry.id)) return;
    Haptics.select();
    final sliver =
        _listKey.currentContext?.findRenderObject()
            as RenderSliverMultiBoxAdaptor?;
    final heights = <String, double>{};
    if (sliver != null) {
      for (
        var child = sliver.firstChild;
        child != null;
        child = sliver.childAfter(child)
      ) {
        final idx = (child.parentData as SliverMultiBoxAdaptorParentData).index;
        if (idx != null && idx < entries.length && child.hasSize) {
          heights[entries[idx].id] = child.size.height;
        }
      }
    }
    final index = entries.indexWhere((e) => e.id == entry.id);
    // Use the same sorted snapshot as the list, including pin order.
    _diary.togglePin(entry.id);
    final target = _diary.entries
        .where((e) => e.kind == entry.kind)
        .toList()
        .indexWhere((e) => e.id == entry.id);
    final remaining = 1 - Curves.easeInOutSine.transform(_pin.value);
    final h = heights[entry.id] ?? 0;
    final shifts = <String, double>{};
    double delta = 0;
    for (final pair in entries.asMap().entries) {
      final i = pair.key;
      final id = pair.value.id;
      if (!heights.containsKey(id)) continue;
      final move = i >= target && i < index
          ? -h
          : i > index && i <= target
          ? h
          : 0.0;
      if (move != 0) delta -= move.sign * heights[id]!;
      shifts[id] = move + (_offsets[id] ?? 0) * remaining;
    }
    shifts[entry.id] = (shifts[entry.id] ?? 0) + delta;
    _offsets
      ..clear()
      ..addAll(shifts);
    if (!MotionPrefs.shouldReduceMotion) _pin.forward(from: 0);
  }

  void _endSwipe(double speed) {
    final travel = _distance;
    _distance = 0;
    _drag.value = 0;
    final threshold = (MediaQuery.sizeOf(context).width * .235).clamp(
      82.0,
      115.0,
    );
    if (travel.abs() < threshold || speed * travel < -45000) return;
    final direction = travel;
    final next = direction < 0 ? DiaryKind.dream : DiaryKind.life;
    if (next != _kind) {
      Haptics.select();
      _switch(next);
    }
  }

  Future<void> _switch(DiaryKind kind) async {
    _diary.selectKind(kind);
    final id = ++_switchId;
    setState(() => _kind = kind);
    if (!MotionPrefs.shouldReduceMotion) {
      await Future<void>.delayed(const Duration(milliseconds: 155));
    }
    if (!mounted || id != _switchId || kind == _visible) return;
    // One scroll position for both sections. The viewport clamps it
    // naturally when the destination list is shorter.
    setState(() => _visible = kind);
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
    _kind = _visible = _diary.selectedKind;
    _count = _diary.totalCount;
    _diary.addListener(_onChanged);
    if (!_diary.isLoaded) {
      _loadDiary();
    }
  }

  bool _readFailed = false;
  Future<void> _loadDiary() async {
    if (_readFailed) setState(() => _readFailed = false);
    try {
      await _diary.load().timeout(const Duration(seconds: 12));
    } catch (_) {
      if (mounted && !_diary.isLoaded) setState(() => _readFailed = true);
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
    _scroll.dispose();
    _drag.dispose();
    _pin.dispose();
    _diary.removeListener(_onChanged);
    super.dispose();
  }

  Future<void> _createEntry() async {
    if (!_hasSpace()) return;
    Haptics.light();
    final res = await showDiaryEditorSheet(context, kind: _kind);
    if (res is DiaryEditorSaved && mounted && _hasSpace()) {
      _switchId++;
      _diary.selectKind(res.kind);
      _kind = _visible = res.kind;
      await _diary.addEntry(
        kind: res.kind,
        title: res.title,
        body: res.body,
        italic: res.italic,
        mood: res.mood,
        tags: res.tags,
        pinned: res.pinned,
      );
      if (mounted) {
        showBeautifulSnackBar(
          context,
          message: 'Запись сохранена в дневник',
          icon: Icons.bookmark_added_rounded,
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
      _diary.selectKind(res.kind);
      _kind = _visible = res.kind;
      await _diary.updateEntry(
        entry.copyWith(
          kind: res.kind,
          title: res.title.trim(),
          body: res.body.trimRight(),
          italic: res.italic,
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
    await Future<void>.delayed(const Duration(milliseconds: 485));
    final removed = await _diary.deleteEntry(entry.id);
    _deleting.remove(entry.id);
    if (removed == null || !mounted) return;
    showBeautifulSnackBar(
      context,
      message: 'Запись удалена',
      duration: const Duration(seconds: 5),
      groupKey: 'diary-delete',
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
    final source = _diary.entries;
    if (!identical(source, _source)) {
      _source = source;
      _sections.clear();
      _indices.clear();
      _summaryDay = null;
    }
    // A tab switch only changes the viewport. Build each index once per
    // revision, without revisiting all journal dates on every tap.
    final entries = _sections.putIfAbsent(_visible, () {
      final rows = <DiaryEntry>[];
      final positions = <String, int>{};
      for (final entry in source) {
        if (entry.kind != _visible) continue;
        positions[entry.id] = rows.length;
        rows.add(entry);
      }
      _indices[_visible] = positions;
      return rows;
    });
    final indices = _indices[_visible]!;
    final today = DateUtils.dateOnly(DateTime.now());
    if (_summaryDay != today) {
      _summaryDay = today;
      _week = _diary.entriesThisWeek;
      _streak = _diary.currentStreakDays;
    }

    return RouteSurface(
      color: violetSurface,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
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
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        _violetCore.withValues(alpha: .09),
                        Colors.transparent,
                        _violetDeep.withValues(alpha: .12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _distance = 0,
              onHorizontalDragUpdate: (d) {
                _distance += d.delta.dx;
                _drag.value = 50 * _distance / (160 + _distance.abs());
              },
              onHorizontalDragEnd: (d) => _endSwipe(d.primaryVelocity ?? 0),
              onHorizontalDragCancel: () {
                _distance = 0;
                _drag.value = 0;
              },
              child: ValueListenableBuilder<double>(
                valueListenable: _drag,
                builder: (_, x, child) => TweenAnimationBuilder<double>(
                  tween: Tween(end: x),
                  duration: Duration(milliseconds: x == 0 ? 540 : 93),
                  curve: Curves.easeOutCubic,
                  child: child,
                  builder: (_, t, content) =>
                      Transform.translate(offset: Offset(t, 0), child: content),
                ),
                child: CustomScrollView(
                  controller: _scroll,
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
                    SliverToBoxAdapter(
                      child: AnimatedSize(
                        duration: const Duration(milliseconds: 475),
                        curve: Curves.easeInOutSine,
                        alignment: Alignment.topCenter,
                        child:
                            _diary.isLoaded &&
                                entries.every((e) => _deleting.contains(e.id))
                            ? Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: Spacing.md,
                                ),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0, end: 1),
                                  duration: const Duration(milliseconds: 450),
                                  curve: Curves.easeInOutSine,
                                  builder: (_, t, child) =>
                                      Opacity(opacity: t, child: child),
                                  child: _emptyState(theme),
                                ),
                              )
                            : const SizedBox(width: double.infinity),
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
                          12,
                        ),
                        sliver: !_diary.isLoaded
                            ? SliverToBoxAdapter(
                                child: Center(
                                  child: _readFailed
                                      ? TextButton(
                                          onPressed: _loadDiary,
                                          child: const Text(
                                            'Повторить загрузку дневника',
                                          ),
                                        )
                                      : const CircularProgressIndicator(),
                                ),
                              )
                            : SliverList.builder(
                                key: _listKey,
                                itemCount: entries.length,
                                findChildIndexCallback: (key) {
                                  if (key is! ValueKey<String>) return null;
                                  return indices[key.value];
                                },
                                itemBuilder: (_, i) {
                                  final entry = entries[i];
                                  return TweenAnimationBuilder<double>(
                                    key: ValueKey(entry.id),
                                    duration: const Duration(milliseconds: 475),
                                    curve: Curves.easeInOutSine,
                                    tween: Tween(
                                      begin: _inserting == entry.id ? 0.0 : 1.0,
                                      end: _deleting.contains(entry.id)
                                          ? 0.0
                                          : 1.0,
                                    ),
                                    builder: (_, t, child) => ClipRect(
                                      clipBehavior: t == 1
                                          ? Clip.none
                                          : Clip.hardEdge,
                                      child: Align(
                                        alignment: Alignment.topCenter,
                                        heightFactor: t,
                                        child: Opacity(
                                          opacity: t,
                                          child: child,
                                        ),
                                      ),
                                    ),
                                    child: AnimatedBuilder(
                                      animation: _pin,
                                      builder: (_, child) {
                                        final t = Curves.easeInOutSine
                                            .transform(_pin.value);
                                        return Transform.translate(
                                          offset: Offset(
                                            0,
                                            (_offsets[entry.id] ?? 0) * (1 - t),
                                          ),
                                          child: child,
                                        );
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: Spacing.sm,
                                        ),
                                        child: _DiaryEntryCard(
                                          entry: entry,
                                          expanded: _expanded.contains(
                                            entry.id,
                                          ),
                                          onExpand: () => setState(() {
                                            if (!_expanded.add(entry.id)) {
                                              _expanded.remove(entry.id);
                                            }
                                          }),
                                          onTap: () => _editEntry(entry),
                                          onTogglePin: () =>
                                              _toggle(entry, entries),
                                          onDelete: () async {
                                            if (await confirmDiaryDelete(
                                                  context,
                                                ) &&
                                                mounted) {
                                              await _deleteWithUndo(entry);
                                            }
                                          },
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 14, 12, 26),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: TiltLabel(
                              stable: true,
                              child: Text(
                                'Новый День — Новый Ты🦊',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface.withValues(alpha: .55),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroSummaryCard(ThemeData theme) {
    final total = _diary.totalCount;
    final week = _week;
    final streak = _streak;

    return Container(
      decoration: BoxDecoration(
        borderRadius: Radii.xlAll,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xff442e70),
            const Color(0xff37295d),
            const Color(0xff211b41),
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
            Positioned.fill(
              child: IgnorePointer(
                child: TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 530),
                  curve: Curves.easeInOutSine,
                  tween: Tween(end: _kind == DiaryKind.dream ? 1.0 : 0.0),
                  builder: (_, t, child) => CustomPaint(painter: _DiarySky(t)),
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
                        color: const Color(0xAFEEE8FF),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'AES-256',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: const Color(0xAFEEE8FF),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Spacing.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      AnimatedCounter(
                        sample: '88',
                        alignment: Alignment.centerRight,
                        duration: const Duration(milliseconds: 650),
                        curve: Curves.easeInOutSine,
                        value: total.toDouble(),
                        style: theme.textTheme.displaySmall?.copyWith(
                          color: const Color(0xF5FFFAFF),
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
                          layoutBuilder: (child, old) => Stack(
                            alignment: Alignment.centerLeft,
                            children: [...old, ?child],
                          ),
                          child: Text(
                            _pluralEntries(total),
                            key: ValueKey(_pluralEntries(total)),
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: const Color(0xC4F4EEFF),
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
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: _diary.isLoaded ? _createEntry : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xD17A51D8),
                          foregroundColor: const Color(0xDAFFFFFF),
                          shape: const RoundedRectangleBorder(
                            borderRadius: Radii.mdAll,
                          ),
                        ),
                        icon: const Icon(Icons.draw_rounded),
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

class _DiarySky extends CustomPainter {
  const _DiarySky(this.night);
  final double night;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width * .78, size.height * .39);
    final radius = size.shortestSide * .108;
    final glow = Color.lerp(
      const Color(0xffffcba7),
      const Color(0xffb1e7ff),
      night,
    )!;
    final halo = Rect.fromCircle(center: Offset.zero, radius: radius * 3.5);
    canvas.drawOval(
      halo,
      Paint()
        ..shader = RadialGradient(
          colors: [glow.withValues(alpha: .35), glow.withValues(alpha: 0)],
        ).createShader(halo),
    );
    final moon = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: Offset.zero, radius: radius));
    final cut = Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(radius * (2 - 1.6 * night), -radius * .34),
          radius: radius * .92,
        ),
      );
    canvas.drawPath(
      Path.combine(PathOperation.difference, moon, cut),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [const Color(0xfffff4dc), glow],
        ).createShader(moon.getBounds()),
    );
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 4; i++) {
      pen.color = glow.withValues(alpha: .26 - i * .041);
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: radius * (1.32 + i * .36)),
        3.5 + i * .17,
        3.4,
        false,
        pen,
      );
    }
    for (final p in const [
      Offset(-1.68, -.64),
      Offset(.84, -1.45),
      Offset(1.72, .32),
      Offset(-.25, -1.78),
    ]) {
      final c = p * radius;
      pen.color = glow.withValues(alpha: .85);
      canvas.drawLine(c - const Offset(0, 3), c + const Offset(0, 3), pen);
      canvas.drawLine(c - const Offset(2, 0), c + const Offset(2, 0), pen);
    }
    for (int i = 0; i < 6; i++) {
      final y = radius * (.59 + i * .15);
      pen.color = glow.withValues(alpha: .27 - i * .032);
      canvas.drawPath(
        Path()
          ..moveTo(-radius * 2.1, y + 5)
          ..cubicTo(
            -radius,
            y - 21,
            radius * .4,
            y + 20,
            size.width * .24,
            y - 17,
          ),
        pen,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DiarySky oldDelegate) => night != oldDelegate.night;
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
    required this.expanded,
    required this.onExpand,
    required this.onDelete,
  });

  final DiaryEntry entry;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;
  final bool expanded;
  final VoidCallback onExpand;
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
      pressAlignment: Alignment.topCenter,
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
          onLongPress: onExpand,
          borderRadius: Radii.lgAll,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: Radii.lgAll,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    accent.withValues(alpha: .13),
                    cs.surfaceContainerHigh.withValues(alpha: 0.56),
                  ),
                  cs.surfaceContainerHigh.withValues(alpha: 0.38),
                ],
              ),
              border: Border.all(color: cs.onSurface.withValues(alpha: 0.08)),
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
                  AnimatedSize(
                    alignment: Alignment.topLeft,
                    duration: const Duration(milliseconds: 510),
                    curve: Curves.easeInOutSine,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 470),
                      switchInCurve: Curves.easeInOutSine,
                      switchOutCurve: Curves.easeInOutSine,
                      transitionBuilder: (child, t) =>
                          FadeTransition(opacity: t, child: child),
                      layoutBuilder: (current, old) => Stack(
                        alignment: Alignment.topLeft,
                        clipBehavior: Clip.none,
                        children: [
                          for (final fading in old)
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              child: IgnorePointer(
                                child: ExcludeSemantics(child: fading),
                              ),
                            ),
                          ?current,
                        ],
                      ),
                      child: SizedBox(
                        key: ValueKey((entry.title, entry.body, entry.italic)),
                        width: double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _ReadingLines(
                              text: entry.displayTitle,
                              expanded: expanded,
                              lines: 2,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontSize: 22,
                                height: 1.22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (entry.body.isNotEmpty) ...[
                              const SizedBox(height: 7),
                              _EntryText(
                                body: entry.body,
                                expanded: expanded,
                                italic: entry.italic,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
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
                            child: TiltLabel(
                              stable: true,
                              child: Text(
                                '#$tag',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurface.withValues(alpha: .77),
                                ),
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

class _EntryText extends StatelessWidget {
  const _EntryText({
    required this.body,
    required this.expanded,
    required this.italic,
  });
  final bool italic;
  final String body;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge?.copyWith(
      fontSize: 18,
      height: 1.43,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      color: theme.colorScheme.onSurface.withValues(alpha: .84),
    );
    // Avoid laying out hundreds of thousands of characters in one paragraph.
    if (expanded && body.length > 6000) {
      return _LongReadingPane(body: body, style: style);
    }
    return _ReadingLines(
      text: body.length > 6000 ? body.characters.take(640).toString() : body,
      lines: 6,
      expanded: expanded,
      style: style,
    );
  }
}

// Lay out the paragraph once at its reading width. Only the viewport
// changes height, including during a reversal or an interrupted press.
class _ReadingLines extends StatelessWidget {
  const _ReadingLines({
    required this.text,
    required this.lines,
    required this.expanded,
    required this.style,
  });
  final String text;
  final int lines;
  final bool expanded;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final font = MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 18);
    return ClipRect(
      key: lines == 6 ? const ValueKey('reading-body') : null,
      child: AnimatedSize(
        alignment: Alignment.topLeft,
        duration: MotionPrefs.shouldReduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 630),
        curve: Curves.easeInOutSine,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: expanded
                ? double.infinity
                : (font * (style?.height ?? 1.43) * lines).ceilToDouble(),
          ),
          child: OverflowBox(
            fit: OverflowBoxFit.deferToChild,
            alignment: Alignment.topLeft,
            maxHeight: double.infinity,
            child: TiltLabel(stable: true, child: Text(text, style: style)),
          ),
        ),
      ),
    );
  }
}

class _LongReadingPane extends StatefulWidget {
  const _LongReadingPane({required this.body, this.style});
  final String body;
  final TextStyle? style;
  @override
  State<_LongReadingPane> createState() => _LongReadingPaneState();
}

class _LongReadingPaneState extends State<_LongReadingPane> {
  final chunks = <String>[];
  late Iterator<String> source;
  bool done = false;
  void reset() {
    chunks.clear();
    source = widget.body.characters.iterator;
    done = false;
  }

  @override
  void initState() {
    super.initState();
    reset();
  }

  @override
  void didUpdateWidget(_LongReadingPane old) {
    super.didUpdateWidget(old);
    if (old.body != widget.body) reset();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .55,
    child: ListView.builder(
      primary: false,
      padding: EdgeInsets.zero,
      itemBuilder: (_, i) {
        while (!done && chunks.length <= i) {
          final part = StringBuffer();
          while (part.length < 2400) {
            if (!source.moveNext()) {
              done = true;
              break;
            }
            final c = source.current;
            part.write(c);
            if (part.length >= 1800 && c.trim().isEmpty) break;
          }
          if (part.isNotEmpty) chunks.add(part.toString());
        }
        return i < chunks.length ? Text(chunks[i], style: widget.style) : null;
      },
    ),
  );
}
