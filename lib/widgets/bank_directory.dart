import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/bank_registry.dart';
import '../utils/bank_directory_data.dart';
import 'smooth_typing.dart';
import '../utils/design_tokens.dart';
import '../utils/snackbar.dart';
import '../utils/steady_scroll_physics.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

class BankDirectoryController extends ValueNotifier<BankRegistry> {
  BankDirectoryController() : super(BankRegistry.bundled);
  bool _closed = false;
  int _revision = 0;

  Future<bool> refresh({bool force = false}) async {
    final revision = ++_revision;
    var loaded = false;
    await for (final data in BankRegistry.updates(force: force)) {
      if (_closed || revision != _revision) break;
      value = data;
      loaded = true;
    }
    return loaded;
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

class BankDirectorySection extends StatefulWidget {
  const BankDirectorySection({super.key, this.controller});
  final BankDirectoryController? controller;
  @override
  State<BankDirectorySection> createState() => _BankDirectorySectionState();
}

class _BankDirectorySectionState extends State<BankDirectorySection> {
  final _local = BankDirectoryController();
  BankDirectoryController get _registry => widget.controller ?? _local;
  Offset? _origin;
  @override
  void initState() {
    super.initState();
    if (widget.controller == null) _local.refresh();
  }

  @override
  void dispose() {
    _local.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final origin = _origin ?? MediaQuery.sizeOf(context).center(Offset.zero);
    _origin = null;
    await showWalletCard(context, _BankPicker(registry: _registry), at: origin);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Список банков + кошельки',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: Spacing.sm),
        PressScale(
          pressedScale: .97,
          curve: Curves.easeInOutSine,
          releaseCurve: Curves.easeInOutSine,
          duration: const Duration(milliseconds: 470),
          releaseDuration: const Duration(milliseconds: 670),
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
                  title: _BankCount(
                    'Банки и кошельки',
                    registry.names.length + walletOperators.length,
                  ),
                  subtitle: _RegistryTime(registry.date),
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
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 520),
    curve: Curves.easeOutCubic,
    builder: (_, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 5 * (1 - t)), child: child),
    ),
    child: TweenAnimationBuilder<int>(
      tween: IntTween(begin: count, end: count),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeInOutSine,
      builder: (_, value, _) => TiltLabel(child: Text('$label: $value')),
    ),
  );
}

class _RegistryTime extends StatefulWidget {
  const _RegistryTime(this.date);
  final String date;
  @override
  State<_RegistryTime> createState() => _RegistryTimeState();
}

class _RegistryTimeState extends State<_RegistryTime>
    with WidgetsBindingObserver {
  Timer? _timer;
  late String _time;
  void _sync() {
    _timer?.cancel();
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    _time =
        "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} МСК";
    final next = DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    _timer = Timer(next.difference(now), () => setState(_sync));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(_sync);
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
    style: Theme.of(context).textTheme.bodySmall,
    child: Wrap(
      spacing: 6,
      children: [
        TiltLabel(child: Text('Реестр ЦБ · ${widget.date.split(',').first}')),
        _ChangingText('• $_time'),
      ],
    ),
  );
}

class _ChangingText extends StatelessWidget {
  const _ChangingText(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 490),
    switchInCurve: Curves.easeOutCubic,
    layoutBuilder: (current, old) =>
        Stack(alignment: Alignment.centerLeft, children: [...old, ?current]),
    child: TiltLabel(key: ValueKey(text), child: Text(text)),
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
  final BankDirectoryController registry;
  @override
  State<_BankPicker> createState() => _BankPickerState();
}

class _BankPickerState extends State<_BankPicker>
    with SingleTickerProviderStateMixin {
  final _input = TextEditingController();
  static const _key = 'wallet.personal.p2p.v1';
  final _ratings = <String, int>{};
  SharedPreferences? _prefs;

  @override
  void initState() {
    super.initState();
    _loadRatings();
  }

  Future<void> _loadRatings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      _prefs = prefs;
      final data =
          jsonDecode(prefs.getString(_key) ?? '{}') as Map<String, dynamic>;
      setState(() {
        for (final e in data.entries) {
          final score = e.value;
          if (score is int && score >= 1 && score <= 5) {
            _ratings.putIfAbsent(e.key, () => score);
          }
        }
      });
    } catch (_) {
      // A damaged preference does not prevent use of the directory.
    }
  }

  Future<void> _rate(String name, int score) async {
    setState(() {
      if (score == 0) {
        _ratings.remove(name);
      } else {
        _ratings[name] = score;
      }
    });
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      if (await prefs.setString(_key, jsonEncode(_ratings))) return;
    } catch (_) {}
    if (mounted) {
      showBeautifulSnackBar(
        context,
        message: 'Оценка сохранена только до закрытия списка',
      );
    }
  }

  Widget _rating(String name) {
    final score = _ratings[name];
    final cs = Theme.of(context).colorScheme;
    return PopupMenuButton<int>(
      tooltip: 'Моя оценка P2P · $name',
      onSelected: (value) => _rate(name, value),
      itemBuilder: (_) => [
        for (var i = 5; i >= 1; i--)
          PopupMenuItem(value: i, child: Text('★  $i из 5')),
        if (score != null)
          const PopupMenuItem(value: 0, child: Text('Убрать оценку')),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              score == null ? Icons.star_border_rounded : Icons.star_rounded,
              size: 17,
              color: cs.primary,
            ),
            const SizedBox(width: 3),
            Text(
              score?.toString() ?? '—',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ],
        ),
      ),
    );
  }

  late final _results = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 330),
    reverseDuration: const Duration(milliseconds: 155),
  );
  late final _fade = _results.drive(CurveTween(curve: Curves.easeInOutSine));

  Future<void> _filter(String value) async {
    // Replace the visible rows only at zero opacity. Rapid input shares
    // the outgoing fade and always resolves to the current query.
    if (_results.status == AnimationStatus.reverse) return;
    if (_scroll.hasClients && _scroll.offset > 0) {
      unawaited(
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 155),
          curve: Curves.easeOutCubic,
        ),
      );
    }
    await _results.reverse();
    if (!mounted) return;
    setState(() => _query = _input.text);
    _results.forward();
  }

  String _query = '';
  final _scroll = ScrollController();
  @override
  void dispose() {
    _input.dispose();
    _results.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder(
      valueListenable: widget.registry,
      builder: (context, registry, _) {
        final matches = directoryResults(_query, registry.names, _ratings);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: RefreshIndicator(
            onRefresh: () async {
              final fresh = widget.registry.refresh(force: true);
              await Future<void>.delayed(const Duration(milliseconds: 600));
              final loaded = await fresh;
              if (mounted && !loaded) {
                showBeautifulSnackBar(
                  this.context,
                  message:
                      'Не удалось обновить реестр ЦБ. Сохранён прежний список.',
                );
              }
            },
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
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: TiltLabel(
                          child: Text(
                            'Список банков + кошельки',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      SmoothTyping(
                        controller: _input,
                        initialOpacity: .18,
                        style: theme.textTheme.bodyLarge,
                        builder: (style) => TextField(
                          controller: _input,
                          style: style,
                          inputFormatters: [
                            LengthLimitingTextInputFormatter(
                              35,
                              maxLengthEnforcement:
                                  MaxLengthEnforcement.enforced,
                            ),
                          ],
                          textInputAction: TextInputAction.search,
                          cursorOpacityAnimates: true,
                          enableInteractiveSelection: false,
                          magnifierConfiguration:
                              TextMagnifierConfiguration.disabled,
                          contextMenuBuilder: (_, _) => const SizedBox.shrink(),
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: _filter,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: theme.colorScheme.surface.withValues(
                              alpha: .5,
                            ),
                            border: const OutlineInputBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(26),
                              ),
                            ),
                            prefixIcon: const Icon(Icons.search_rounded),
                            labelText: 'Поиск по названию',
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: _BankCount('Найдено', matches.length),
                      ),
                      _RegistryTime(registry.date),
                      const SizedBox(height: 6),
                      Text(
                        '★ Мои оценки P2P · от 5 до 1. Нажмите на звезду, чтобы оценить свой опыт.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'ЭДС · небанковские операторы из перечня ЦБ на 01.12.2026. Доступность кошельков уточняйте у оператора.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
                SliverFadeTransition(
                  opacity: _fade,
                  sliver: matches.isEmpty
                      ? const SliverToBoxAdapter(
                          child: Center(
                            child: TiltLabel(child: Text('Ничего не найдено')),
                          ),
                        )
                      : SliverList.builder(
                          itemCount: matches.length,
                          itemBuilder: (context, index) => Container(
                            key: ValueKey(matches[index]),
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: ShapeDecoration(
                              color: theme.colorScheme.primary.withValues(
                                alpha: .055,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(26),
                                side: BorderSide(
                                  color: theme.colorScheme.primary.withValues(
                                    alpha: .23,
                                  ),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                _BankMark(matches[index]),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      TiltLabel(
                                        child: Text(
                                          shortBankName(matches[index]),
                                          semanticsLabel: matches[index],
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                      ),
                                      if (walletOperators.containsKey(
                                        matches[index],
                                      ))
                                        Text(
                                          'ЭДС',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color:
                                                    theme.colorScheme.primary,
                                              ),
                                        ),
                                    ],
                                  ),
                                ),
                                _rating(matches[index]),
                              ],
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Local decorative marks stay consistent when filtering or reordering.
class _BankMark extends StatelessWidget {
  const _BankMark(this.name);
  final String name;
  static const _icons = [
    Icons.account_balance_rounded,
    Icons.diamond_outlined,
    Icons.savings_outlined,
    Icons.apartment_rounded,
    Icons.shield_outlined,
    Icons.hexagon_outlined,
    Icons.token_rounded,
    Icons.local_florist_outlined,
    Icons.auto_awesome_rounded,
    Icons.public_rounded,
    Icons.wallet_outlined,
  ];
  @override
  Widget build(BuildContext context) {
    final seed = name.codeUnits.fold<int>(
      0,
      (h, c) => (h * 31 + c) & 0x7fffffff,
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = HSLColor.fromAHSL(
      1,
      (seed % 360).toDouble(),
      .62,
      dark ? .73 : .36,
    ).toColor();
    return ExcludeSemantics(
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: [
              color.withValues(alpha: .21),
              color.withValues(alpha: .055),
            ],
          ),
          border: Border.all(color: color.withValues(alpha: .24)),
        ),
        child: Icon(
          _icons[seed % _icons.length],
          size: 17,
          color: color.withValues(alpha: .85),
        ),
      ),
    );
  }
}

Future<void> showWalletCard(
  BuildContext context,
  Widget content, {
  Offset? at,
}) async {
  final safeTop = MediaQuery.paddingOf(context).top;
  final origin = at ?? MediaQuery.sizeOf(context).center(Offset.zero);
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: .22),
    transitionDuration: const Duration(milliseconds: 480),
    transitionBuilder: (context, animation, _, child) {
      final t = Curves.easeInOutSine.transform(animation.value);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: Transform.scale(
            scale: .92 + .08 * t,
            filterQuality: t == 1 ? null : FilterQuality.medium,
            child: child,
          ),
        ),
      );
    },
    pageBuilder: (context, _, _) => SafeArea(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        padding: MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, box) {
            final w = math.min(box.maxWidth * .95, 348.0);
            final h = math.min(box.maxHeight, 438.0);
            final point = origin - Offset(0, safeTop) - const Offset(12, 12);
            final left = at == null
                ? (box.maxWidth - w) / 2
                : (point.dx - (point.dx + w < box.maxWidth ? 22 : w - 22))
                      .clamp(0.0, box.maxWidth - w);
            final top = at == null
                ? (box.maxHeight - h) / 2
                : (point.dy - h * .65).clamp(0.0, box.maxHeight - h);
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
                      child: content,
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

// Non-bank operators only. Banks are already represented in FullCoList.
// https://www.cbr.ru/vfs/psystem/rops/list_electronic_money_operators.xlsx
// Bank of Russia, 01.12.2026. Aliases are for display and search.
const walletOperators = <String, String>{
  "ООО РНКО \"Единая касса\"": "Единая касса",
  "ООО НКО \"МОБИ.Деньги\"": "МОБИ.Деньги",
  "ООО НКО \"Мобильная карта\"": "Мобильная карта",
  "НКО \"МОНЕТА\" (ООО)": "МОНЕТА",
  "АО РНКО \"НОДА\"": "НОДА",
  "НКО \"Перспектива\" (ООО)": "Перспектива",
  "НКО \"Платежи и Расчеты\" (АО)": "Платежи и Расчеты",
  "РНКО \"ВК Платёжные решения\" (ООО)": "ВК Платёжные решения",
  "РНКО \"Платежный Центр\" (ООО)": "Платежный Центр",
  "ООО НКО \"ПэйПал РУ\"": "ПэйПал РУ",
  "ООО НКО \"Расчетные Решения\"": "Расчетные Решения",
  "ООО \"НКО \"ЭЛЕКСИР\"": "ЭЛЕКСИР",
  "ООО НКО \"ЭЛПЛАТ\"": "ЭЛПЛАТ",
  "ООО НКО \"ЮМани\"": "ЮМани",
};

String shortBankName(String name) {
  if (walletOperators.containsKey(name)) return walletOperators[name]!;
  if (name.length <= 28) return name;
  final compact = name
      .replaceFirst(RegExp(r'^(?:(?:ПАО|АО|ООО|АКБ|КБ|ОАО|ЗАО)\s+)+'), '')
      .replaceFirst(RegExp(r'\s+\(?(?:ПАО|АО|ООО|ОАО|ЗАО)\)?$'), '')
      .trim();
  return compact.isEmpty ? name : compact;
}

List<String> directoryResults(
  String query,
  List<String> banks,
  Map<String, int> ratings,
) {
  final q = _normalize(query);
  final entries = [...banks, ...walletOperators.keys].where((name) {
    if (q.isEmpty || _normalize(name).contains(q)) return true;
    if (!walletOperators.containsKey(name)) return false;
    return 'кошелек эдс'.contains(q) ||
        (walletOperators[name] == 'ЮМани' &&
            'юмани юmoney yoomoney яндекс.деньги'.contains(q));
  }).toList();
  final keys = {
    for (final name in entries)
      name: _normalize(shortBankName(name)).replaceAll('"', ''),
  };
  entries.sort((a, b) {
    final score = (ratings[b] ?? 0).compareTo(ratings[a] ?? 0);
    return score != 0 ? score : keys[a]!.compareTo(keys[b]!);
  });
  return entries;
}
