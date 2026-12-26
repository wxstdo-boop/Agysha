import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/wallet_api_service.dart';
import '../utils/app_sheet_style.dart';
import '../utils/context_menu.dart';
import '../utils/design_tokens.dart';
import '../utils/italic_controller.dart';
import '../utils/snackbar.dart';
import '../widgets/bank_directory.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../widgets/smooth_tooltip.dart' show BackButtonTooltip;

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletGarlandPainter extends CustomPainter {
  const _WalletGarlandPainter({
    required this.progress,
    required this.colors,
  });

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
    with SingleTickerProviderStateMixin {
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
    _garlandController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
    if (_api.configured) _refreshServerWallet();
  }

  @override
  void dispose() {
    _garlandController.dispose();
    super.dispose();
  }

  Future<void> _refreshServerWallet() async {
    if (!mounted) return;
    setState(() {
      _serverLoading = true;
      _serverError = null;
    });
    try {
      final wallet = await _api.getWallet();
      if (!mounted) return;
      setState(() {
        _serverBalanceCents = (wallet['balanceCents'] as num?)?.toInt();
        _maxBalanceCents =
            (wallet['maxBalanceCents'] as num?)?.toInt() ?? maxPayoutCents;
        _maxTopUpCents =
            (wallet['maxTopUpCents'] as num?)?.toInt() ?? maxPayoutCents;
        _minPayoutCents =
            (wallet['minPayoutCents'] as num?)?.toInt() ?? 100;
        _maxPayoutCents =
            (wallet['maxPayoutCents'] as num?)?.toInt() ?? maxPayoutCents;
        final transactions = wallet['transactions'];
        _serverTransactions = transactions is List
            ? transactions.whereType<Map>().map(
                (item) => item.map(
                  (key, value) => MapEntry(key.toString(), value as Object?),
                ),
              ).toList()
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
    return '${rubles.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]} ')} ₽${coins == '00' ? '' : '.$coins'}';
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
    if (parsed == null) return null;
    return (parsed * 100).round();
  }

  void _toast(BuildContext target, String text) {
    showBeautifulSnackBar(target, message: text);
  }

  Future<void> _topUp() async {
    if (!_api.configured || _serverBalanceCents == null) {
      _toast(context, 'СБП ещё не подключён к серверу кошелька');
      return;
    }
    final paymentUrl = await _showAmountForUrl(title: 'Пополнить через СБП');
    if (paymentUrl == null || !mounted) return;
    final launched = await launchUrl(
      paymentUrl,
      mode: LaunchMode.externalApplication,
    );
    if (!mounted) return;
    if (launched) {
      _toast(context, 'Платёж создан. Баланс обновится после подтверждения СБП');
    } else {
      _toast(context, 'Не удалось открыть приложение банка');
    }
  }

  Future<Uri?> _showAmountForUrl({required String title}) async {
    final controller = ItalicController();
    final formKey = GlobalKey<FormState>();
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
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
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
                  if (!formKey.currentState!.validate()) return;
                  final cents = _parseAmount(controller.text);
                  if (cents == null) return;
                  try {
                    result = await _api.topUp(amountCents: cents);
                  } catch (_) {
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
    if (!_api.configured || _serverBalanceCents == null) {
      _toast(context, 'СБП ещё не подключён к серверу кошелька');
      return;
    }
    await _showDestinationSheet(
      title: 'Вывести средства',
    );
  }

  Future<void> _showDestinationSheet({
    required String title,
  }) async {
    final amountController = ItalicController();
    final destinationController = ItalicController();
    final formKey = GlobalKey<FormState>();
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
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
                  if (!formKey.currentState!.validate()) return;
                  final cents = _parseAmount(amountController.text);
                  if (cents == null) return;
                  try {
                    await _api.payout(
                      amountCents: cents,
                      destination: destinationController.text,
                    );
                    await _refreshServerWallet();
                  } catch (_) {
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

  Future<void> _showProviderSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: appSheetStyle(),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.lg,
              Spacing.lg,
              Spacing.lg,
              Spacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Подключить СБП',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: Spacing.xs),
                Text(
                  'Для денежных операций требуется отдельное подключение '
                  'к лицензированному провайдеру. Ссылка ниже открывает '
                  'справочную информацию, а не подключает кошелёк.',
                  style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: Spacing.md),
                _WalletPress(
                  onTap: () async {
                    var launched = false;
                    try {
                      launched = await launchUrl(
                        Uri.parse('https://sbp.nspk.ru/'),
                        mode: LaunchMode.externalApplication,
                      );
                    } catch (_) {
                      // Missing browser or platform failure: retain the sheet.
                    }
                    if (!launched && sheetContext.mounted) {
                      _toast(sheetContext, 'Не удалось открыть сайт СБП');
                    }
                  },
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 76),
                    padding: const EdgeInsets.all(Spacing.md),
                    decoration: BoxDecoration(
                      color: Theme.of(sheetContext)
                          .colorScheme
                          .surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(Radii.xl),
                    ),
                    child: const Row(
                      children: [
                        CircleAvatar(child: Icon(Icons.account_balance_rounded)),
                        SizedBox(width: Spacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TiltLabel(child: Text('О СБП')),
                              TiltLabel(
                                child: Text('Официальная информация о сервисе'),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.open_in_new_rounded),
                      ],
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
    final compactBalance =
        _formatCompactLimit(balanceCents ?? 0).replaceFirst(' ₽', '');
    return Scaffold(
        appBar: AppBar(
          title: const Text('AGYЛЁК🦊'),
          leading: const BackButtonTooltip(),
          centerTitle: true,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.sm, Spacing.lg, 32),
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
                            'Agysha бесплатна и FOSS как приложение. Денежные '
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
                              color: theme.colorScheme.primary
                                  .withValues(alpha: 0.16),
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
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                                color: theme.colorScheme.onPrimaryContainer,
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
                                        end: (balanceCents ?? 0) /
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
                                            .colorScheme.onPrimaryContainer
                                            .withValues(alpha: 0.12),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: Spacing.sm),
                                Text(
                                  '$compactBalance/${_formatCompactLimit(_maxBalanceCents)}',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.onPrimaryContainer,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: Spacing.xs),
                            Text(
                              _api.configured
                                  ? (_serverLoading
                                      ? 'Синхронизация с сервером…'
                                      : (_serverError ??
                                          'Лимит вывода ${_formatRub(_maxPayoutCents)}'))
                                  : 'СБП не подключён · денежные операции недоступны',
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
            Row(
              children: [
                _actionButton(
                  icon: Icons.add_rounded,
                  label: 'Пополнить',
                  onTap: _topUp,
                ),
                const SizedBox(width: Spacing.sm),
                _actionButton(
                  icon: Icons.north_east_rounded,
                  label: 'Вывести',
                  onTap: _withdraw,
                ),
              ],
            ),
            const SizedBox(height: Spacing.lg),
            _WalletPress(
              onTap: _showProviderSheet,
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
                      Icons.account_balance_rounded,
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
                              'Подключить СБП',
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          TiltLabel(
                            child: Text(
                              _api.configured
                                  ? 'Настроен адрес сервера'
                                  : 'Нужны сервер и договор с банком',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Spacing.lg),
            Text(
              'История',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: Spacing.sm),
            if (_serverTransactions.isEmpty)
              Card(
                margin: EdgeInsets.zero,
                child: const ListTile(
                  leading: Icon(Icons.receipt_long_rounded),
                  title: Text('Пока нет операций'),
                  subtitle: Text('Подтверждённые операции появятся здесь'),
                ),
              )
            else
              ..._serverTransactions.map((transaction) {
                final amount =
                    (transaction['amountCents'] as num?)?.toInt() ?? 0;
                final incoming = amount >= 0;
                final type = transaction['type']?.toString() ?? 'operation';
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
            const SizedBox(height: Spacing.lg),
            const BankDirectorySection(),
            const SizedBox(height: Spacing.lg),
            Text(
              'Soon · TalkBank (planned) · P2P not connected',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
    );
  }
}

/// Shared text-stable tactile feedback for the wallet's action surfaces.
class _WalletPress extends StatelessWidget {
  const _WalletPress({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: PressScale(
        pressedScale: 0.92,
        duration: const Duration(milliseconds: 300),
        releaseDuration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
        releaseCurve: Curves.easeOutCubic,
        enableTilt: true,
        softTilt: true,
        maxTiltAngle: 0.16,
        scrollAxis: Axis.vertical,
        repeatGuard: Duration.zero,
        minTapProgress: 0.22,
        child: child,
      ),
    ),
  );
}
