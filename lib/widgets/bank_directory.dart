import '../utils/page_transitions.dart' show BackPreview;

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/locale_provider.dart';
import '../l10n/translations.dart';
import '../services/bank_registry.dart';
import '../utils/bank_directory_data.dart';
import 'smooth_typing.dart';
import 'digit_dissolve.dart';
import '../utils/design_tokens.dart';
import '../utils/snackbar.dart';
import '../utils/steady_scroll_physics.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

String _label(BuildContext context, String key) => Translations.tFor(
  context
          .dependOnInheritedWidgetOfExactType<LocaleProvider>()
          ?.locale
          .languageCode ??
      'ru',
  'ton$key',
);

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

// Do not rescan and normalize the entire registry on balance changes.
final _registryCounts = Expando<int>();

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
        TiltLabel(
          stable: true,
          child: Text(
            _label(context, 'Directory'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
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
                    _label(context, 'TotalEntries'),
                    (_registryCounts[registry] ??= _uniqueBanks([
                          ...registry.names,
                          ...walletOperators.keys,
                        ]).length) +
                        telegramWallets.length,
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

class _BankCount extends ImplicitlyAnimatedWidget {
  const _BankCount(this.label, this.count)
    : super(
        duration: const Duration(milliseconds: 780),
        curve: Curves.easeInOutSine,
      );
  final String label;
  final int count;
  @override
  AnimatedWidgetBaseState<_BankCount> createState() => _BankCountState();
}

class _BankCountState extends AnimatedWidgetBaseState<_BankCount> {
  Tween<double>? _number;
  static const digits = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
  double _digit = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final painter = TextPainter(
      text: TextSpan(
        text: '000',
        style: DefaultTextStyle.of(context).style.merge(digits),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    _digit = painter.width / 3;
    painter.dispose();
  }

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _number =
        visitor(
              _number,
              widget.count.toDouble(),
              (v) => Tween<double>(begin: v as double),
            )
            as Tween<double>?;
  }

  @override
  void initState() {
    super.initState();
    _number!
      ..begin = 0
      ..end = widget.count.toDouble();
    controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final value = MediaQuery.disableAnimationsOf(context)
        ? widget.count
        : _number!.evaluate(animation).round();
    return Semantics(
      label: '${widget.label}: ${widget.count}',
      excludeSemantics: true,
      child: RepaintBoundary(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${widget.label}: ', maxLines: 1),
              SizedBox(
                width: (_digit * 3).ceilToDouble() + 1,
                child: Center(
                  key: ValueKey('count-${widget.label}'),
                  child: Text(
                    '$value',
                    style: digits,
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _ChangingText('Реестр ЦБ • ${widget.date.split(',').first.trim()}'),
        _RegistryClock(_time),
      ],
    ),
  );
}

class _ChangingText extends StatefulWidget {
  const _ChangingText(this.text);
  final String text;

  @override
  State<_ChangingText> createState() => _ChangingTextState();
}

/// Одна строка, без стопки старых копий: разделитель не двоится,
/// и дата с временем едут одним и тем же растворением.
class _ChangingTextState extends State<_ChangingText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade;
  late String _shown;

  @override
  void initState() {
    super.initState();
    _shown = widget.text;
    _fade =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 380),
          value: 1,
        )..addStatusListener((status) {
          if (status != AnimationStatus.dismissed || !mounted) return;
          setState(() => _shown = widget.text);
          _fade.forward();
        });
  }

  @override
  void didUpdateWidget(covariant _ChangingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text == _shown) {
      if (_fade.status == AnimationStatus.reverse) _fade.forward();
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _shown = widget.text);
      _fade.value = 1;
      return;
    }
    if (_fade.status != AnimationStatus.reverse) _fade.reverse();
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _fade.drive(CurveTween(curve: Curves.easeInOutSine)),
    child: TiltLabel(
      stable: true,
      child: Text(
        _shown,
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
    ),
  );
}

/// Часы рядом с датой реестра. Двоеточие стоит на месте: меняются только
/// цифры, и старая копия разделителя не остаётся поверх новой.
class _RegistryClock extends StatefulWidget {
  const _RegistryClock(this.time);
  final String time;
  @override
  State<_RegistryClock> createState() => _RegistryClockState();
}

class _RegistryClockState extends State<_RegistryClock> {
  late String _previous = widget.time;
  @override
  void didUpdateWidget(_RegistryClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.time != oldWidget.time) _previous = oldWidget.time;
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(widget.time),
    tween: Tween(begin: _previous == widget.time ? 1 : 0, end: 1),
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 900,
    ),
    builder: (_, t, _) => DigitDissolve(
      from: '• $_previous',
      to: '• ${widget.time}',
      progress: t,
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
    ),
  );
}

String _normalize(String input) =>
    _cleanBankLabel(input).toLowerCase().replaceAll('ё', 'е');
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
  (BankRegistry, String, bool)? _filterKey;
  List<String> _rows = const [];

  List<String> _matchingRows(BankRegistry registry) {
    final key = (registry, _query, _rated);
    if (key == _filterKey) return _rows;
    final matches = directoryResults(_query, registry.names);
    if (_rated) {
      matches.removeWhere(
        (name) =>
            registry.creditRatingFor(name) == null &&
            !p2pPersonFriendly(name) &&
            !virtualCardApplications.containsKey(name),
      );
    }
    _filterKey = key;
    return _rows = matches;
  }

  final _input = TextEditingController();
  late final _results = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 410),
    reverseDuration: const Duration(milliseconds: 225),
  );
  late final _fade = _results.drive(CurveTween(curve: Curves.easeInOutSine));

  Future<void> _filter(String value) async {
    // Replace the visible rows only at zero opacity. Rapid input shares
    // the outgoing fade and always resolves to the current query.
    if (_results.status == AnimationStatus.reverse) return;
    if (value != _query && _scroll.hasClients && _scroll.offset > 0) {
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
    setState(() {
      _query = _input.text;
      _rated = _requestedRating;
    });
    _results.forward();
  }

  bool _requestedRating = false;
  bool _rated = false;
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
        final matches = _matchingRows(registry);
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
                            _label(context, 'Directory'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      SmoothTyping(
                        controller: _input,
                        smoothCursor: true,
                        initialOpacity: .18,
                        style: theme.textTheme.bodyLarge,
                        builder: (style) => TextField(
                          selectionControls: SmoothTyping.balls(context),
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
                          showCursor: !SmoothTyping.animatedCaret(context),
                          cursorOpacityAnimates: false,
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
                      const SizedBox(height: 4),
                      Text(
                        'Кредитные рейтинги АКРА • выборочно',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(end: _requestedRating ? 1.0 : 0.0),
                          curve: Curves.easeInOutSine,
                          duration: const Duration(milliseconds: 470),
                          builder: (_, phase, _) {
                            final colors = theme.colorScheme;
                            final bg = Color.lerp(
                              colors.surfaceContainer,
                              colors.primaryContainer,
                              phase,
                            )!;
                            final ink = colors.onSurfaceVariant;
                            return PressScale(
                              pressedScale: .925,
                              pressedOpacity: 1,
                              completeTapTilt: true,
                              softTilt: true,
                              surfaceStretch: 0,
                              minTapProgress: .82,
                              maxTiltAngle: .079,
                              curve: Curves.easeInOutSine,
                              releaseCurve: Curves.easeInOutSine,
                              duration: const Duration(milliseconds: 390),
                              releaseDuration: const Duration(
                                milliseconds: 740,
                              ),
                              scrollAxis: Axis.vertical,
                              keySurface: Container(
                                margin: const EdgeInsets.symmetric(vertical: 6),
                                decoration: BoxDecoration(
                                  color: bg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Color.lerp(
                                      colors.outlineVariant,
                                      colors.primary,
                                      phase,
                                    )!,
                                  ),
                                ),
                              ),
                              child: FilterChip(
                                color: const WidgetStatePropertyAll(
                                  Colors.transparent,
                                ),
                                side: BorderSide.none,
                                labelStyle: theme.textTheme.labelLarge,
                                showCheckmark: false,
                                label: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 24,
                                      child: Opacity(
                                        opacity: phase,
                                        child: Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                          color: ink,
                                        ),
                                      ),
                                    ),
                                    Flexible(
                                      child: Transform.translate(
                                        offset: Offset(-12 * (1 - phase), 0),
                                        // FilterChip inherits fade overflow, which
                                        // bypasses the static glyph texture.
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: TiltLabel(
                                            stable: true,
                                            doubleSample: true,
                                            child: Text(
                                              _label(context, 'OnlyRatings'),
                                              maxLines: 1,
                                              overflow: TextOverflow.clip,
                                              style: theme.textTheme.labelLarge!
                                                  .copyWith(
                                                    inherit: false,
                                                    color: ink,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                selected: _requestedRating,
                                onSelected: (value) {
                                  setState(() => _requestedRating = value);
                                  unawaited(_filter(_input.text));
                                },
                              ),
                            );
                          },
                        ),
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
                            child: TiltLabel(
                              child: Text('Ничего не найдено 🎃'),
                            ),
                          ),
                        )
                      : SliverList.builder(
                          itemCount: matches.length,
                          itemBuilder: (context, index) {
                            final rating = registry.creditRatingFor(
                              matches[index],
                            );
                            final products =
                                _products[matches[index]] ?? const <String>[];
                            final loyal =
                                _query.trim().isEmpty &&
                                p2pPersonFriendly(matches[index]);
                            final actionIndex = products.indexWhere(
                              virtualCardApplications.containsKey,
                            );
                            final separateBadge = loyal && actionIndex < 0;
                            return Container(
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
                                            semanticsLabel: _cleanBankLabel(
                                              matches[index],
                                            ),
                                            style: theme.textTheme.titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                        for (final product in products) ...[
                                          TiltLabel(
                                            stable: true,
                                            child: Text(
                                              product ==
                                                      'Цифровая карта Райффайзенбанка'
                                                  ? '$product · нужна пластиковая карта'
                                                  : product,
                                              style: theme.textTheme.labelSmall,
                                            ),
                                          ),
                                          if (virtualCardApplications[product]
                                              case final url?)
                                            FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  _CardApplication(url),
                                                  if (loyal &&
                                                      product ==
                                                          products[actionIndex]) ...[
                                                    const SizedBox(width: 6),
                                                    const _P2PLoyalPill(),
                                                  ],
                                                ],
                                              ),
                                            )
                                          else if (cardGuides[product]
                                              case final guide?)
                                            _CardApplication(
                                              guide.url,
                                              caption: guide.caption,
                                            ),
                                        ],
                                        if (walletOperators.containsKey(
                                          matches[index],
                                        ))
                                          TiltLabel(
                                            stable: true,
                                            child: Text(
                                              'Оператор ЭДС',
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .primary,
                                                  ),
                                            ),
                                          ),
                                        if (telegramWallets.containsKey(
                                          matches[index],
                                        ))
                                          TiltLabel(
                                            stable: true,
                                            child: Text(
                                              telegramWallets[matches[index]]!,
                                              style: theme.textTheme.labelSmall,
                                            ),
                                          ),
                                        if (rating != null || separateBadge)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 5,
                                            ),
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  if (rating != null)
                                                    _CreditRatingPill(rating),
                                                  if (rating != null &&
                                                      separateBadge)
                                                    const SizedBox(width: 6),
                                                  if (separateBadge)
                                                    const _P2PLoyalPill(),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                if (_query.trim().isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 16),
                      child: Text(
                        '«Реже блокируют» — по отзывам, не гарантия. '
                        'Лояльных к P2P банков нет: Т-Банк, Сбер, ВТБ, Альфа '
                        'и Озон проверяют переводы по 115-ФЗ и 161-ФЗ.',
                        style: theme.textTheme.bodySmall,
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

/// Displays the unmodified agency rating on its national scale.
// Only exact issuer/product matches. Never build a URL from search input
// or a downloaded bank name. The landing page must offer issue without plastic.
const virtualCardApplications = <String, String>{
  'ООО "ОЗОН Банк"': _ozonCard,
  'Ozon Карта': _ozonCard,
  'ПАО "МТС-Банк"': _mtsCard,
  'Виртуальная МТС Деньги': _mtsCard,
  'ООО НКО "ЮМани"': _yuCard,
  'Виртуальная карта ЮМани': _yuCard,
  'Карта ЮMoney для онлайн-шопинга': 'https://yoomoney.ru/cards/onlinevirtual',
};
const _ozonCard = 'https://bank.ozon.ru/promo/cards/';
const _mtsCard = 'https://mtsdengi.ru/karti/debet-mts-dengi-virtual/';
const _yuCard = 'https://yoomoney.ru/cards/virtual';

class _CardApplication extends StatelessWidget {
  const _CardApplication(this.url, {this.caption});
  final String? caption;
  final String url;

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } on Exception {
      // The device may have no browser.
    }
    if (context.mounted) {
      showBeautifulSnackBar(context, message: _label(context, 'CardLinkError'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.primary;
    return Semantics(
      link: true,
      label: _label(context, 'Cards'),
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: ink,
          backgroundColor: ink.withValues(alpha: .09),
          side: BorderSide(color: ink.withValues(alpha: .22)),
          shape: const StadiumBorder(),
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          textStyle: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: () => _open(context),
        icon: const SizedBox(
          width: 21,
          height: 18,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                bottom: 0,
                child: Icon(Icons.credit_card_rounded, size: 17),
              ),
              Positioned(
                right: 0,
                top: 0,
                child: Icon(Icons.auto_awesome_rounded, size: 10),
              ),
            ],
          ),
        ),
        label: Text(caption ?? _label(context, 'ApplyCard')),
      ),
    );
  }
}

class _CreditRatingPill extends StatelessWidget {
  const _CreditRatingPill(this.rating);
  final BankCreditRating rating;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label:
          'Кредитный рейтинг АКРА: ${rating.value}, '
          'по раскрытию банка на $bankCreditRatingsAsOf',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: theme.colorScheme.primary.withValues(alpha: .08),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: theme.colorScheme.primary.withValues(alpha: .25),
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            child: TiltLabel(
              child: Text(
                rating.value,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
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

// Клавиатура Android меняет inset каждый кадр. Продолжаем движение с
// текущей скоростью вместо перезапуска кривой при каждом уведомлении.
class _InsetFollower extends StatefulWidget {
  const _InsetFollower({required this.child});
  final Widget child;
  @override
  State<_InsetFollower> createState() => _InsetFollowerState();
}

class _InsetFollowerState extends State<_InsetFollower>
    with SingleTickerProviderStateMixin {
  late final _inset = AnimationController.unbounded(vsync: this);
  double? _target;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final y = MediaQuery.viewInsetsOf(context).bottom;
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (_target == null || reduce) {
      _inset.value = y;
    } else if (y != _target) {
      _inset.animateWith(
        SpringSimulation(
          SpringDescription.withDampingRatio(mass: 1, stiffness: 340, ratio: 1),
          _inset.value,
          y,
          _inset.velocity,
          snapToEnd: true,
        ),
      );
    }
    _target = y;
  }

  @override
  void dispose() {
    _inset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _inset,
    child: widget.child,
    builder: (_, child) => Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        12,
        12,
        12 + math.max(0.0, _inset.value),
      ),
      child: child,
    ),
  );
}

Future<void> showWalletCard(
  BuildContext context,
  Widget content, {
  Offset? at,
  bool protected = false,
}) async {
  final safeTop = MediaQuery.paddingOf(context).top;
  final origin = at ?? MediaQuery.sizeOf(context).center(Offset.zero);
  final route = RawDialogRoute<void>(
    barrierDismissible: !protected,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x4936000b),
    transitionDuration: const Duration(milliseconds: 480),
    transitionBuilder: (context, animation, _, child) {
      final t = Curves.easeInOutSine.transform(animation.value);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: Transform.scale(
            scale: .92 + .08 * t,
            filterQuality: t == 1 ? null : FilterQuality.high,
            child: child,
          ),
        ),
      );
    },
    pageBuilder: (context, _, _) => BackPreview(
      child: SafeArea(
        child: _InsetFollower(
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
                      elevation: protected ? 0 : 12,
                      color: protected
                          ? Color.alphaBlend(
                              const Color(0x16780818),
                              colors.surfaceContainerHigh,
                            ).withValues(alpha: .91)
                          : colors.surfaceContainerHigh,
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
                        child: MediaQuery.removeViewInsets(
                          context: context,
                          removeBottom: true,
                          child: content,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
  await Navigator.of(context, rootNavigator: true).push(route);
  // Контроллеры полей и защита окна нужны до последнего кадра закрытия.
  await route.completed;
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

// Отдельные продукты, не дополнительные банковские лицензии.
const cardGuides = {
  'Виртуальная «Мир» ИК Банка': (
    caption: 'Условия',
    url: 'https://icbru.ru/service-fiz/carding/',
  ),
  'Виртуальная карта Уралпромбанка': (
    caption: 'Как оформить',
    url: 'https://www.uralprombank.ru/news/vash-put-v-uralprombank-onlain',
  ),
  'Цифровая карта Датабанка · нужна действующая карта': (
    caption: 'Как оформить',
    url: 'https://databank.ru/person/cards/cifrovaya-karta/',
  ),
  'Виртуальная карта «Центр-инвест» в приложении': (
    caption: 'Условия',
    url: 'https://www.centrinvest.ru/for-individuals/cards/debet-cards/pens',
  ),
  'Виртуальная карта Свой Банк': (
    caption: 'У партнёров',
    url: 'https://svoi.ru/cards/virtual-card/',
  ),
};

const virtualCards = <String, String>{
  'Виртуальная «Мир» ИК Банка': 'ИК Банк',
  'Виртуальная карта Уралпромбанка': 'Уралпромбанк',
  'Цифровая карта Датабанка · нужна действующая карта': 'Датабанк',
  'Виртуальная карта «Центр-инвест» в приложении': 'Центр-инвест',

  // Страницы эмитентов и каталог предложений приведены в README.
  'Виртуальная МТС Деньги': 'МТС Банк',
  'Виртуальная карта Свой Банк': 'Свой Банк',
  'Карта ЮMoney для онлайн-шопинга': 'ЮМани',
  'Цифровая карта Райффайзенбанка': 'Райффайзенбанк · нужна пластиковая карта',
  'АТБ карта Mir Digital': 'Азиатско-Тихоокеанский Банк',
  'Главная карта онлайн': 'Ренессанс Банк',
  'Cash Back Цифровая': 'Банк Санкт-Петербург',
  'Классическая виртуальная': 'СДМ-Банк',
  'Бэст кард Mir Digital': 'Интерпрогрессбанк',
  'Та самая карта Mir Digital': 'Банк Синара',
  'Банк в кармане Цифровая': 'Русский Стандарт',
  'Оптимум Mir Digital': 'Кубань Кредит',
  'Виртуальная карта Морского Банка': 'Морской Банк',
  'Виртуальная карта ЮМани': 'ЮМани',
  'Карта Пэй': 'Яндекс Банк',
  'Ozon Карта': 'Озон Банк',
  'WB Карта': 'Вайлдберриз Банк',
  'Цифровая СберКарта': 'Сбербанк',
  'Цифровая карта ВТБ': 'ВТБ',
  'Виртуальная Black': 'Т-Банк',
  'Цифровая Альфа-Карта': 'Альфа-Банк',
  'Виртуальная Платинум Т-Банка': 'Т-Банк',
};

/// Кошельки Telegram, через которые люди меняют монету на рубли.
/// Это не лицензии ЦБ и не банковские карты.
const telegramWallets = <String, String>{
  'Wallet в Telegram': 'P2P в Telegram, не карта банка',
  'Crypto Bot': 'Обмен в Telegram, не карта банка',
};

// Registry names are kept verbatim as data. Display/search removes inconsistent
// decorative quotes (including unmatched quotes in some official short names).
String _cleanBankLabel(String name) => name
    .replaceAll(RegExp(r'["«»„“”]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String shortBankName(String name) {
  if (walletOperators.containsKey(name)) return walletOperators[name]!;
  final clean = _cleanBankLabel(name);
  if (clean.length <= 28) return clean;
  final compact = clean
      .replaceFirst(RegExp(r'^(?:(?:ПАО|АО|ООО|АКБ|КБ|ОАО|ЗАО)\s+)+'), '')
      .replaceFirst(RegExp(r'\s+\(?(?:ПАО|АО|ООО|ОАО|ЗАО)\)?$'), '')
      .trim();
  return compact.isEmpty ? clean : compact;
}

Iterable<String> _uniqueBanks(List<String> banks) {
  final seen = <String>{};
  return banks.where((name) => seen.add(_normalize(name)));
}

// Only exact registry identities receive product links.
const _issuerNames = {
  'ИК Банк': 'АО "ИК Банк"',
  'Уралпромбанк': 'АО "УРАЛПРОМБАНК"',
  'Датабанк': 'АО "Датабанк"',
  'Центр-инвест': 'ПАО КБ "Центр-инвест"',

  'МТС Банк': 'ПАО "МТС-Банк"',
  'Свой Банк': 'АО "Свой Банк"',
  'ЮМани': 'ООО НКО "ЮМани"',
  'Райффайзенбанк · нужна пластиковая карта': 'АО "Райффайзенбанк"',
  'Азиатско-Тихоокеанский Банк': '"Азиатско-Тихоокеанский Банк" (АО)',
  'Ренессанс Банк': 'КБ "Ренессанс Кредит" (ООО)',
  'Банк Санкт-Петербург': 'ПАО "Банк "Санкт-Петербург"',
  'СДМ-Банк': '"СДМ-Банк" (ПАО)',
  'Интерпрогрессбанк': 'Банк ИПБ (АО)',
  'Банк Синара': 'АО Банк Синара',
  'Русский Стандарт': 'АО "Банк Русский Стандарт"',
  'Кубань Кредит': 'КБ "Кубань Кредит" ООО',
  'Морской Банк': 'МОРСКОЙ БАНК (АО)',
  'Яндекс Банк': 'АО "Яндекс Банк"',
  'Озон Банк': 'ООО "ОЗОН Банк"',
  'Вайлдберриз Банк': 'ООО "ВБ Банк"',
  'Сбербанк': 'ПАО Сбербанк',
  'ВТБ': 'Банк ВТБ (ПАО)',
  'Т-Банк': 'АО "ТБанк"',
  'Альфа-Банк': 'АО "АЛЬФА-БАНК"',
};
final _products = {
  for (final issuer in _issuerNames.entries)
    issuer.value: [
      for (final p in virtualCards.entries)
        if (p.value == issuer.key) p.key,
    ],
};

String _searchTerms(String name) {
  final products = _products[name];
  return _normalize(
    [
      name,
      if (products != null) ...[
        'виртуальная карта электронная карта цифровая карта',
        ...products,
        virtualCards[products.first]!,
      ],
      if (telegramWallets.containsKey(name))
        '${telegramWallets[name]} телеграм telegram кошелек',
      if (walletOperators.containsKey(name)) 'кошелек эдс',
      if (walletOperators[name] == 'ЮМани')
        'юмани юmoney yoomoney яндекс.деньги',
    ].join(' '),
  );
}

class _DirectoryIndex {
  _DirectoryIndex(List<String> banks) {
    for (final name in _uniqueBanks([
      ...banks,
      ...walletOperators.keys,
      ...telegramWallets.keys,
    ])) {
      labels[name] = _normalize(shortBankName(name));
      terms[name] = _searchTerms(name);
    }
    names = labels.keys.toList()
      ..sort((a, b) {
        final order = labels[a]!.compareTo(labels[b]!);
        return order == 0 ? a.compareTo(b) : order;
      });
  }
  final labels = <String, String>{};
  final terms = <String, String>{};
  late final List<String> names;
}

// Registry snapshots are replaced wholesale on refresh. Never retain a query
// or a mutable filtered result across sheets.
final _indices = Expando<_DirectoryIndex>();
List<String> directoryResults(String query, List<String> banks) {
  final index = _indices[banks] ??= _DirectoryIndex(banks);
  final q = _normalize(query);
  if (q.isEmpty) return index.names.toList();
  return [
    for (final name in index.names)
      if (index.labels[name] == q) name,
    for (final name in index.names)
      if (index.labels[name] != q && index.terms[name]!.contains(q)) name,
  ];
}

/// Переводы между людьми. В 2026 году ни один банк не заявляет лояльности
/// к P2P: всех обязывают 115-ФЗ, 161-ФЗ и 16-МР ЦБ. Отметка — только по
/// отзывам. Т-Банк с его картами, Сбер, ВТБ, Альфа и Озон не отмечаются:
/// их в 2026-м называют теми, кто блокирует и рассылает 161-ФЗ дальше.
bool p2pPersonFriendly(String name) {
  final n = _normalize(name).replaceAll(RegExp(r'[^a-zа-я0-9]'), '');
  const marks = <String>[
    'райффайзен',
    'мтсбанк',
    'мтсденьги',
    'walletвtelegram',
    'cryptobot',
  ];
  for (final mark in marks) {
    if (n.contains(mark)) return true;
  }
  return false;
}

/// Таблетка как у рейтинга АКРА: тихая, только у отмеченных.
class _P2PLoyalPill extends StatelessWidget {
  const _P2PLoyalPill();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: 'По отзывам реже блокирует переводы между людьми, не гарантия',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: theme.colorScheme.primary.withValues(alpha: .08),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: theme.colorScheme.primary.withValues(alpha: .25),
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            child: Text(
              'Реже блокируют',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
