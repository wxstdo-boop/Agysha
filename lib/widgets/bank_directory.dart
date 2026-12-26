import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import '../services/bank_registry.dart';
import '../utils/bank_directory_data.dart';
import '../utils/context_menu.dart';
import '../utils/design_tokens.dart';
import '../utils/steady_scroll_physics.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

class BankDirectorySection extends StatefulWidget {
  const BankDirectorySection({super.key});
  @override
  State<BankDirectorySection> createState() => _BankDirectorySectionState();
}

class _BankDirectorySectionState extends State<BankDirectorySection> {
  final _registry = ValueNotifier(BankRegistry.bundled);
  late final StreamSubscription<BankRegistry> _subscription;
  Offset? _origin;

  @override
  void initState() {
    super.initState();
    _subscription = BankRegistry.updates().listen(
      (value) => _registry.value = value,
    );
  }

  @override
  void dispose() {
    _subscription.cancel();
    _registry.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final safeTop = MediaQuery.paddingOf(context).top;
    final origin = _origin ?? MediaQuery.sizeOf(context).center(Offset.zero);
    _origin = null;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withValues(alpha: .22),
      transitionDuration: const Duration(milliseconds: 260),
      transitionBuilder: (context, animation, _, child) {
        final t = Curves.easeOutCubic.transform(animation.value);
        return Opacity(
          opacity: t,
          child: Transform.scale(scale: .96 + .04 * t, child: child),
        );
      },
      pageBuilder: (context, _, _) => SafeArea(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (context, box) {
              final w = math.min(box.maxWidth, 380.0);
              final h = math.min(box.maxHeight, 490.0);
              final point = origin - Offset(0, safeTop) - const Offset(12, 12);
              final left =
                  (point.dx - (point.dx + w < box.maxWidth ? 22 : w - 22))
                      .clamp(0.0, box.maxWidth - w);
              final top =
                  (point.dy + h + 10 < box.maxHeight
                          ? point.dy + 10
                          : point.dy - h - 10)
                      .clamp(0.0, box.maxHeight - h);
              final colors = Theme.of(context).colorScheme;
              return Stack(
                children: [
                  Positioned(
                    left: left,
                    top: top,
                    width: w,
                    height: h,
                    child: Material(
                      clipBehavior: Clip.antiAlias,
                      elevation: 12,
                      color: colors.surfaceContainerHigh,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: colors.primary.withValues(alpha: .28),
                        ),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              colors.primary.withValues(alpha: .10),
                              colors.primary.withValues(alpha: 0),
                            ],
                          ),
                        ),
                        child: _BankPicker(registry: _registry),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Список банков',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: Spacing.sm),
        PressScale(
          pressedScale: .97,
          duration: const Duration(milliseconds: 220),
          releaseDuration: const Duration(milliseconds: 380),
          scrollAxis: Axis.vertical,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => _origin = details.globalPosition,
            onTap: _open,
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: ValueListenableBuilder(
                valueListenable: _registry,
                builder: (context, registry, _) => ListTile(
                  leading: const Icon(Icons.account_balance_rounded),
                  title: TiltLabel(
                    child: _BankCount(
                      'Действующих банков',
                      registry.names.length,
                    ),
                  ),
                  subtitle: TiltLabel(
                    child: _ChangingText('Реестр ЦБ · ${registry.date}'),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BankCount extends StatelessWidget {
  const _BankCount(this.label, this.count);
  final String label;
  final int count;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<int>(
    tween: IntTween(begin: count, end: count),
    duration: const Duration(milliseconds: 320),
    curve: Curves.easeOutCubic,
    builder: (_, value, _) => Text('$label: $value'),
  );
}

class _ChangingText extends StatelessWidget {
  const _ChangingText(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 240),
    switchInCurve: Curves.easeOutCubic,
    layoutBuilder: (current, old) =>
        Stack(alignment: Alignment.centerLeft, children: [...old, ?current]),
    child: Text(text, key: ValueKey(text)),
  );
}

String _normalize(String input) =>
    input.trim().toLowerCase().replaceAll('ё', 'е');
List<String> searchLicensedBanks(
  String query, [
  List<String> names = licensedBankNames,
]) {
  final normalized = _normalize(query);
  if (normalized.isEmpty) return names;
  return names
      .where((name) => _normalize(name).contains(normalized))
      .toList(growable: false);
}

class _BankPicker extends StatefulWidget {
  const _BankPicker({required this.registry});
  final ValueNotifier<BankRegistry> registry;
  @override
  State<_BankPicker> createState() => _BankPickerState();
}

class _BankPickerState extends State<_BankPicker> {
  String _query = '';
  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder(
      valueListenable: widget.registry,
      builder: (context, registry, _) {
        final matches = searchLicensedBanks(_query, registry.names);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: CustomScrollView(
            controller: _scroll,
            physics: const SteadyScrollPhysics(
              parent: BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
            ),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Список банков',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    TextField(
                      contextMenuBuilder: minimalContextMenuBuilder,
                      onChanged: (value) {
                        if (_scroll.hasClients && _scroll.offset > 0) {
                          _scroll.jumpTo(0);
                        }
                        setState(() => _query = value);
                      },
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded),
                        labelText: 'Поиск по названию',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: _BankCount('Найдено', matches.length),
                    ),
                    Text(
                      'Реестр ЦБ · ${registry.date}',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
              if (matches.isEmpty)
                const SliverToBoxAdapter(
                  child: Center(child: Text('Ничего не найдено')),
                )
              else
                SliverList.builder(
                  itemCount: matches.length,
                  itemBuilder: (context, index) => Container(
                    key: ValueKey(matches[index]),
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: theme.colorScheme.outlineVariant.withValues(
                            alpha: .4,
                          ),
                        ),
                      ),
                    ),
                    child: Text(
                      matches[index],
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
