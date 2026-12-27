import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import '../l10n/translations.dart';
import 'ton_wallet_screen.dart';
import '../services/ton_service.dart';
import '../services/ton_wallet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/wallet_api_service.dart';
import '../widgets/smooth_typing.dart';
import '../widgets/rename_item_dialog.dart';
import '../utils/design_tokens.dart';
import '../utils/italic_controller.dart';
import '../utils/snackbar.dart';
import '../widgets/bank_directory.dart';
import '../widgets/wallet_help.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../widgets/smooth_tooltip.dart' show BackButtonTooltip;

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletGarlandPainter extends CustomPainter {
  const _WalletGarlandPainter({required this.progress, required this.colors});

  final double progress;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(4, 4, size.width - 8, size.height - 8),
          const Radius.circular(Radii.lg),
        ),
      );

    for (final metric in path.computeMetrics()) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8
          ..color = colors.first.withValues(alpha: .13),
      );
      const bulbCount = 24;
      for (var i = 0; i < bulbCount; i++) {
        final base = i / bulbCount;
        final distance = metric.length * base;
        final tangent = metric.getTangentForOffset(distance);
        if (tangent == null) continue;
        final wave = (math.sin((progress - base * 2) * math.pi * 2) + 1) / 2;
        final color = Color.lerp(
          colors[i % colors.length],
          colors[(i + 1) % colors.length],
          wave * .65,
        )!;
        final bulb = Paint()
          ..color = color.withValues(alpha: .2 + wave * .39)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(tangent.position, 1.65 + wave * 1.15, bulb);
        canvas.drawCircle(
          tangent.position,
          3.4 + wave * 2.5,
          Paint()
            ..color = color.withValues(alpha: .09 * wave)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_WalletGarlandPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.colors.first != colors.first;
}

class _WalletScreenState extends State<WalletScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Timer? _timer;
  final _banks = BankDirectoryController();
  final _apiTon = TonCenter();
  final _vault = WalletVault();
  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  List<WalletActivity>? _activity;
  bool _historyFailed = false;
  int? _nextHistory;
  bool _loadingOlder = false;
  bool _olderFailed = false;
  int _historyEpoch = 0;
  Timer? _retryBalance;
  bool _pending = false;
  BigInt? _usdt;
  int? _rate;
  String? _owner, _balanceError;
  String? _title;
  int? _reserved;
  Future<void> _updateQuota() async {
    try {
      final count = await _vault.reportedCount();
      if (mounted && count > (_reserved ?? -1)) {
        setState(() => _reserved = count);
      }
    } on WalletError catch (e) {
      if (mounted && e.message == 'tonQuotaFull') {
        setState(() => _reserved = WalletQuota.limit);
      }
    } on PlatformException {
      // Ошибка чтения метки не должна закрывать ранее созданный кошелёк.
    }
  }

  Future<void> _rename() async {
    final address = _owner;
    if (address == null || _dialog) return;
    _dialog = true;
    try {
      final result = await showRenameItemDialog(
        context,
        value: _title ?? 'Баланс кошелька',
        title: Translations.t('tonRename', context),
        label: Translations.t('tonName', context),
        maxLength: 20,
        showCounter: false,
        waitForExit: true,
      );
      if (!mounted || result == null || result.isEmpty || address != _owner) {
        return;
      }
      await _vault.rename(address, result);
      if (mounted && address == _owner) setState(() => _title = result);
    } catch (_) {
      if (mounted) _toast(context, Translations.t('tonStorage', context));
    } finally {
      _dialog = false;
    }
  }

  bool _device = false;
  bool _dialog = false;
  int _revisionTon = 0;
  double _turns = 0;

  Future<void> _syncTon({bool retry = true}) async {
    if (!_android) return;
    _retryBalance?.cancel();
    final revision = ++_revisionTon;
    var readingNetwork = false;
    try {
      final wallet = await _vault.openOrCreate();
      final device = await _vault.isDevice();
      final pending = await _vault.pending() != null;
      if (!mounted || revision != _revisionTon) return;
      final address = wallet.address.address;
      final title = address == _owner ? _title : await _vault.name(address);
      if (!mounted || revision != _revisionTon) return;
      unawaited(_updateQuota());
      setState(() {
        if (_owner != address) {
          _title = title;
          _usdt = null;
          _rate = null;
          _balanceError = null;
          _activity = null;
          _historyFailed = false;
          _nextHistory = null;
          _loadingOlder = false;
          _olderFailed = false;
          _historyEpoch++;
        }
        _pending = pending;
        _owner = address;
        _device = device;
      });
      readingNetwork = true;
      final price = _apiTon.rubKopecks();
      final balance = _apiTon.usdt(address);
      unawaited(_loadActivity(address, revision));
      final amount = (await balance).balance;
      final rate = await price ?? _apiTon.recentRubKopecks;
      if (!mounted || revision != _revisionTon) return;
      setState(() {
        _usdt = amount;
        _rate = rate;
        _balanceError = null;
      });
      if (retry && rate == null && amount != BigInt.zero) {
        _retryBalance = Timer(const Duration(seconds: 8), () {
          if (mounted && revision == _revisionTon) {
            unawaited(_syncTon(retry: false));
          }
        });
      }
    } catch (e) {
      if (!mounted || revision != _revisionTon) return;
      setState(() {
        if (e is WalletError && e.message == 'tonQuotaFull') {
          _reserved = WalletQuota.limit;
        }
        if (!readingNetwork) {
          _title = null;
          _activity = null;
          _pending = false;
          _owner = null;
          _usdt = null;
        }
        _balanceError = e is WalletError
            ? e.message
            : readingNetwork
            ? 'tonNetwork'
            : 'tonStorage';
      });
      if (readingNetwork && retry) {
        _retryBalance = Timer(const Duration(seconds: 8), () {
          if (mounted && revision == _revisionTon) {
            unawaited(_syncTon(retry: false));
          }
        });
      }
    }
  }

  Future<void> _loadActivity(String address, int revision) async {
    try {
      final page = await _apiTon.activityPage(address);
      if (!mounted || revision != _revisionTon) return;
      setState(() {
        final old = _activity ?? const <WalletActivity>[];
        final ids = page.items.map((row) => row.id).toSet();
        final overlap = old.indexWhere((row) => ids.contains(row.id));
        final keep = page.next != null && overlap >= 0;
        _activity = [
          ...page.items,
          if (keep)
            ...old.skip(overlap).where((row) => !ids.contains(row.id)),
        ];
        _nextHistory = keep && _nextHistory != null
            ? math.max(page.next!, _nextHistory!)
            : page.next;
        _historyEpoch++;
        _loadingOlder = false;
        _olderFailed = false;
        _historyFailed = false;
      });
    } catch (_) {
      if (mounted && revision == _revisionTon) {
        setState(() => _historyFailed = true);
      }
    }
  }

  Future<void> _olderActivity() async {
    final address = _owner;
    final start = _nextHistory;
    if (_loadingOlder || start == null || address == null) return;
    final epoch = _historyEpoch;
    setState(() {
      _loadingOlder = true;
      _olderFailed = false;
    });
    try {
      final page = await _apiTon.activityPage(address, offset: start);
      if (!mounted || epoch != _historyEpoch || address != _owner) return;
      final rows = _activity ?? const <WalletActivity>[];
      final ids = rows.map((row) => row.id).toSet();
      setState(() {
        _activity = [...rows, ...page.items.where((row) => ids.add(row.id))];
        _nextHistory = page.next;
      });
    } catch (_) {
      if (mounted && epoch == _historyEpoch) setState(() => _olderFailed = true);
    } finally {
      if (mounted && epoch == _historyEpoch) setState(() => _loadingOlder = false);
    }
  }

  String _when(int stamp) {
    final time = DateTime.fromMillisecondsSinceEpoch(stamp * 1000);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.day)}.${two(time.month)}.${time.year} · ${two(time.hour)}:${two(time.minute)}';
  }

  Widget _recent(ThemeData theme) {
    final items = _activity;
    final count = (items?.length ?? 0) + (_pending ? 1 : 0);
    Widget row(int index) {
      if (_pending && index == 0) {
        return _WalletPress(
                onTap: () => _crypto(TonAction.settings),
                child: const ListTile(
                  leading: Icon(Icons.schedule_rounded),
                  title: TiltLabel(child: Text('Проверить отправку')),
                  subtitle: TiltLabel(child: Text('Ожидает проверки в сети')),
                ),
              );
      }
      final item = items![index - (_pending ? 1 : 0)];
      return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(
                        !item.success
                            ? Icons.error_outline_rounded
                            : !item.finalised
                            ? Icons.schedule_rounded
                            : item.incoming
                            ? Icons.south_west_rounded
                            : Icons.north_east_rounded,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              !item.success
                                  ? 'Не выполнено'
                                  : !item.finalised
                                  ? 'В обработке'
                                  : item.incoming
                                  ? 'Получено'
                                  : 'Отправлено',
                              style: theme.textTheme.titleSmall,
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _when(item.timestamp),
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                          "${!item.success || !item.finalised
                              ? ''
                              : item.incoming
                              ? '+'
                              : '−'}${item.amount} ${item.asset}",
                          textAlign: TextAlign.end,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color:
                                item.success && item.incoming && item.finalised
                                ? theme.colorScheme.primary
                                : null,
                          ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 480),
      curve: Curves.easeInOutSine,
      alignment: Alignment.topCenter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
            if (_historyFailed)
              const Text(
                'Не удалось обновить историю. Потяните вниз для повтора.',
              )
            else if (items == null && _owner != null)
              const Text('Загружаем операции…')
            else if (items != null && items.isEmpty && !_pending && _nextHistory == null)
              const Text('Переводов TON и USDT пока нет'),
          if (count > 0)
            WalletHistoryPager(
              key: ValueKey(_owner),
              count: count,
              row: row,
              more: _nextHistory == null ? null : _olderActivity,
            ),
          if (_nextHistory != null)
            Center(
              child: TextButton(
                onPressed: _loadingOlder ? null : _olderActivity,
                child: Text(_loadingOlder ? 'Загрузка…' :
                    _olderFailed ? 'Повторить загрузку' : 'Загрузить ещё'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _crypto(TonAction action) async {
    if (_dialog) return;
    _dialog = true;
    if (action == TonAction.settings) setState(() => _turns += .5);
    try {
      await showWalletCard(
        context,
        TonWalletScreen(
          action: action,
          usdt: true,
          initialOwner: _owner,
          initialUsdt: _balanceError == null ? _usdt : null,
          service: TonService(_vault, _apiTon),
        ),
        protected: true,
      );
    } finally {
      _dialog = false;
    }
    if (mounted) await _syncTon();
  }

  Widget _smoothValue(String value, TextStyle? style) => SizedBox(
    width: double.infinity,
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 540),
      switchInCurve: Curves.easeInOutSine,
      switchOutCurve: Curves.easeInOutSine,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (previous.isNotEmpty)
            KeyedSubtree(key: ObjectKey(previous.last), child: previous.last),
          ?current,
        ],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        key: ValueKey(value),
        child: TiltLabel(
          child: Text(
            value,
            maxLines: 1,
            style: style?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _balanceCard(ThemeData theme) {
    final amount = _usdt;
    final rate = _rate;
    final cents = amount == null
        ? null
        : amount == BigInt.zero
        ? BigInt.zero
        : rate == null
        ? null
        : (amount * BigInt.from(rate) + BigInt.from(500000)) ~/
              BigInt.from(1000000);
    final rub = cents != null && cents.isValidInt
        ? _formatRub(cents.toInt())
        : '— ₽';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _smoothValue(
                    _title ?? 'Баланс кошелька',
                    theme.textTheme.titleSmall,
                  ),
                  Text('USDT / ₽', style: theme.textTheme.labelSmall),
                ],
              ),
            ),
            PressScale(
              pressedScale: .70,
              softTilt: true,
              enableTilt: true,
              minTapProgress: .75,
              curve: Curves.easeInOutSine,
              releaseCurve: Curves.easeInOutSine,
              duration: const Duration(milliseconds: 320),
              releaseDuration: const Duration(milliseconds: 720),
              child: IconButton(
                onPressed: _owner == null ? null : _rename,
                icon: Icon(
                  Icons.drive_file_rename_outline_rounded,
                  semanticLabel: Translations.t('tonRename', context),
                ),
              ),
            ),
            PressScale(
              pressedScale: .70,
              softTilt: true,
              minTapProgress: .75,
              curve: Curves.easeInOutSine,
              releaseCurve: Curves.easeInOutSine,
              duration: const Duration(milliseconds: 320),
              releaseDuration: const Duration(milliseconds: 720),
              child: Semantics(
                label: Translations.t('tonTitle', context),
                child: IconButton(
                  onPressed: () => _crypto(TonAction.settings),
                  icon: AnimatedRotation(
                    turns: _turns,
                    duration: const Duration(milliseconds: 570),
                    curve: Curves.easeInOutSine,
                    child: const Icon(Icons.settings_rounded),
                  ),
                ),
              ),
            ),
          ],
        ),
        _smoothValue(
          amount == null ? '— USDT' : "${formatTon(amount, decimals: 6)} USDT",
          theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        _smoothValue(
          cents == null ? '— ₽' : '≈ $rub',
          theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: cents?.toDouble() ?? 0),
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 950,
          ),
          curve: Curves.easeInOutSine,
          builder: (_, value, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: (value / maxPayoutCents).clamp(0, 1),
                  minHeight: 6,
                  color: theme.colorScheme.primary,
                  backgroundColor: theme.colorScheme.onPrimaryContainer
                      .withValues(alpha: .12),
                ),
              ),
              const SizedBox(height: 5),
              DefaultTextStyle.merge(
                style: theme.textTheme.labelMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  fontWeight: FontWeight.w700,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 520),
                        switchInCurve: Curves.easeInOutSine,
                        switchOutCurve: Curves.easeInOutSine,
                        layoutBuilder: (now, old) => Stack(
                          alignment: Alignment.centerRight,
                          children: [
                            if (old.isNotEmpty)
                              KeyedSubtree(key: ObjectKey(old.last), child: old.last),
                            ?now,
                          ],
                        ),
                        child: FittedBox(
                          key: ValueKey(cents != null),
                          fit: BoxFit.scaleDown,
                          child: TiltLabel(
                            child: Text(cents == null ? '—' :
                                _formatRub(value.round()).replaceFirst(' ₽', '')),
                          ),
                        ),
                      ),
                    ),
                    const TiltLabel(child: Text(' / 50 000 ₽')),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AnimatedSize(
          duration: const Duration(milliseconds: 380),
          alignment: Alignment.topLeft,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 380),
            child: Text(
              key: ValueKey((_balanceError, _owner, _device)),
              Translations.t(
                _balanceError ??
                    (_owner == null
                        ? 'tonPreparing'
                        : _device
                        ? 'tonBackupNotice'
                        : 'tonLegacy'),
                context,
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: _balanceError == null && _device
                    ? theme.colorScheme.onPrimaryContainer.withValues(
                        alpha: .68,
                      )
                    : null,
              ),
            ),
          ),
        ),
        if (_balanceError != null)
          PressScale(
            child: TextButton(
              onPressed: _syncTon,
              child: TiltLabel(
                child: Text(Translations.t('tonRetry', context)),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _refreshAll() async {
    final banks = _banks.refresh(force: true);
    await Future.wait([
      _refreshServerWallet(),
      _syncTon(),
      Future<void>.delayed(const Duration(milliseconds: 600)),
    ]);
    final updated = await banks;
    if (mounted && !updated) {
      _toast(
        context,
        'Не удалось обновить реестр ЦБ. Сохранён прежний список.',
      );
    }
  }

  bool _sbpConfigured = false;
  bool _payoutConfigured = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _timer?.cancel();
    if (state != AppLifecycleState.resumed || (!_android && !_api.configured)) {
      return;
    }
    _refreshServerWallet();
    _timer = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _refreshServerWallet();
        if (_android && !_dialog && timer.tick.isEven) unawaited(_syncTon());
      }
    });
  }

  static const int maxPayoutCents = 5_000_000;
  final _api = WalletApiService.instance;
  int? _serverBalanceCents;
  int _maxBalanceCents = maxPayoutCents;
  int _maxTopUpCents = maxPayoutCents;
  int _minPayoutCents = 100;
  int _maxPayoutCents = maxPayoutCents;
  List<Map<String, Object?>> _serverTransactions = const [];
  bool _serverLoading = false;
  String? _serverError;
  late final AnimationController _garlandController;

  @override
  void initState() {
    super.initState();
    _banks.refresh();
    unawaited(_syncTon());
    _garlandController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 7800),
    )..repeat();
    WidgetsBinding.instance.addObserver(this);
    didChangeAppLifecycleState(
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _retryBalance?.cancel();
    _banks.dispose();
    _apiTon.close();
    _garlandController.dispose();
    super.dispose();
  }

  Future<void> _refreshServerWallet() async {
    if (!mounted || _serverLoading || !_api.configured) return;
    setState(() {
      _serverLoading = true;
      _serverError = null;
    });
    try {
      final wallet = await _api.getWallet();
      if (!mounted) return;
      setState(() {
        _sbpConfigured = wallet['sbpConfigured'] == true;
        _payoutConfigured = wallet['payoutConfigured'] == true;
        _serverBalanceCents = (wallet['balanceCents'] as num?)?.toInt();
        _maxBalanceCents =
            (wallet['maxBalanceCents'] as num?)?.toInt() ?? maxPayoutCents;
        _maxTopUpCents =
            (wallet['maxTopUpCents'] as num?)?.toInt() ?? maxPayoutCents;
        _minPayoutCents = (wallet['minPayoutCents'] as num?)?.toInt() ?? 100;
        _maxPayoutCents =
            (wallet['maxPayoutCents'] as num?)?.toInt() ?? maxPayoutCents;
        final transactions = wallet['transactions'];
        _serverTransactions = transactions is List
            ? transactions
                  .whereType<Map>()
                  .take(5)
                  .map(
                    (item) => item.map(
                      (key, value) =>
                          MapEntry(key.toString(), value as Object?),
                    ),
                  )
                  .toList()
            : const [];
        _serverLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _serverLoading = false;
        _serverError = 'Сервер кошелька недоступен';
      });
    }
  }

  String _formatRub(int cents) {
    final rubles = cents ~/ 100;
    final coins = (cents % 100).abs().toString().padLeft(2, '0');
    return '${rubles.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]} ')}${coins == '00' ? '' : ',$coins'} ₽';
  }

  String _formatCompactLimit(int cents) {
    final rubles = cents ~/ 100;
    if (rubles >= 1000 && rubles % 1000 == 0) {
      return '${rubles ~/ 1000}k ₽';
    }
    return _formatRub(cents);
  }

  int? _parseAmount(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final normalized = value.trim().replaceAll(',', '.');
    if (value.length > 10 ||
        !RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(normalized)) {
      return null;
    }
    final parts = normalized.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  }

  void _toast(BuildContext target, String text) {
    showBeautifulSnackBar(target, message: text);
  }

  Future<void> _topUp() async {
    if (!_sbpConfigured || _serverBalanceCents == null) {
      _toast(context, 'СБП ещё не подключён к серверу кошелька');
      return;
    }
    final paymentUrl = await _showAmountForUrl(title: 'Пополнить через СБП');
    if (paymentUrl == null || !mounted) return;
    var launched = false;
    try {
      launched = await launchUrl(
        paymentUrl,
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // The bank app may be unavailable on this device.
    }
    if (!mounted) return;
    if (launched) {
      _toast(
        context,
        'Платёж создан. Баланс обновится после подтверждения СБП',
      );
    } else {
      _toast(context, 'Не удалось открыть приложение банка');
    }
  }

  Future<Uri?> _showAmountForUrl({required String title}) async {
    final controller = ItalicController();
    final formKey = GlobalKey<FormState>();
    var submitting = false;
    Uri? result;
    await showWalletCard(
      context,
      Builder(
        builder: (sheetContext) => SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.only(
              left: Spacing.lg,
              right: Spacing.lg,
              top: Spacing.lg,
              bottom: Spacing.lg,
            ),
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  const SizedBox(height: Spacing.md),
                  SmoothTyping(
                    controller: controller,
                    initialOpacity: .16,
                    builder: (style) => TextFormField(
                      style: style,
                      magnifierConfiguration:
                          TextMagnifierConfiguration.disabled,
                      cursorOpacityAnimates: true,
                      contextMenuBuilder: walletMenu,
                      controller: controller,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      maxLength: 10,
                      maxLengthEnforcement: MaxLengthEnforcement.none,
                      decoration: walletDecoration(
                        sheetContext,
                        'Сумма, ₽',
                        Icons.payments_rounded,
                      ),
                      validator: (value) {
                        final amount = _parseAmount(value);
                        if (amount == null || amount <= 0) {
                          return 'Введите сумму';
                        }
                        final balance = _serverBalanceCents;
                        if (balance == null) return 'Баланс сервера недоступен';
                        if (amount > _maxTopUpCents) {
                          return 'Максимум ${_formatRub(_maxTopUpCents)}';
                        }
                        if (amount > _maxBalanceCents - balance) {
                          return 'Свободный лимит ${_formatRub(_maxBalanceCents - balance)}';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(height: Spacing.md),
                  PressScale(
                    child: FilledButton(
                      onPressed: () async {
                        if (submitting || !formKey.currentState!.validate()) {
                          return;
                        }
                        final cents = _parseAmount(controller.text);
                        if (cents == null) return;
                        submitting = true;
                        try {
                          result = await _api.topUp(amountCents: cents);
                        } catch (_) {
                          submitting = false;
                          if (!sheetContext.mounted) return;
                          _toast(sheetContext, 'Не удалось создать платёж СБП');
                          return;
                        }
                        if (!sheetContext.mounted) return;
                        Navigator.of(sheetContext).pop();
                      },
                      child: const TiltLabel(child: Text('Открыть СБП')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _withdraw() async {
    if (!_payoutConfigured || _serverBalanceCents == null) {
      _toast(context, 'Вывод средств пока не подключён');
      return;
    }
    await _showDestinationSheet(title: 'Вывести средства');
  }

  Future<void> _showDestinationSheet({required String title}) async {
    final amountController = ItalicController();
    final destinationController = ItalicController();
    final formKey = GlobalKey<FormState>();
    var submitting = false;
    await showWalletCard(
      context,
      Builder(
        builder: (sheetContext) => SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.only(
              left: Spacing.lg,
              right: Spacing.lg,
              top: Spacing.lg,
              bottom: Spacing.lg,
            ),
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  const SizedBox(height: Spacing.md),
                  SmoothTyping(
                    controller: destinationController,
                    initialOpacity: .16,
                    builder: (style) => TextFormField(
                      style: style,
                      magnifierConfiguration:
                          TextMagnifierConfiguration.disabled,
                      cursorOpacityAnimates: true,
                      contextMenuBuilder: walletMenu,
                      controller: destinationController,
                      autofocus: true,
                      textInputAction: TextInputAction.next,
                      maxLength: 12,
                      maxLengthEnforcement: MaxLengthEnforcement.none,
                      keyboardType: TextInputType.phone,
                      decoration: walletDecoration(
                        sheetContext,
                        'Телефон для СБП',
                        Icons.person_outline_rounded,
                      ),
                      validator: (value) =>
                          !RegExp(r'^(?:\+7|8)\d{10}$').hasMatch(value ?? '')
                          ? 'Введите номер в формате +7XXXXXXXXXX'
                          : null,
                    ),
                  ),
                  const SizedBox(height: Spacing.sm),
                  SmoothTyping(
                    controller: amountController,
                    initialOpacity: .16,
                    builder: (style) => TextFormField(
                      style: style,
                      magnifierConfiguration:
                          TextMagnifierConfiguration.disabled,
                      cursorOpacityAnimates: true,
                      contextMenuBuilder: walletMenu,
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      maxLength: 10,
                      maxLengthEnforcement: MaxLengthEnforcement.none,
                      decoration: walletDecoration(
                        sheetContext,
                        'Сумма, ₽',
                        Icons.payments_rounded,
                      ),
                      validator: (value) {
                        final amount = _parseAmount(value);
                        if (amount == null || amount < _minPayoutCents) {
                          return 'Минимум ${_formatRub(_minPayoutCents)}';
                        }
                        if (amount > _maxPayoutCents) {
                          return 'Максимум ${_formatRub(_maxPayoutCents)}';
                        }
                        final availableCents = _serverBalanceCents ?? 0;
                        if (amount > availableCents) {
                          return 'Недостаточно средств';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(height: Spacing.md),
                  PressScale(
                    child: FilledButton(
                      onPressed: () async {
                        if (submitting || !formKey.currentState!.validate()) {
                          return;
                        }
                        final cents = _parseAmount(amountController.text);
                        if (cents == null) return;
                        submitting = true;
                        try {
                          await _api.payout(
                            amountCents: cents,
                            destination: destinationController.text,
                          );
                          await _refreshServerWallet();
                        } catch (_) {
                          submitting = false;
                          if (!sheetContext.mounted) return;
                          _toast(sheetContext, 'Провайдер не подтвердил вывод');
                          return;
                        }
                        if (!sheetContext.mounted) return;
                        Navigator.of(sheetContext).pop();
                        if (!mounted) return;
                        _toast(
                          context,
                          'Заявка на вывод отправлена провайдеру',
                        );
                      },
                      child: const TiltLabel(child: Text('Вывести')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    amountController.dispose();
    destinationController.dispose();
  }

  Future<void> _checkSbp() async {
    if (!_api.configured) {
      _toast(context, 'СБП пока недоступна. Банк ещё не подключён к кошельку.');
      return;
    }
    if (_serverLoading) return;
    await _refreshServerWallet();
    if (!mounted) return;
    if (_serverError != null || !_sbpConfigured) {
      _toast(
        context,
        _serverError ?? 'Сервер пока не поддерживает пополнение по СБП',
      );
      return;
    }
    await _topUp();
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return Expanded(
      child: _WalletPress(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 82),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 24),
              const SizedBox(height: Spacing.xs),
              TiltLabel(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final balanceCents = _serverBalanceCents;
    final compactBalance = _formatCompactLimit(
      balanceCents ?? 0,
    ).replaceFirst(' ₽', '');
    final wine = Color.alphaBlend(
      const Color(0x317e0e22),
      theme.colorScheme.surface,
    );
    return Scaffold(
      backgroundColor: wine,
      appBar: AppBar(
        backgroundColor: wine,
        title: const Text('AGYЛЁК🦊'),
        leading: const BackButtonTooltip(),
        centerTitle: true,
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            Spacing.lg,
            Spacing.sm,
            Spacing.lg,
            32,
          ),
          children: [
            if (!_android) ...[
              Card(
                margin: EdgeInsets.zero,
                color: theme.colorScheme.tertiaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(Spacing.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                      const SizedBox(width: Spacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Серверная часть приложения',
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: theme.colorScheme.onTertiaryContainer,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: Spacing.xxs),
                            Text(
                              'Agysha бесплатна и FOSS как приложение. Рублёвые '
                              'операции требуют отдельного лицензированного '
                              'провайдера и договора. Ключи не входят в APK.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onTertiaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Spacing.md),
            ],
            PressScale(
              key: const ValueKey('wallet_metal_card'),
              artworkPerspective: true,
              pressedScale: .956,
              maxTiltAngle: .155,
              duration: const Duration(milliseconds: 310),
              releaseDuration: const Duration(milliseconds: 650),
              curve: Curves.easeInOutSine,
              releaseCurve: Curves.easeInOutSine,
              scrollAxis: Axis.vertical,
              deferToChildPress: true,
              smoothPressOverlay: true,
              reflection: (strength, point) => Padding(
                padding: const EdgeInsets.all(8),
                child: TweenAnimationBuilder<Offset>(
                  tween: Tween<Offset>(begin: Offset.zero, end: point * strength),
                  duration: const Duration(milliseconds: 540),
                  curve: Curves.easeOutSine,
                  builder: (_, light, child) => CustomPaint(
                    painter: _CardLight(strength, light),
                    child: child,
                  ),
                  child: Center(
                    child: ExcludeSemantics(
                      child: Transform.rotate(
                        angle: -.22,
                        child: Icon(
                          Icons.credit_card_rounded,
                          size: 108,
                          color: theme.colorScheme.onPrimaryContainer.withValues(alpha: .065),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedBuilder(
                    animation: _garlandController,
                    builder: (context, child) => CustomPaint(
                      painter: _WalletGarlandPainter(
                        progress: _garlandController.value,
                        colors: [
                          theme.colorScheme.primary,
                          theme.colorScheme.tertiary,
                          theme.colorScheme.secondary,
                        ],
                      ),
                      child: child,
                    ),
                    child: RepaintBoundary(
                      child: Container(
                        margin: const EdgeInsets.all(8),
                        padding: const EdgeInsets.fromLTRB(
                          Spacing.lg,
                          Spacing.lg,
                          Spacing.lg,
                          Spacing.md,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color.lerp(theme.colorScheme.primaryContainer, const Color(0xffadb7c9), .22)!,
                              theme.colorScheme.primaryContainer,
                              Color.lerp(theme.colorScheme.secondaryContainer, Colors.white, .105)!,
                              theme.colorScheme.secondaryContainer,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(Radii.lg),
                          boxShadow: [
                            BoxShadow(
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.16,
                              ),
                              blurRadius: 24,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_android) _balanceCard(theme),
                            if (!_android || _api.configured) ...[
                              if (_android) const Divider(height: 24),
                              Text(
                                _android ? 'Счёт СБП' : 'Баланс кошелька',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                              const SizedBox(height: Spacing.xs),
                              TweenAnimationBuilder<double>(
                                tween: Tween<double>(
                                  begin: 0,
                                  end: balanceCents?.toDouble() ?? 0,
                                ),
                                duration: const Duration(milliseconds: 650),
                                curve: Curves.easeOutCubic,
                                builder: (context, animatedCents, _) => Text(
                                  balanceCents == null
                                      ? '—'
                                      : _formatRub(animatedCents.round()),
                                  style: theme.textTheme.headlineMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.8,
                                        color: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                      ),
                                ),
                              ),
                              const SizedBox(height: Spacing.sm),
                              Row(
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        Radii.pill,
                                      ),
                                      child: TweenAnimationBuilder<double>(
                                        tween: Tween<double>(
                                          begin: 0,
                                          end:
                                              (balanceCents ?? 0) /
                                              _maxBalanceCents,
                                        ),
                                        duration: const Duration(
                                          milliseconds: 680,
                                        ),
                                        curve: Curves.easeOutCubic,
                                        builder: (context, value, _) =>
                                            LinearProgressIndicator(
                                              value: value.clamp(0.0, 1.0),
                                              minHeight: 6,
                                              backgroundColor: theme
                                                  .colorScheme
                                                  .onPrimaryContainer
                                                  .withValues(alpha: 0.12),
                                            ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: Spacing.sm),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 320),
                                    child: Text(
                                      '$compactBalance/${_formatCompactLimit(_maxBalanceCents)}',
                                      key: ValueKey((
                                        balanceCents,
                                        _maxBalanceCents,
                                      )),
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onPrimaryContainer,
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: Spacing.xs),
                              Text(
                                _api.configured
                                    ? (_serverLoading && balanceCents == null
                                          ? 'Синхронизация с сервером…'
                                          : (_serverError ??
                                                'Лимит вывода ${_formatRub(_maxPayoutCents)}'))
                                    : 'СБП не подключён · рублёвые операции недоступны',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onPrimaryContainer
                                      .withValues(alpha: 0.72),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Spacing.md),
            Stack(
              children: [
                const Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(child: _WalletSnow()),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _actionButton(
                          icon: Icons.add_rounded,
                          label: 'Пополнить',
                          onTap: !_android
                              ? _topUp
                              : () => _crypto(TonAction.receive),
                        ),
                        const SizedBox(width: Spacing.sm),
                        _actionButton(
                          icon: Icons.help_outline_rounded,
                          label: 'Как снять 115 и 161?',
                          onTap: () =>
                              showWalletCard(context, const WalletHelp()),
                        ),
                        const SizedBox(width: Spacing.sm),
                        _actionButton(
                          icon: Icons.outbox_rounded,
                          label: 'Вывести',
                          onTap: !_android
                              ? _withdraw
                              : () => _crypto(TonAction.send),
                        ),
                      ],
                    ),
                    const SizedBox(height: Spacing.lg),
                    if (_android && _payoutConfigured)
                      _WalletPress(
                        onTap: _withdraw,
                        child: const Padding(
                          padding: EdgeInsets.all(14),
                          child: TiltLabel(child: Text('Вывести ₽ через СБП')),
                        ),
                      ),
                    _WalletPress(
                      onTap: _checkSbp,
                      slow: true,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 76),
                        padding: const EdgeInsets.symmetric(
                          horizontal: Spacing.md,
                          vertical: Spacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(Radii.lg),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.qr_code_rounded,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: Spacing.md),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TiltLabel(
                                    child: Text(
                                      _sbpConfigured
                                          ? 'Пополнить через СБП'
                                          : 'Подключить СБП',
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSecondaryContainer,
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                  TiltLabel(
                                    child: Text(
                                      _sbpConfigured
                                          ? 'Оплата в приложении банка'
                                          : _api.configured
                                          ? 'Проверить доступность'
                                          : 'Банк пока не подключён',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSecondaryContainer,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward_rounded,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: Spacing.lg),
                    Text(
                      'История операций',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: Spacing.sm),
                    if (_android) _recent(theme),
                    if (!_android || _api.configured)
                      AnimatedSize(
                        alignment: Alignment.topCenter,
                        duration: const Duration(milliseconds: 450),
                        curve: Curves.easeInOutSine,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 400),
                          child: Column(
                            key: ValueKey(_serverTransactions.toString()),
                            children: [
                              if (_serverTransactions.isEmpty)
                                Card(
                                  margin: EdgeInsets.zero,
                                  child: const ListTile(
                                    leading: Icon(Icons.receipt_long_rounded),
                                    title: Text('Пока нет операций'),
                                    subtitle: Text(
                                      'Подтверждённые операции появятся здесь',
                                    ),
                                  ),
                                )
                              else
                                ..._serverTransactions.map((transaction) {
                                  final amount =
                                      (transaction['amountCents'] as num?)
                                          ?.toInt() ??
                                      0;
                                  final incoming = amount >= 0;
                                  final type =
                                      transaction['type']?.toString() ??
                                      'operation';
                                  final title = switch (type) {
                                    'topup' => 'Пополнение СБП',
                                    'bot_topup' => 'Зачисление от бота',
                                    'payout' => 'Вывод',
                                    _ => 'Операция',
                                  };
                                  return Card(
                                    margin: const EdgeInsets.only(
                                      bottom: Spacing.sm,
                                    ),
                                    child: ListTile(
                                      leading: CircleAvatar(
                                        child: Icon(
                                          incoming
                                              ? Icons.south_west_rounded
                                              : Icons.north_east_rounded,
                                        ),
                                      ),
                                      title: Text(title),
                                      subtitle: Text(
                                        transaction['recipient']?.toString() ??
                                            transaction['status']?.toString() ??
                                            '',
                                      ),
                                      trailing: Text(
                                        '${incoming ? '+' : '−'}${_formatRub(amount.abs())}',
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              color: incoming
                                                  ? theme.colorScheme.primary
                                                  : theme.colorScheme.onSurface,
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                    ),
                                  );
                                }),
                              const SizedBox(height: Spacing.lg),
                            ],
                          ),
                        ),
                      ),
                    BankDirectorySection(controller: _banks),
                    const SizedBox(height: Spacing.lg),
                    Text(
                      'Powered by MetaMask🫶',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (_android) ...[
                      const SizedBox(height: 2),
                      TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: 0,
                          end: (_reserved ?? 0).toDouble(),
                        ),
                        duration: Duration(
                          milliseconds: MediaQuery.disableAnimationsOf(context)
                              ? 0
                              : 980,
                        ),
                        curve: Curves.easeInOutSine,
                        builder: (_, value, _) => FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Максимальное количество кошельков — ${_reserved == null ? "—" : value.round()}/1000🚧',
                            maxLines: 1,
                            style: theme.textTheme.labelSmall?.copyWith(
                              height: 1.15,
                              color: theme.colorScheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '(<15 000 ₽, <10 отправителей, перерыв 2 часа, без дробления, P2P до 01.07.2027)',
                        maxLines: 1,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: .70,
                          ),
                        ),
                      ),
                    ),

                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared text-stable tactile feedback for the wallet's action surfaces.
class _WalletPress extends StatelessWidget {
  const _WalletPress({
    required this.onTap,
    required this.child,
    this.slow = false,
  });

  final bool slow;

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: PressScale(
        pressedScale: .90,
        duration: Duration(milliseconds: slow ? 520 : 430),
        releaseDuration: Duration(milliseconds: slow ? 760 : 680),
        curve: Curves.easeInOutSine,
        releaseCurve: Curves.easeInOutSine,
        enableTilt: true,
        softTilt: true,
        maxTiltAngle: 0.16,
        scrollAxis: Axis.vertical,
        repeatGuard: Duration.zero,
        minTapProgress: .22,
        child: child,
      ),
    ),
  );
}

class _WalletSnow extends StatefulWidget {
  const _WalletSnow();
  @override
  State<_WalletSnow> createState() => _WalletSnowState();
}

class _WalletSnowState extends State<_WalletSnow>
    with SingleTickerProviderStateMixin {
  late final _cycle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _cycle.stop();
    } else if (!_cycle.isAnimating) {
      _cycle.repeat();
    }
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Snowfall(
      _cycle,
      Theme.of(context).brightness == Brightness.dark
          ? Colors.white
          : const Color(0xff468bc8),
    ),
  );
}

class _Snowfall extends CustomPainter {
  _Snowfall(this.clock, this.color) : super(repaint: clock);
  final Animation<double> clock;
  final Color color;
  static final _flake = Path()
    ..moveTo(-3, 0)
    ..lineTo(3, 0)
    ..moveTo(-1.5, -2.6)
    ..lineTo(1.5, 2.6)
    ..moveTo(-1.5, 2.6)
    ..lineTo(1.5, -2.6);
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // One whole wrap with zero velocity at each end and a quiet hold.
    final u = ((clock.value - .10) / .80).clamp(0.0, 1.0);
    final phase = u - math.sin(2 * math.pi * u) / (2 * math.pi);
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.1;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var i = 0; i < 64; i++) {
      final wave = phase * 2 * math.pi;
      final drift = (i * .754877666) % 1;
      final fall = phase + .11 * (math.sin(wave + i) - math.sin(i.toDouble()));
      final y = (i * .618034 + fall * (i % 5 == 0 ? 2 : 1)) % 1;
      final edge = (math.min(y, 1 - y) * 18).clamp(0.0, 1.0);
      ink.color = color.withValues(alpha: edge * (.17 + .045 * (i % 4)));
      final x =
          ((i * .754878 + .03) % 1) * size.width +
          (5 + drift * 13) * math.sin(wave * (1 + i % 3) + i);
      canvas.save();
      canvas.translate(x, y * size.height);
      canvas.rotate(i + wave * (i.isEven ? 1 : -1));
      canvas.scale(.47 + .13 * (i % 4));
      canvas.drawPath(_flake, ink);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Snowfall old) => color != old.color || clock != old.clock;
}

class _CardLight extends CustomPainter {
  const _CardLight(this.strength, this.point);
  final double strength;
  final Offset point;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(
      bounds.deflate(.8), const Radius.circular(Radii.lg),
    );
    final axis = point.dx * .44 + point.dy * .29;
    final band = LinearGradient(
      begin: Alignment(-1.6 + axis, -1),
      end: Alignment(1.6 + axis, 1),
      colors: [
        Colors.transparent,
        Colors.white.withValues(alpha: .035 + strength * .045),
        Colors.transparent,
        Colors.white.withValues(alpha: .035 + strength * .08),
        Colors.transparent,
      ],
      stops: const [0, .28, .45, .58, .86],
    );
    canvas.drawRRect(shape, Paint()..shader = band.createShader(bounds));
    final rim = SweepGradient(
      transform: GradientRotation(axis * .64),
      colors: [
        const Color(0x3078869b),
        Colors.white.withValues(alpha: .55 + .4 * strength),
        const Color(0x287a8298),
        const Color(0x3078869b),
        Colors.white.withValues(alpha: .5 + .45 * strength),
        const Color(0x287a8298),
        const Color(0x3078869b),
      ],
      stops: const [0, .10, .22, .45, .60, .74, 1],
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = rim.createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_CardLight old) =>
      old.strength != strength || old.point != point;
}

/// The horizontal gesture does not compete with pull-to-refresh.
class WalletHistoryPager extends StatefulWidget {
  const WalletHistoryPager({
    super.key,
    required this.count,
    required this.row,
    this.more,
  });

  final int count;
  final Widget Function(int index) row;
  final VoidCallback? more;

  @override
  State<WalletHistoryPager> createState() => _WalletHistoryPagerState();
}

class _WalletHistoryPagerState extends State<WalletHistoryPager> {
  final _pages = PageController(keepPage: false);

  @override
  void didUpdateWidget(covariant WalletHistoryPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.count <= 5 || oldWidget.count <= 5) _index = 0;
  }
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.count;
    if (count <= 5) {
      return Column(children: List.generate(count, widget.row));
    }
    final pageCount = (count + 4) ~/ 5;
    final height = 50 + MediaQuery.textScalerOf(context).scale(44);
    return Column(
      children: [
        SizedBox(
          height: 5 * height,
          child: PageView.builder(
            controller: _pages,
            itemCount: pageCount,
            onPageChanged: (page) {
              setState(() => _index = page);
              if (page >= pageCount - 2 && page > 0) widget.more?.call();
            },
            itemBuilder: (_, page) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = page * 5; i < math.min(page * 5 + 5, count); i++)
                  SizedBox(height: height, child: widget.row(i)),
              ],
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: Text(
            '${math.min(_index + 1, pageCount)} / $pageCount',
            key: ValueKey((_index, pageCount)),
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      ],
    );
  }
}
