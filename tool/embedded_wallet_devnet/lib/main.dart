import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'devnet_wallet.dart';
import 'metamask_test_session.dart';

void main() => runApp(
  WalletDemoApp(session: MetaMaskTestSession(), client: http.Client()),
);

class WalletDemoApp extends StatelessWidget {
  const WalletDemoApp({super.key, required this.session, required this.client});

  final TestWalletSession session;
  final http.Client client;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Agysha Devnet',
    theme: ThemeData.dark(useMaterial3: true),
    home: WalletDemoScreen(
      session: session,
      reader: SepoliaBalanceReader(client),
    ),
  );
}

class WalletDemoScreen extends StatefulWidget {
  const WalletDemoScreen({
    super.key,
    required this.session,
    required this.reader,
  });

  final TestWalletSession session;
  final SepoliaBalanceReader reader;

  @override
  State<WalletDemoScreen> createState() => _WalletDemoScreenState();
}

class _WalletDemoScreenState extends State<WalletDemoScreen>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _loginPending = false;
  bool _logoutUnconfirmed = false;
  String? _address;
  BigInt? _balance;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _loginPending) {
      // SDK closes a pending login on browser cancellation. Never log raw SDK
      // exceptions or the login response.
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
    final result = await widget.reader.balance(address);
    if (mounted && _address == address) setState(() => _balance = result);
  }, 'Баланс недоступен. Проверьте сеть и повторите.');

  Future<void> _logout() => _operate(() async {
    if (mounted) {
      setState(() {
        _address = null;
        _balance = null;
        _logoutUnconfirmed = true;
      });
    }
    await widget.session.signOut();
    if (mounted) setState(() => _logoutUnconfirmed = false);
  }, 'Выход не подтверждён. Повторите выход.');

  @override
  Widget build(BuildContext context) {
    final connected = _address != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Agysha • Devnet preview')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Только Sapphire Devnet и Ethereum Sepolia. Не отправляйте реальные средства.',
          ),
          const SizedBox(height: 16),
          if (!widget.session.configured)
            const Text(
              'Тестовый Client ID не задан или платформа не поддерживается.',
            ),
          if (widget.session.configured &&
              !connected &&
              !_logoutUnconfirmed) ...[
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
            const SizedBox(height: 16),
            Text(
              _balance == null
                  ? 'Тестовый баланс: не запрошен'
                  : 'Тестовый баланс: ${SepoliaBalanceReader.formatEther(_balance!)} SEP ETH',
            ),
            const Text(
              'При обновлении публичный адрес будет передан провайдеру PublicNode Sepolia.',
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
    );
  }
}
