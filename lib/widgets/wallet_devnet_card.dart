import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import '../services/wallet_devnet.dart';
import '../utils/design_tokens.dart';

/// Test-network only. It never uses the ruble wallet, its registration, or its
/// history, and never opens a login until the user taps an explicit action.
class WalletDevnetCard extends StatefulWidget {
  const WalletDevnetCard({
    super.key,
    required this.session,
    this.balanceClient,
  });

  final TestWalletSession session;
  final http.Client? balanceClient;

  @override
  State<WalletDevnetCard> createState() => _WalletDevnetCardState();
}

class _WalletDevnetCardState extends State<WalletDevnetCard>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late final http.Client _client;
  late final SepoliaBalanceReader _reader;
  bool _busy = false;
  bool _loginPending = false;
  bool _logoutUnconfirmed = false;
  double? _maskedHeight;
  String? _address;
  BigInt? _balance;
  String? _message;

  @override
  void initState() {
    super.initState();
    _client = widget.balanceClient ?? http.Client();
    _reader = SepoliaBalanceReader(_client);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.balanceClient == null) _client.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _loginPending) {
      widget.session.browserResumed().catchError((Object _) {});
    }
  }

  Future<void> _operate(
    Future<void> Function() work,
    String failureMessage,
  ) async {
    if (_busy || !widget.session.configured) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await work();
    } catch (_) {
      if (mounted) setState(() => _message = failureMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setAddress(String? address) {
    if (address != null && !SepoliaBalanceReader.validAddress(address)) {
      throw const FormatException('Invalid public address');
    }
    if (!mounted) return;
    setState(() {
      _address = address;
      _balance = null;
      _logoutUnconfirmed = false;
      _maskedHeight = null;
      if (address == null) _message = 'Нет активной тестовой сессии.';
    });
  }

  Future<void> _restore() => _operate(
    () async {
      _setAddress(await widget.session.restore());
    },
    'Не удалось восстановить сессию. Проверьте конфигурацию или войдите заново.',
  );

  Future<void> _signIn() => _operate(() async {
    _loginPending = true;
    try {
      _setAddress(await widget.session.signIn());
    } finally {
      _loginPending = false;
    }
  }, 'Вход не завершён. Проверьте подключение и настройки проекта.');

  Future<void> _refresh() => _operate(() async {
    final address = _address;
    if (address == null) return;
    if (mounted) setState(() => _balance = null);
    final result = await _reader.balance(address);
    if (mounted && _address == address) setState(() => _balance = result);
  }, 'Баланс недоступен. Проверьте сеть и повторите.');

  Future<void> _logout() => _operate(() async {
    if (mounted) {
      final render = context.findRenderObject();
      setState(() {
        // Clear all displayed account data immediately, but retain the card's
        // previous size while logout is unconfirmed so the retry never jumps
        // away below/above the user's current scroll position.
        if (render is RenderBox && render.hasSize) {
          _maskedHeight = render.size.height;
        }
        _address = null;
        _balance = null;
        _logoutUnconfirmed = true;
      });
    }
    await widget.session.signOut();
    if (mounted) {
      setState(() {
        _logoutUnconfirmed = false;
        _maskedHeight = null;
      });
    }
  }, 'Выход не подтверждён. Повторите выход.');

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!widget.session.configured) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final connected = _address != null;
    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerHigh,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: _logoutUnconfirmed ? (_maskedHeight ?? 0) : 0,
        ),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.md),
          child: Column(
            mainAxisAlignment: _logoutUnconfirmed
                ? MainAxisAlignment.spaceBetween
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'MetaMask • тестовый кошелёк',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: Spacing.xs),
              const Text(
                'Sapphire Devnet • Ethereum Sepolia. Только тестовые данные, '
                'не отправляйте реальные средства. Вход открывает сервис '
                'MetaMask и Google, используйте отдельную тестовую сессию.',
              ),
              const SizedBox(height: Spacing.sm),
              if (!connected && !_logoutUnconfirmed) ...[
                FilledButton(
                  onPressed: _busy ? null : _signIn,
                  child: const Text('Войти через Google'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : _restore,
                  child: const Text('Восстановить тестовую сессию'),
                ),
              ],
              if (connected) ...[
                const Text('Публичный адрес тестовой сессии:'),
                SelectableText(_address!),
                const SizedBox(height: Spacing.sm),
                Text(
                  _balance == null
                      ? 'Тестовый баланс: не запрошен'
                      : 'Тестовый баланс: ${SepoliaBalanceReader.formatEther(_balance!)} SEP ETH',
                ),
                const Text(
                  'При обновлении адрес передаётся провайдеру PublicNode Sepolia.',
                ),
                OutlinedButton(
                  onPressed: _busy ? null : _refresh,
                  child: const Text('Проверить тестовый баланс'),
                ),
              ],
              if (connected || _logoutUnconfirmed)
                OutlinedButton(
                  onPressed: _busy ? null : _logout,
                  child: const Text('Выйти из тестовой сессии'),
                ),
              if (_busy) const LinearProgressIndicator(),
              if (_message != null) Text(_message!),
            ],
          ),
        ),
      ),
    );
  }
}
