import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/wallet_service.dart';
import '../services/wallet_api_service.dart';
import '../utils/app_sheet_style.dart';
import '../utils/design_tokens.dart';
import '../utils/snackbar.dart';
import '../widgets/press_scale.dart';
import '../widgets/smooth_tooltip.dart' show BackButtonTooltip;

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  final _wallet = WalletService.instance;
  final _api = WalletApiService.instance;
  int? _serverBalanceCents;
  bool _serverLoading = false;
  String? _serverError;

  @override
  void initState() {
    super.initState();
    _wallet.load();
    if (_api.configured) _refreshServerWallet();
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

  Future<void> _showAmountSheet({
    required String title,
    required String action,
    required Future<bool> Function(int cents) submit,
  }) async {
    final controller = TextEditingController();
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
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Сумма, ₽',
                  prefixIcon: Icon(Icons.payments_rounded),
                ),
                validator: (value) {
                  final amount = _parseAmount(value);
                  if (amount == null || amount <= 0) return 'Введите сумму';
                  if (action == 'Вывести' &&
                      amount > _wallet.balanceCents) {
                    return 'Недостаточно средств';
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
                  bool ok;
                  try {
                    ok = await submit(cents);
                  } catch (_) {
                    ok = false;
                  }
                  if (!sheetContext.mounted) return;
                  if (!ok) {
                    _toast(sheetContext, 'Недостаточно средств');
                    return;
                  }
                  Navigator.of(sheetContext).pop();
                  if (!mounted) return;
                  _toast(context, '$action выполнено');
                },
                child: Text(action),
              ),
            ],
          ),
        ),
      ),
    );
    controller.dispose();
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
    if (_api.configured) {
      _toast(context, 'Пополнение приходит через бота или платежный webhook');
      return;
    }
    await _showAmountSheet(
      title: 'Пополнение демо-кошелька',
      action: 'Пополнить',
      submit: _wallet.topUp,
    );
  }

  Future<void> _withdraw() async {
    await _showDestinationSheet(
      title: 'Вывод демо-средств',
      action: 'Вывести',
      submit: ({required int amountCents, required String destination}) async {
        if (_api.configured) {
          await _api.payout(
            amountCents: amountCents,
            destination: destination,
          );
          await _refreshServerWallet();
          return true;
        }
        return _wallet.withdraw(
          amountCents: amountCents,
          destination: destination,
        );
      },
      destinationLabel: 'Карта или номер СБП',
    );
  }

  Future<void> _sendP2P() async {
    await _showDestinationSheet(
      title: 'P2P-перевод',
      action: 'Перевести',
      submit: ({required int amountCents, required String destination}) async {
        if (_api.configured) {
          await _api.payout(
            amountCents: amountCents,
            destination: destination,
          );
          await _refreshServerWallet();
          return true;
        }
        return _wallet.sendP2P(
            amountCents: amountCents,
            recipient: destination,
          );
      },
      destinationLabel: 'Телефон или имя получателя',
    );
  }

  Future<void> _showDestinationSheet({
    required String title,
    required String action,
    required Future<bool> Function({
      required int amountCents,
      required String destination,
    })
    submit,
    required String destinationLabel,
  }) async {
    final amountController = TextEditingController();
    final destinationController = TextEditingController();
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
                controller: destinationController,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: destinationLabel,
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Укажите получателя'
                    : null,
              ),
              const SizedBox(height: Spacing.sm),
              TextFormField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Сумма, ₽',
                  prefixIcon: Icon(Icons.payments_rounded),
                ),
                validator: (value) {
                  final amount = _parseAmount(value);
                  if (amount == null || amount <= 0) return 'Введите сумму';
                  if (amount > _wallet.balanceCents) {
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
                  bool ok;
                  try {
                    ok = await submit(
                      amountCents: cents,
                      destination: destinationController.text,
                    );
                  } catch (_) {
                    ok = false;
                  }
                  if (!sheetContext.mounted) return;
                  if (!ok) {
                    _toast(sheetContext, 'Недостаточно средств');
                    return;
                  }
                  Navigator.of(sheetContext).pop();
                  if (!mounted) return;
                  _toast(context, '$action выполнено');
                },
                child: Text(action),
              ),
            ],
          ),
        ),
      ),
    );
    amountController.dispose();
    destinationController.dispose();
  }

  Future<void> _receiveRequest() async {
    await _showReceiveSheet();
  }

  Future<void> _showProviderSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: appSheetStyle(),
      builder: (sheetContext) {
        final providers = <({
          String title,
          String subtitle,
          String url,
          IconData icon,
        })>[
          (
            title: 'СБП',
            subtitle: 'Переводы по номеру телефона',
            url: 'https://www.nspk.ru/sbp/',
            icon: Icons.account_balance_rounded,
          ),
          (
            title: 'ЮKassa',
            subtitle: 'Приём карт и кошельков',
            url: 'https://yookassa.ru/docs',
            icon: Icons.credit_card_rounded,
          ),
          (
            title: 'CloudPayments',
            subtitle: 'Карты и эквайринг',
            url: 'https://developers.cloudpayments.ru/',
            icon: Icons.cloud_outlined,
          ),
        ];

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
                  'Подключить приём рублей',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: Spacing.xs),
                Text(
                  'Для реальных переводов нужен сервер и API-ключ провайдера.',
                  style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: Spacing.md),
                for (final provider in providers) ...[
                  Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      leading: CircleAvatar(
                        child: Icon(provider.icon),
                      ),
                      title: Text(provider.title),
                      subtitle: Text(provider.subtitle),
                      trailing: const Icon(Icons.open_in_new_rounded),
                      onTap: () async {
                        await launchUrl(
                          Uri.parse(provider.url),
                          mode: LaunchMode.externalApplication,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: Spacing.sm),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showReceiveSheet() async {
    final senderController = TextEditingController();
    final amountController = TextEditingController();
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
              Text(
                'Получить P2P-платёж',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: Spacing.md),
              TextFormField(
                controller: senderController,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'От кого',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
                validator: (value) =>
                    value == null || value.trim().isEmpty ? 'Укажите отправителя' : null,
              ),
              const SizedBox(height: Spacing.sm),
              TextFormField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Сумма, ₽',
                  prefixIcon: Icon(Icons.payments_rounded),
                ),
                validator: (value) {
                  final amount = _parseAmount(value);
                  if (amount == null || amount <= 0) return 'Введите сумму';
                  return null;
                },
              ),
              const SizedBox(height: Spacing.md),
              FilledButton(
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  final cents = _parseAmount(amountController.text);
                  if (cents == null) return;
                  final ok = await _wallet.receiveP2P(
                    amountCents: cents,
                    sender: senderController.text,
                  );
                  if (!sheetContext.mounted) return;
                  if (!ok) {
                    _toast(sheetContext, 'Не удалось принять платёж');
                    return;
                  }
                  Navigator.of(sheetContext).pop();
                  if (!mounted) return;
                  _toast(context, 'Платёж принят');
                },
                child: const Text('Принять'),
              ),
            ],
          ),
        ),
      ),
    );
    senderController.dispose();
    amountController.dispose();
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: PressScale(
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
                Text(label, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: _wallet,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Кошелёк'),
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
                            'Agysha бесплатна и FOSS как приложение. Реальные '
                            'рубли проходят через отдельный сервер провайдера: '
                            'он подтверждает платежи, хранит ключи и выполняет '
                            'P2P-выводы. Ключи не входят в APK.',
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
              padding: const EdgeInsets.all(Spacing.lg),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    theme.colorScheme.primaryContainer,
                    theme.colorScheme.secondaryContainer,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(Radii.xl),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _api.configured ? 'Баланс сервера' : 'Демо-баланс',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: Spacing.xs),
                  Text(
                    _formatRub(
                      _api.configured
                          ? (_serverBalanceCents ?? 0)
                          : _wallet.balanceCents,
                    ),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: Spacing.sm),
                  Text(
                    _api.configured
                        ? (_serverLoading
                            ? 'Синхронизация с сервером…'
                            : (_serverError ?? 'Реальные суммы подтверждаются сервером'))
                        : 'Демо-средства: реальные платежи не проходят',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer
                          .withValues(alpha: 0.72),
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
                  icon: Icons.swap_horiz_rounded,
                  label: 'P2P',
                  onTap: _sendP2P,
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
            Text(
              'Получить рубли',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: Spacing.sm),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.link_rounded),
                ),
                title: const Text('Учесть демо-P2P-платёж'),
                subtitle: const Text('Только локальная демонстрация'),
                trailing: const Icon(Icons.south_west_rounded),
                onTap: _receiveRequest,
              ),
            ),
            const SizedBox(height: Spacing.sm),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.account_balance_rounded),
                ),
                title: const Text('Подключить приём рублей'),
                subtitle: const Text('СБП, ЮKassa или CloudPayments'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _showProviderSheet,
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
            if (_wallet.transactions.isEmpty)
              Card(
                margin: EdgeInsets.zero,
                child: const ListTile(
                  leading: Icon(Icons.receipt_long_rounded),
                  title: Text('Пока нет операций'),
                  subtitle: Text('Пополнение, перевод и вывод появятся здесь'),
                ),
              )
            else
              ..._wallet.transactions.map((transaction) {
                final incoming = transaction.amountCents >= 0;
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
                    title: Text(transaction.title),
                    subtitle: Text(transaction.subtitle),
                    trailing: Text(
                      '${incoming ? '+' : '−'}${_formatRub(transaction.amountCents.abs())}',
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
    );
  }
}
