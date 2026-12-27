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
import '../utils/app_sheet_style.dart';
import '../utils/context_menu.dart';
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
      const bulbCount = 18;
      for (var i = 0; i < bulbCount; i++) {
        final base = i / (bulbCount - 1);
        final distance = metric.length * base;
        final tangent = metric.getTangentForOffset(distance);
        if (tangent == null) continue;
        final wave = (math.sin((progress * math.pi * 2) + i * 1.7) + 1) / 2;
        final color = colors[i % colors.length];
        final bulb = Paint()
          ..color = color.withValues(alpha: 0.42 + wave * 0.58)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(tangent.position, 2.4 + wave * 1.4, bulb);
        canvas.drawCircle(
          tangent.position,
          5.5 + wave * 2,
          Paint()
            ..color = color.withValues(alpha: 0.10 * wave)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_WalletGarlandPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _WalletScreenState extends State<WalletScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Timer? _timer;
  final _banks = BankDirectoryController();
  final _apiTon = TonCenter();
  final _vault = WalletVault();
  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  late String _asset = _android ? 'TON' : '₽';
  String? _ton, _usdt;
  int _revisionTon = 0;
  bool _offline = false;
  bool _provisioned = false;
  bool _device = false;
  double _turns = 0;

  Future<void> _syncTon() async {
    if (!_android) return;
    final revision = ++_revisionTon;
    try {
      final wallet = await _vault.openOrCreate();
      final device = await _vault.isDevice();
      if (!mounted || revision != _revisionTon) return;
      setState(() {
        _device = device;
        _provisioned = true;
        _offline = false;
        _ton = null;
        _usdt = null;
      });
      final address = wallet.address.address;
      final ton = await _apiTon.account(address);
      if (!mounted || revision != _revisionTon) return;
      setState(() => _ton = formatTon(ton.balance));
      final usdt = await _apiTon.usdt(address);
      if (mounted && revision == _revisionTon) {
        setState(() => _usdt = formatTon(usdt.balance, decimals: 6));
      }
    } catch (_) {
      if (mounted && revision == _revisionTon) setState(() => _offline = true);
    }
  }

  Future<void> _crypto(TonAction action) async {
    if (action == TonAction.settings) setState(() => _turns += .5);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TonWalletScreen(action: action, usdt: _asset == 'USDT'),
      ),
    );
    if (mounted) await _syncTon();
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
    if (state != AppLifecycleState.resumed || !_api.configured) return;
    _refreshServerWallet();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _refreshServerWallet();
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
      duration: const Duration(seconds: 3),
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
    final parsed = double.tryParse(normalized);
    if (parsed == null || !parsed.isFinite) return null;
    return (parsed * 100).round();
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: appSheetStyle(),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          left: Spacing.lg,
          right: Spacing.lg,
          top: Spacing.lg,
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom + Spacing.lg,
        ),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(sheetContext).textTheme.titleLarge),
              const SizedBox(height: Spacing.md),
              TextFormField(
                contextMenuBuilder: minimalContextMenuBuilder,
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                maxLength: 10,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Сумма, ₽',
                  prefixIcon: Icon(Icons.payments_rounded),
                  counterText: '',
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
              const SizedBox(height: Spacing.md),
              FilledButton(
                onPressed: () async {
                  if (submitting || !formKey.currentState!.validate()) return;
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
                child: const Text('Открыть СБП'),
              ),
            ],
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: appSheetStyle(),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          left: Spacing.lg,
          right: Spacing.lg,
          top: Spacing.lg,
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom + Spacing.lg,
        ),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(sheetContext).textTheme.titleLarge),
              const SizedBox(height: Spacing.md),
              TextFormField(
                contextMenuBuilder: minimalContextMenuBuilder,
                controller: destinationController,
                autofocus: true,
                textInputAction: TextInputAction.next,
                maxLength: 12,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
                ],
                decoration: InputDecoration(
                  labelText: 'Телефон для СБП',
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                  counterText: '',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Укажите получателя'
                    : null,
              ),
              const SizedBox(height: Spacing.sm),
              TextFormField(
                contextMenuBuilder: minimalContextMenuBuilder,
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                maxLength: 10,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Сумма, ₽',
                  prefixIcon: Icon(Icons.payments_rounded),
                  counterText: '',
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
              const SizedBox(height: Spacing.md),
              FilledButton(
                onPressed: () async {
                  if (submitting || !formKey.currentState!.validate()) return;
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
                  _toast(context, 'Заявка на вывод отправлена провайдеру');
                },
                child: const Text('Вывести'),
              ),
            ],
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

  Widget _assetRow(String asset, String value, {bool secondary = false}) {
    final theme = Theme.of(context);
    final selected = _asset == asset;
    return Semantics(
      selected: selected,
      child: _WalletPress(
        onTap: () => setState(() => _asset = asset),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeInOutSine,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface.withValues(
              alpha: selected ? .18 : .05,
            ),
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(
              color: theme.colorScheme.onPrimaryContainer.withValues(
                alpha: selected ? .34 : .10,
              ),
            ),
          ),
          child: Row(
            children: [
              TiltLabel(
                child: Text(
                  asset,
                  style: theme.textTheme.labelLarge,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  switchInCurve: Curves.easeInOutSine,
                  switchOutCurve: Curves.easeInOutSine,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.centerRight,
                    children: [...previous, ?current],
                  ),
                  child: TiltLabel(
                    key: ValueKey(value),
                    child: Text(
                      value,
                      style: secondary
                          ? theme.textTheme.titleSmall
                          : theme.textTheme.titleMedium,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: const Duration(milliseconds: 360),
                child: const Icon(Icons.check_rounded, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _operationOverview(
    String title,
    String detail,
    VoidCallback onContinue,
  ) async {
    var confirmed = false;
    await showWalletCard(
      context,
      Builder(
        builder: (dialogContext) => ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(title, style: Theme.of(dialogContext).textTheme.titleLarge),
            const SizedBox(height: Spacing.md),
            Text(detail),
            const SizedBox(height: Spacing.md),
            const Text('Здесь операция ещё не выполняется.'),
            const SizedBox(height: Spacing.md),
            _WalletPress(
              onTap: () {
                if (confirmed) return;
                confirmed = true;
                Navigator.of(dialogContext).pop();
              },
              slow: true,
              child: Container(
                alignment: Alignment.center,
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(
                  color: Theme.of(dialogContext).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(Radii.lg),
                ),
                child: const TiltLabel(child: Text('Продолжить')),
              ),
            ),
          ],
        ),
      ),
      maxHeight: 260,
    );
    if (confirmed && mounted) onContinue();
  }

  Widget _cryptoOverview() {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: Text('TON Mainnet • V4R2')),
            Semantics(
              label: Translations.t('tonTitle', context),
              child: _WalletPress(
                slow: true,
                onTap: () => _operationOverview(
                  'Настройки кошелька',
                  'Управление существующим криптокошельком • TON Mainnet.',
                  () => _crypto(TonAction.settings),
                ),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: AnimatedRotation(
                    turns: _turns,
                    duration: const Duration(milliseconds: 540),
                    curve: Curves.easeInOutCubic,
                    child: const Icon(Icons.settings_rounded),
                  ),
                ),
              ),
            ),
          ],
        ),
        _assetRow('USDT', _usdt ?? '—'),
        const SizedBox(height: Spacing.xs),
        _assetRow('TON', _ton ?? '—', secondary: true),
        const SizedBox(height: Spacing.xs),
        Text(
          _offline
              ? Translations.t('tonFailure', context)
              : Translations.t(
                  _provisioned
                      ? (_device ? 'tonBackupNotice' : 'tonLegacy')
                      : 'tonPreparing',
                  context,
                ),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final balanceCents = _serverBalanceCents;
    final compactBalance = _formatCompactLimit(
      balanceCents ?? 0,
    ).replaceFirst(' ₽', '');
    return Scaffold(
      appBar: AppBar(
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
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.xl),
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
                                theme.colorScheme.primaryContainer,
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
                              Text(
                                'Баланс кошелька',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                              const SizedBox(height: Spacing.xs),
                              if (!_android)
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
                              if (_android) ...[
                                _assetRow('₽', balanceCents == null
                                    ? '—'
                                    : _formatRub(balanceCents)),
                                const SizedBox(height: Spacing.md),
                                _cryptoOverview(),
                                const SizedBox(height: Spacing.sm),
                                Text('Для операций выбрано: $_asset'),
                              ],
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
                          onTap: () => _operationOverview(
                            'Пополнить кошелёк',
                            _asset == '₽' ? 'Рубли • СБП' : '$_asset • TON Mainnet',
                            _asset == '₽'
                                ? _topUp
                                : () => _crypto(TonAction.receive),
                          ),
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
                          onTap: () => _operationOverview(
                            'Вывести средства',
                            _asset == '₽' ? 'Рубли • СБП' : '$_asset • TON Mainnet',
                            _asset == '₽'
                                ? _withdraw
                                : () => _crypto(TonAction.send),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Spacing.lg),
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
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 420),
                      switchInCurve: Curves.easeInOutSine,
                      switchOutCurve: Curves.easeInOutSine,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      child: Text(
                        _asset == '₽' ? 'История' : 'История • ₽',
                        key: ValueKey(_asset == '₽'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: Spacing.sm),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 460),
                      curve: Curves.easeInOutSine,
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 420),
                        switchInCurve: Curves.easeInOutSine,
                        switchOutCurve: Curves.easeInOutSine,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topCenter,
                          children: [...previous, ?current],
                        ),
                        child: Column(
                          key: ValueKey(
                            Object.hashAll(
                              _serverTransactions.map(
                                (row) => Object.hash(
                                  row['type'],
                                  row['amountCents'],
                                  row['recipient'],
                                  row['status'],
                                ),
                              ),
                            ),
                          ),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                                    (transaction['amountCents'] as num?)?.toInt() ?? 0;
                                final incoming = amount >= 0;
                                final type =
                                    transaction['type']?.toString() ?? 'operation';
                                final title = switch (type) {
                                  'topup' => 'Пополнение СБП',
                                  'bot_topup' => 'Зачисление от бота',
                                  'payout' => 'Вывод',
                                  _ => 'Операция',
                                };
                                return Card(
                                  margin: const EdgeInsets.only(bottom: Spacing.sm),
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
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        color: incoming
                                            ? theme.colorScheme.primary
                                            : theme.colorScheme.onSurface,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                );
                              }),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: Spacing.lg),
                    BankDirectorySection(controller: _banks),
                    const SizedBox(height: Spacing.lg),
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
