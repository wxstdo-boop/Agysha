import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:ton_dart/ton_dart.dart' show WalletV4;
import 'package:url_launcher/url_launcher.dart';

import '../l10n/translations.dart';
import '../services/ton_service.dart';
import '../services/ton_wallet.dart';

enum _Step { start, backup, verify, restore, home, receive, send, confirm }

class TonWalletScreen extends StatefulWidget {
  const TonWalletScreen({super.key, this.service});
  final TonService? service;
  @override
  State<TonWalletScreen> createState() => _TonWalletScreenState();
}

class _TonWalletScreenState extends State<TonWalletScreen>
    with WidgetsBindingObserver {
  static const _privacy = MethodChannel('agysha/ton_privacy');
  late final _service =
      widget.service ?? TonService(WalletVault(), TonCenter());
  final _words = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  final _to = TextEditingController();
  final _amount = TextEditingController();
  final _memo = TextEditingController();

  _Step _step = _Step.start;
  String? _phrase;
  bool _busy = false;
  bool _ready = false;
  String? _error;
  WalletV4? _wallet;
  BigInt? _balance;
  Quote? _quote;
  bool _pending = false;
  String? _status;
  String? _details;
  String get _address => _wallet!.address.address;
  String get _receiveUri => 'ton://transfer/$_address';
  String _t(String key) => Translations.t('ton$key', context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _run(_open);
  }

  Future<void> _open() async {
    // Без защиты Android не показываем ни слова восстановления, ни пароль.
    await _privacy.invokeMethod<void>('protect', true);
    _wallet = await _service.vault.load();
    _ready = true;
    if (_wallet != null) {
      _step = _Step.home;
      await _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.service == null) _service.api.close();
    for (final c in [_words, _password, _repeat, _to, _amount, _memo]) {
      c.dispose();
    }
    _phrase = null;
    unawaited(_privacy.invokeMethod<void>('protect', false).catchError((_) {}));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _password.clear();
      _repeat.clear();
      _words.clear();
      if (!_busy && (_step == _Step.backup || _step == _Step.verify)) {
        _go(_Step.start);
      }
    }
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await task();
    } on WalletError catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'tonFailure';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _go(_Step step) {
    FocusScope.of(context).unfocus();
    _password.clear();
    _repeat.clear();
    _words.clear();
    if (step != _Step.verify && step != _Step.backup) _phrase = null;
    if (step != _Step.confirm) _quote = null;
    setState(() {
      _step = step;
      _error = null;
    });
  }

  void _back() {
    _go(switch (_step) {
      _Step.confirm => _Step.send,
      _Step.verify => _Step.backup,
      _Step.send || _Step.receive => _Step.home,
      _ => _Step.start,
    });
  }

  Future<void> _refresh() async {
    _balance = null;
    _pending = await _service.vault.pending() != null;
    _status = _pending ? 'tonWaiting' : null;
    _details = null;
    _balance = (await _service.api.account(_address)).balance;
    if (!_pending) return;
    final result = await _service.checkPending(_address);
    _status = result?.key;
    _details = result?.details;
    _pending = await _service.vault.pending() != null;
  }

  Future<void> _create() async {
    if (_step == _Step.verify) {
      final words = _phrase!.split(' ');
      final check = [words[2], words[10], words[22]].join(' ');
      if (_words.text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') !=
          check) {
        throw const WalletError('tonCheckFailed');
      }
    }
    if (_password.text != _repeat.text) throw const WalletError('tonMismatch');
    await _service.vault.create(_phrase ?? _words.text, _password.text);
    if (!mounted) return;
    _go(_Step.start);
    _ready = false;
    await _open();
  }

  Future<void> _prepare() async {
    final transfer = Transfer.parse(
      _to.text,
      _amount.text,
      _memo.text,
      _wallet!.address,
    );
    _quote = await _service.prepare(_wallet!, transfer);
    if (mounted) _go(_Step.confirm);
  }

  Future<void> _send() async {
    final password = _password.text;
    _password.clear();
    try {
      await _service.send(_quote!, password);
    } finally {
      if (mounted && await _service.vault.pending() != null && mounted) {
        _pending = true;
        _balance = null;
        _status = 'tonWaiting';
        final transfer = _quote!.order.transfer;
        _details =
            '${formatTon(transfer.amount)} TON → ${transfer.recipient.address}';
        _to.clear();
        _amount.clear();
        _memo.clear();
        _go(_Step.home);
      }
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    bool secret = false,
    bool decimal = false,
  }) {
    return TextField(
      key: ValueKey(label),
      controller: controller,
      enabled: !_busy,
      obscureText: secret,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      autocorrect: false,
      autofillHints: null,
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : secret
          ? TextInputType.visiblePassword
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: _t(label),
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _button(String key, VoidCallback action, {bool secondary = false}) =>
      secondary
      ? OutlinedButton(onPressed: _busy ? null : action, child: Text(_t(key)))
      : FilledButton(onPressed: _busy ? null : action, child: Text(_t(key)));

  Widget _panel(List<Widget> children) => Card.filled(
    margin: EdgeInsets.zero,
    color: Theme.of(context).colorScheme.primaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: children,
      ),
    ),
  );

  List<Widget> _content() {
    final theme = Theme.of(context);
    if (!_ready) return [if (!_busy) _button('Retry', () => _run(_open))];
    switch (_step) {
      case _Step.start:
        return [
          _panel([
            const Icon(Icons.diamond_outlined, size: 44),
            Text(_t('Intro')),
          ]),
          Text(_t('Safety')),
          _button(
            'Create',
            () => _run(() async {
              _phrase = await generatePhrase();
              if (mounted) _go(_Step.backup);
            }),
          ),
          _button('Restore', () => _go(_Step.restore), secondary: true),
        ];
      case _Step.backup:
        final words = _phrase!.split(' ');
        return [
          Text(_t('Backup')),
          ExcludeSemantics(
            child: _panel([
              Wrap(
                spacing: 16,
                runSpacing: 10,
                children: [
                  for (final (i, word) in words.indexed)
                    SizedBox(width: 112, child: Text('${i + 1}. $word')),
                ],
              ),
            ]),
          ),
          _button('Saved', () => _go(_Step.verify)),
        ];
      case _Step.verify:
      case _Step.restore:
        return [
          Text(_t(_step == _Step.verify ? 'Check' : 'RestoreHint')),
          _field('Phrase', _words, secret: true),
          Text(_t('PasswordHint')),
          _field('Pass', _password, secret: true),
          _field('Repeat', _repeat, secret: true),
          _button('Open', () => _run(_create)),
        ];
      case _Step.home:
        return [
          _panel([
            Text(_t('Funds')),
            Text(
              '${_balance == null ? '—' : formatTon(_balance!)} TON',
              style: theme.textTheme.headlineMedium,
            ),
            Text(_address, textDirection: TextDirection.ltr),
          ]),
          if (_status != null) Text(Translations.t(_status!, context)),
          if (_details != null)
            Text(_details!, textDirection: TextDirection.ltr),
          _button('Receive', () => _go(_Step.receive)),
          if (!_pending) _button('Send', () => _go(_Step.send)),
          _button('Refresh', () => _run(_refresh), secondary: true),
          _button(
            'History',
            () => _run(() async {
              if (!await launchUrl(
                Uri.https('tonviewer.com', '/$_address'),
                mode: LaunchMode.externalApplication,
              )) {
                throw const WalletError('tonFailure');
              }
            }),
            secondary: true,
          ),
          if (_status == 'tonExpired')
            _button(
              'Dismiss',
              () => _run(() async {
                if (await _service.canDismiss()) {
                  await _service.vault.savePending(null);
                }
                await _refresh();
              }),
              secondary: true,
            ),
        ];
      case _Step.receive:
        return [
          Text(_t('ReceiveHint')),
          Center(
            child: QrImageView(
              data: _receiveUri,
              semanticsLabel: _receiveUri,
              size: 224,
              backgroundColor: Colors.white,
            ),
          ),
          Text(_address, textDirection: TextDirection.ltr),
          _button(
            'Copy',
            () => _run(() async {
              await Clipboard.setData(ClipboardData(text: _address));
              if (mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(_t('Copied'))));
              }
            }),
          ),
        ];
      case _Step.send:
        return [
          Text(_t('SendHint')),
          _field('Recipient', _to),
          _field('Value', _amount, decimal: true),
          _field('Comment', _memo),
          _button('Review', () => _run(_prepare)),
        ];
      case _Step.confirm:
        final quote = _quote!;
        final transfer = quote.order.transfer;
        return [
          _panel([
            Text(_t('Recipient')),
            Text(transfer.recipient.address, textDirection: TextDirection.ltr),
            Text(
              '${formatTon(transfer.amount)} TON',
              style: theme.textTheme.headlineSmall,
            ),
            if (transfer.memo.isNotEmpty) ...[
              Text(_t('Comment')),
              Text(transfer.memo),
            ],
            Text('${_t('NetworkFee')} ≈ ${formatTon(quote.fee)} TON'),
            Text(
              '${_t('Total')} ≈ ${formatTon(quote.fee + transfer.amount)} TON',
            ),
          ]),
          Text(_t('Warning')),
          _field('Pass', _password, secret: true),
          _button('Confirm', () => _run(_send)),
          _button('Change', _back, secondary: true),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final root = _step == _Step.home || _step == _Step.start;
    return PopScope(
      canPop: root && !_busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy && !root) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('TON · Mainnet'),
          leading: BackButton(
            onPressed: _busy
                ? null
                : root
                ? () => Navigator.maybePop(context)
                : _back,
          ),
        ),
        body: SafeArea(
          child: ListView(
            key: ValueKey(_step),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            children:
                [
                      ..._content(),
                      if (_busy) const LinearProgressIndicator(),
                      if (_error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            Translations.t(_error!, context),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                    ]
                    .map(
                      (w) => Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: w,
                      ),
                    )
                    .toList(),
          ),
        ),
      ),
    );
  }
}
