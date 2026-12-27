import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:ton_dart/ton_dart.dart' show WalletV4;
import 'package:url_launcher/url_launcher.dart';

import '../l10n/translations.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../services/ton_service.dart';
import '../services/ton_wallet.dart';

enum TonAction { settings, receive, send }

enum _Step { start, backup, restore, home, receive, send, confirm }

class TonWalletScreen extends StatefulWidget {
  const TonWalletScreen({
    super.key,
    this.service,
    this.action = TonAction.settings,
    this.usdt = false,
    this.initialOwner,
    this.initialUsdt,
  });
  final String? initialOwner;
  final BigInt? initialUsdt;
  final TonAction action;
  final bool usdt;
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
  bool _device = false;
  bool _another = false;
  bool _canRestore = false;
  late bool _usdt = widget.usdt;
  String get _symbol => _usdt ? 'USDT' : 'TON';
  String? _error;
  WalletV4? _wallet;
  BigInt? _balance;
  Quote? _quote;
  bool _pending = false;
  String? _status;
  String? _details;
  String get _address => _wallet!.address.address;
  String get _receiveUri =>
      'ton://transfer/$_address${_usdt ? '?jetton=$usdtMaster' : ''}';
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
    final vault = _service.vault;
    _wallet = await vault.load() ?? await vault.openOrCreate();
    _device = await vault.isDevice();
    _canRestore = !await vault.hasImported();
    _another = !_canRestore && await vault.hasDevice();
    _pending = await vault.pending() != null;
    _ready = true;
    _step = switch (widget.action) {
      TonAction.receive => _Step.receive,
      TonAction.send when !_pending => _Step.send,
      _ => _Step.home,
    };
    _balance = (_usdt && widget.initialOwner == _address)
        ? widget.initialUsdt
        : null;
    if (_step == _Step.home && (_balance == null || _pending)) await _refresh();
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
      if (!_busy && _step == _Step.backup) {
        _go(_Step.home);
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
    } on PlatformException {
      _error = 'tonStorage';
    } on MissingPluginException {
      _error = 'tonStorage';
    } catch (_) {
      _error = _ready ? 'tonFailure' : 'tonStorage';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _go(_Step step) {
    FocusScope.of(context).unfocus();
    _password.clear();
    _repeat.clear();
    _words.clear();
    if (step != _Step.backup) _phrase = null;
    if (step != _Step.confirm) _quote = null;
    setState(() {
      _step = step;
      _error = null;
    });
  }

  void _back() {
    _go(switch (_step) {
      _Step.confirm => _Step.send,

      _ => _Step.home,
    });
  }

  Future<void> _refresh() async {
    _pending = await _service.vault.pending() != null;
    _status = _pending ? 'tonWaiting' : null;
    _details = null;
    _balance = _usdt
        ? (await _service.api.usdt(_address)).balance
        : (await _service.api.account(_address)).balance;
    if (!_pending) return;
    final result = await _service.checkPending(_address);
    _status = result?.key;
    _details = result?.details;
    _pending = await _service.vault.pending() != null;
  }

  Future<void> _create() async {
    if (_password.text != _repeat.text) throw const WalletError('tonMismatch');
    await _service.vault.create(_words.text, _password.text);
    if (!mounted) return;
    _go(_Step.home);
    _ready = false;
    await _open();
  }

  Future<void> _prepare() async {
    final transfer = Transfer.parse(
      _to.text,
      _amount.text,
      _memo.text,
      _wallet!.address,
      usdt: _usdt,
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
        _details = '${transfer.label} → ${transfer.recipient.address}';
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
        labelText: _t(label).replaceAll('TON', _symbol),
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _button(String key, VoidCallback action, {bool secondary = false}) {
    final label = TiltLabel(
      child: Text(
        _t(key).replaceAll('TON', _symbol),
        textAlign: TextAlign.center,
      ),
    );
    return PressScale(
      pressedScale: .91,
      softTilt: true,
      enabled: !_busy,
      scrollAxis: Axis.vertical,
      curve: Curves.easeInOutSine,
      releaseCurve: Curves.easeInOutSine,
      duration: const Duration(milliseconds: 340),
      releaseDuration: const Duration(milliseconds: 570),
      minTapProgress: .35,
      child: secondary
          ? OutlinedButton(onPressed: _busy ? null : action, child: label)
          : FilledButton(onPressed: _busy ? null : action, child: label),
    );
  }

  void _switchCurrency() {
    _amount.clear();
    setState(() {
      _balance = null;
      _usdt = !_usdt;
      _error = null;
    });
    if (_step == _Step.home) _run(_refresh);
  }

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
        return [];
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
          _button('Saved', () => _go(_Step.home)),
        ];
      case _Step.restore:
        return [
          Text(_t('RestoreHint')),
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
              '${_balance == null ? '—' : formatTon(_balance!, decimals: _usdt ? 6 : 9)} $_symbol',
              style: theme.textTheme.headlineMedium,
            ),
            Text(_address, textDirection: TextDirection.ltr),
          ]),
          if (_status != null) Text(Translations.t(_status!, context)),
          if (_details != null)
            Text(_details!, textDirection: TextDirection.ltr),
          if (_device) ...[
            Text(_t('BackupNotice')),
            _button(
              'ShowWords',
              () => _run(() async {
                final phrase = await _service.vault.recovery();
                if (!mounted) return;
                _phrase = phrase;
                _go(_Step.backup);
              }),
            ),
          ] else
            Text(_t('Legacy')),
          if (_canRestore && !_pending)
            _button('Restore', () => _go(_Step.restore), secondary: true),
          if (_another && !_pending)
            _button(
              'Switch',
              () => _run(() async {
                await _service.vault.switchAccount();
                await _open();
              }),
              secondary: true,
            ),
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
          if (_device) Text(_t('BackupNotice')),
          Text(_t(_usdt ? 'UsdtReceive' : 'ReceiveHint')),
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
          if (_usdt) Text(_t('Gas')),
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
            Text(transfer.label, style: theme.textTheme.headlineSmall),
            if (transfer.memo.isNotEmpty) ...[
              Text(_t('Comment')),
              Text(transfer.memo),
            ],
            if (_usdt) Text(_t('Gas')),
            Text('${_t('NetworkFee')} ≈ ${formatTon(quote.fee)} TON'),
            Text(
              '${_t('Total')} ≈ ${_usdt ? '${transfer.label} + ' : ''}${formatTon(quote.fee + transfer.attached)} TON',
            ),
          ]),
          Text(_t('Warning')),
          if (!_device) _field('Pass', _password, secret: true),
          _button('Confirm', () => _run(_send)),
          _button('Change', _back, secondary: true),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final root =
        _step == _Step.home ||
        _step == _Step.start ||
        (_step == _Step.receive && widget.action == TonAction.receive) ||
        (_step == _Step.send && widget.action == TonAction.send);
    return PopScope(
      canPop: root && !_busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy && !root) _back();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          titleSpacing: 0,
          title: Text(
            _usdt ? 'USDT · TON' : 'TON · Mainnet',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          leading: PressScale(
            pressedScale: .84,
            softTilt: true,
            child: BackButton(
              onPressed: _busy
                  ? null
                  : root
                  ? () => Navigator.maybePop(context)
                  : _back,
            ),
          ),
          actions: [
            if (_ready &&
                const [_Step.home, _Step.send, _Step.receive].contains(_step))
              PressScale(
                pressedScale: .88,
                softTilt: true,
                child: TextButton.icon(
                  onPressed: _busy ? null : _switchCurrency,
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: TiltLabel(child: Text(_usdt ? 'TON' : 'USDT')),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: TweenAnimationBuilder<double>(
            key: ValueKey(_step),
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 300,
            ),
            curve: Curves.easeOutCubic,
            tween: Tween(begin: 0, end: 1),
            builder: (_, value, child) => Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, 8 * (1 - value)),
                child: child,
              ),
            ),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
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
      ),
    );
  }
}
