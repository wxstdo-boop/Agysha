import 'dart:async';

import '../utils/design_tokens.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:ton_dart/ton_dart.dart' show WalletV4;
import 'package:url_launcher/url_launcher.dart';

import '../l10n/translations.dart';
import '../utils/context_menu.dart';
import '../widgets/smooth_typing.dart';
import '../services/pin_service.dart';
import '../services/prefs.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../services/ton_service.dart';
import '../services/ton_wallet.dart';

enum TonAction { settings, receive, send }

Widget walletMenu(BuildContext context, EditableTextState state) {
  final items = state.contextMenuButtonItems
      .where(
        (item) => const {
          ContextMenuButtonType.cut,
          ContextMenuButtonType.copy,
          ContextMenuButtonType.paste,
        }.contains(item.type),
      )
      .toList();
  if (items.isEmpty) return const SizedBox.shrink();
  return SmoothSelectionMenu(
    anchors: state.contextMenuAnchors,
    buttonItems: items,
  );
}

InputDecoration walletDecoration(
  BuildContext context,
  String title,
  IconData icon, {
  Widget? animatedLabel,
}) {
  final colors = Theme.of(context).colorScheme;
  final shape = OutlineInputBorder(
    borderRadius: BorderRadius.circular(20),
    borderSide: BorderSide(color: colors.outlineVariant, width: 1.55),
  );
  return InputDecoration(
    labelText: animatedLabel == null ? title : null,
    label: animatedLabel,
    counterText: '',
    filled: true,
    fillColor: colors.surfaceContainerLowest.withValues(alpha: .63),
    prefixIcon: Icon(icon, size: 20),
    border: shape,
    enabledBorder: shape,
    focusedBorder: shape.copyWith(
      borderSide: BorderSide(color: colors.primary, width: 2.1),
    ),
    contentPadding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
    errorMaxLines: 4,
  );
}

enum _Step { start, pin, backup, restore, home, receive, send, confirm, receipt }

class TonWalletScreen extends StatefulWidget {
  const TonWalletScreen({
    super.key,
    this.service,
    this.action = TonAction.settings,
    this.usdt,
    this.initialOwner,
    this.initialUsdt,
  });
  final String? initialOwner;
  final BigInt? initialUsdt;
  final TonAction action;
  final bool? usdt;
  final TonService? service;
  @override
  State<TonWalletScreen> createState() => _TonWalletScreenState();
}

class _TonWalletScreenState extends State<TonWalletScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );
  static const _privacy = MethodChannel('agysha/ton_privacy');
  late final _service =
      widget.service ?? TonService(WalletVault(), TonCenter());
  final _words = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  final _to = TextEditingController();
  final _amount = TextEditingController();
  final _memo = TextEditingController();

  Timer? _hideWords;
  final _pin = TextEditingController();
  final _errorAnchor = GlobalKey();
  final _balances = <bool, BigInt>{};
  String? _balanceOwner;
  _Step _step = _Step.start;
  String? _phrase;
  Timer? _captureTimer;
  bool _captureOpen = false;

  void _lockCapture() {
    _captureTimer?.cancel();
    if (!_captureOpen) return;
    _captureOpen = false;
    unawaited(_privacy.invokeMethod<void>('captureBackup', false));
  }

  Future<void> _allowCapture() async {
    if (_step != _Step.backup || _inactive || _phrase == null) return;
    if (_captureOpen) {
      _lockCapture();
      return;
    }
    _captureOpen = true;
    try {
      await _privacy.invokeMethod<void>('captureBackup', true);
    } catch (_) {
      _captureOpen = false;
      rethrow;
    }
    if (!_captureOpen || !mounted) return;
    _captureTimer = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(_lockCapture);
    });
  }

  bool _busy = false;
  bool _refreshing = false;
  Timer? _spinStop;
  Timer? _poll;
  bool _otherPending = false;
  bool _reading = false;
  bool _refreshAgain = false;
  bool get _allowSwitch => !_busy || _reading || _refreshing;
  final _tooLong = <String>{};
  bool _ready = false;
  bool _device = false;
  bool _another = false;
  bool _canRestore = false;
  static const _assetPreference = 'wallet.settings.usdt.v1';
  late bool _usdt =
      widget.usdt ??
      (widget.action == TonAction.settings &&
          (globalPrefs.getBool(_assetPreference) ?? true));
  bool _transferPin = false;
  bool get _supportsGasless => _service.vault.version == 5;
  String get _symbol => _usdt ? 'USDT' : 'TON';
  String? _error;
  WalletV4? _wallet;
  BigInt? _balance;
  Quote? _quote;
  bool _pending = false;
  String? _status;
  String? _details;
  String get _address => _service.vault.addressFor(_wallet!).address;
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
    try {
      _wallet = await vault.load() ?? await vault.openOrCreate();
    } on WalletError catch (e) {
      _canRestore = const [
        'tonQuotaFull',
        'tonQuotaOffline',
      ].contains(e.message);
      rethrow;
    }
    _device = await vault.isDevice();
    _canRestore = !await vault.hasImported();
    _another = !_canRestore && await vault.hasDevice();
    _pending = await vault.pending() != null;
    _otherPending = !_pending && widget.action == TonAction.send && await vault.hasOtherPending();
    _status = null;
    _details = null;
    _ready = true;
    _step = switch (widget.action) {
      TonAction.receive => _Step.receive,
      TonAction.send when _pending || _otherPending => _Step.receipt,
      TonAction.send => _Step.send,
      _ => _Step.home,
    };
    if (_balanceOwner != _address) {
      _balances.clear();
      _balanceOwner = _address;
    }
    _balance = (_usdt && widget.initialOwner == _address)
        ? widget.initialUsdt
        : null;
    if (_balance != null) _balances[_usdt] = _balance!;
    if (_step == _Step.receipt) {
      if (_otherPending) {
        _status = 'tonOtherPending';
        return;
      }
      _status = 'tonWaiting';
      if (mounted) setState(() {});
      await _checkStatus();
    } else if (_step == _Step.home && (_balance == null || _pending)) {
      if (mounted) setState(() {});
      await _refresh();
    }
  }

  @override
  void dispose() {
    _lockCapture();
    _spinStop?.cancel();
    _poll?.cancel();
    _spin.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (widget.service == null) _service.api.close();
    _hideWords?.cancel();
    for (final c in [_pin, _words, _password, _repeat, _to, _amount, _memo]) {
      c.dispose();
    }
    _phrase = null;
    unawaited(_privacy.invokeMethod<void>('protect', false).catchError((_) {}));
    super.dispose();
  }

  bool _inactive = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final inactive = state != AppLifecycleState.resumed;
    // Android briefly reports inactive while system gestures or the
    // screenshot overlay own focus. Keep the scroll position and deadline.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _lockCapture();
    }
    if (_inactive != inactive) {
      _inactive = inactive;
      if (_step == _Step.backup) setState(() {});
    }
    if (_step == _Step.backup &&
        (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      _go(_afterBackup);
    }
    if (state == AppLifecycleState.paused) {
      _pin.clear();
      _password.clear();
      _repeat.clear();
      _words.clear();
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
      if (mounted) {
        setState(() => _busy = false);
        if (_refreshAgain) {
          _refreshAgain = false;
          if (_step == _Step.home) unawaited(_run(_refresh));
        }
        if (_error != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final anchor = _errorAnchor.currentContext;
            if (anchor != null && mounted) {
              Scrollable.ensureVisible(
                anchor,
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutCubic,
              );
            }
          });
        }
      }
    }
  }

  void _go(_Step step) {
    _lockCapture();
    FocusScope.of(context).unfocus();
    _password.clear();
    _repeat.clear();
    _words.clear();
    _pin.clear();
    _hideWords?.cancel();
    _tooLong.clear();
    if (step == _Step.backup) {
      _hideWords = Timer(const Duration(minutes: 1), () {
        if (mounted) _go(_afterBackup);
      });
    } else {
      _phrase = null;
    }
    if (step != _Step.confirm) _quote = null;
    setState(() {
      _step = step;
      _error = null;
    });
  }

  void _back() {
    if (!_ready) {
      _go(_Step.start);
      return;
    }
    _go(switch (_step) {
      _Step.confirm => _Step.send,

      _ => _Step.home,
    });
  }

  Future<void> _manualRefresh() async {
    _spinStop?.cancel();
    if (!MediaQuery.disableAnimationsOf(context)) _spin.repeat();
    setState(() => _refreshing = true);
    try {
      await Future.wait<void>([
        _step == _Step.receipt ? _checkStatus() : _refresh(),
        Future<void>.delayed(const Duration(milliseconds: 1300)),
      ]);
    } finally {
      if (mounted) {
        setState(() => _refreshing = false);
        // Let the wheel finish fading without locking taps for another 400 ms.
        _spinStop = Timer(const Duration(milliseconds: 400), _spin.stop);
      }
    }
  }

  void _scheduleCheck() {
    _poll?.cancel();
    if (!_pending || _step != _Step.receipt || _status == 'tonExpired') return;
    _poll = Timer(const Duration(seconds: 8), () {
      if (!mounted || _step != _Step.receipt) return;
      if (_inactive || _busy) {
        _scheduleCheck();
        return;
      }
      unawaited(_run(_checkStatus));
    });
  }

  Future<void> _checkStatus() async {
    _poll?.cancel();
    try {
      final result = await _service.checkPending(_address);
      if (!mounted) return;
      final relayError =
          _status == 'tonRelayRejected' || _status == 'tonRelayLimit';
      if (!relayError ||
          (result?.key != 'tonWaiting' && result?.key != 'tonUnknown')) {
        _status = result?.key;
      }
      _details = result?.details;
      _pending = await _service.vault.pending() != null;
      if (mounted) setState(() {});
    } finally {
      if (mounted) _scheduleCheck();
    }
  }

  Future<void> _refresh() async {
    _reading = true;
    final asset = _usdt;
    try {
      // A balance outage must never hide an already confirmed operation
      // or prevent a user from examining an expired signature.
      if (await _service.vault.pending() != null) {
        await _checkStatus();
      } else {
        _pending = false;
      }
      if (!mounted) return;
      late final BigInt balance;
      try {
        balance = asset
            ? (await _service.api.usdt(_address)).balance
            : await (_service.vault.version == 5 ? _service.api.displayTonBalanceV5(_address) : _service.api.displayTonBalance(_address));
      } on WalletError {
        _balances.remove(asset);
        if (_usdt == asset) _balance = null;
        rethrow;
      }
      _balances[asset] = balance;
      if (_usdt == asset) _balance = balance;
    } finally {
      _reading = false;
    }
  }

  Future<void> _create() async {
    if (_tooLong.isNotEmpty) throw const WalletError('tonRestoreLength');
    if (_password.text != _repeat.text) throw const WalletError('tonMismatch');
    await _service.vault.create(_words.text, _password.text);
    if (!mounted) return;
    _go(_Step.home);
    _ready = false;
    await _open();
  }

  Future<void> _prepare() async {
    if (_tooLong.isNotEmpty) throw const WalletError('tonTooLong');
    final transfer = Transfer.parse(
      _to.text,
      _amount.text,
      _memo.text,
      _service.vault.addressFor(_wallet!),
      usdt: _usdt,
    );
    _quote = await _service.prepare(_wallet!, transfer);
    _transferPin = _device && await PinService.hasPin();
    if (mounted) _go(_Step.confirm);
  }

  Future<void> _send() async {
    final password = _device ? _pin.text : _password.text;
    final quote = _quote!;
    var status = 'tonWaiting';
    try {
      await _service.send(quote, password);
    } on WalletError catch (e) {
      if (!mounted) return;
      if (const {'wrongPin', 'tonPinWait', 'tonPassword'}.contains(e.message)) {
        _password.clear();
        _pin.clear();
      }
      // Only a broadcast with a journal entry can have an uncertain outcome.
      // Never attribute another pending transaction to this form.
      if (!const {
            'tonUnknown',
            'tonRelayRejected',
            'tonRelayLimit',
          }.contains(e.message) ||
          await _service.vault.pending() == null) {
        rethrow;
      }
      status = e.message;
    }
    if (!mounted) return;
    _pending = true;
    _status = status;
    final transfer = quote.order.transfer;
    _details = '${transfer.label} → ${transfer.recipient.address}';
    _to.clear();
    _amount.clear();
    _memo.clear();
    _go(_Step.receipt);
    _scheduleCheck();
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    bool secret = false,
    bool decimal = false,
  }) {
    final pin = label == 'AppPin';
    final limit = switch (label) {
      'Recipient' => 200,
      'Value' => 50,
      'Comment' => 100,
      'AppPin' => 4,
      'Phrase' => 256,
      'Pass' || 'Repeat' when _step == _Step.restore => 128,
      _ => null,
    };
    final icon = switch (label) {
      'Recipient' => Icons.account_balance_wallet_outlined,
      'Value' => Icons.payments_outlined,
      'Comment' => Icons.chat_bubble_outline_rounded,
      _ => Icons.lock_outline_rounded,
    };
    Widget input(TextStyle style) => TextField(
      showCursor: !SmoothTyping.animatedCaret(context),
      selectionControls: SmoothTyping.balls(context),
      key: ValueKey(label),
      controller: controller,
      readOnly: _busy,
      textDirection: label == 'Recipient' ? TextDirection.ltr : null,
      style: style,
      obscureText: secret,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      autocorrect: false,
      autofillHints: null,
      maxLength: limit,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      enableInteractiveSelection: !pin,
      contextMenuBuilder: pin ? noContextMenuBuilder : walletMenu,
      cursorOpacityAnimates: true,
      magnifierConfiguration: TextMagnifierConfiguration.disabled,
      inputFormatters: [
        if (pin) FilteringTextInputFormatter.digitsOnly,
        if (!pin && limit != null)
          TextInputFormatter.withFunction((old, next) {
            if (next.text.characters.length <= limit) return next;
            setState(() {
              _tooLong.add(label);
              _error = secret ? 'tonRestoreLength' : 'tonTooLong';
            });
            return old;
          }),
      ],
      onChanged: (_) {
        _tooLong.remove(label);
        if (_error != null && _tooLong.isEmpty) setState(() => _error = null);
      },
      keyboardType: pin
          ? TextInputType.number
          : decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : secret
          ? TextInputType.visiblePassword
          : TextInputType.text,
      decoration: walletDecoration(
        context,
        _t(label).replaceAll('TON', _symbol),
        icon,
        animatedLabel: label == 'Value'
            ? _fadeText(_t(label).replaceAll('TON', _symbol))
            : null,
      ),
    );
    return SmoothTyping(
      enabled: !secret,
      smoothCursor: true,
      controller: controller,
      initialOpacity: .16,
      builder: input,
    );
  }

  // Keep the text mounted while collapsing so a fast reversal can resume in place.
  Widget _usdtNote(Widget note) => TweenAnimationBuilder<double>(
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 520,
    ),
    curve: Curves.easeInOutSine,
    tween: Tween(end: _usdt ? 1 : 0),
    builder: (_, t, child) => t == 0
        ? const SizedBox.shrink()
        : ClipRect(
            child: Align(
              alignment: Alignment.topLeft,
              heightFactor: t,
              child: Opacity(opacity: t, child: child),
            ),
          ),
    child: note,
  );

  Widget _fadeText(String text, {TextStyle? style}) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 360),
    switchInCurve: Curves.easeInOutSine,
    switchOutCurve: Curves.easeInOutSine,
    // A → B → A may happen before the first A has finished fading.
    layoutBuilder: (now, old) => Stack(
      alignment: Alignment.centerLeft,
      children: [
        if (old.isNotEmpty)
          KeyedSubtree(key: ObjectKey(old.last), child: old.last),
        ?now,
      ],
    ),
    child: TiltLabel(
      stable: true,
      key: ValueKey(text),
      child: Text(text, style: style),
    ),
  );

  Widget _button(
    String key,
    VoidCallback action, {
    bool secondary = false,
    String? label,
  }) {
    final colors = Theme.of(context).colorScheme;
    final ink = secondary ? colors.onSecondaryContainer : colors.onPrimary;
    final icon = switch (key) {
      'ShowWords' || 'Reveal' => Icons.key_rounded,
      'Copy' => Icons.copy_rounded,
      'Refresh' => Icons.refresh_rounded,
      'History' => Icons.history_rounded,
      'Capture' => Icons.screenshot_rounded,
      'Restore' => Icons.restore_rounded,
      'Switch' => Icons.swap_horiz_rounded,
      'Review' => Icons.receipt_long_rounded,
      'Change' => Icons.edit_rounded,
      'Confirm' => Icons.send_rounded,
      'Retry' => Icons.replay_rounded,
      _ => Icons.check_rounded,
    };
    return PressScale(
      pressedScale: .89,
      softTilt: true,
      scrollAxis: Axis.vertical,
      curve: Curves.easeInOutSine,
      releaseCurve: Curves.easeInOutSine,
      duration: const Duration(milliseconds: 330),
      releaseDuration: const Duration(milliseconds: 530),
      minTapProgress: .43,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: secondary
                  ? [
                      colors.secondaryContainer.withValues(alpha: .47),
                      Color.lerp(
                        colors.secondaryContainer,
                        colors.surface,
                        .18,
                      )!.withValues(alpha: .37),
                    ]
                  : [
                      colors.primary.withValues(alpha: .72),
                      Color.lerp(
                        colors.primary,
                        colors.tertiary,
                        .22,
                      )!.withValues(alpha: .61),
                    ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ink.withValues(alpha: .09)),
          ),
          child: InkWell(
            onTap: _busy || key == 'Saikyo' ? null : action,
            borderRadius: BorderRadius.circular(18),
            splashFactory: NoSplash.splashFactory,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Stack(
                key: ValueKey('wallet_action_$key'),
                alignment: Alignment.center,
                children: [
                  AnimatedOpacity(
                    key: ValueKey('wallet_label_$key'),
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeInOutSine,
                    opacity: key == 'Refresh' && _refreshing ? 0 : 1,
                    child: ExcludeSemantics(
                      excluding: key == 'Refresh' && _refreshing,
                      child: Row(
                        key: ValueKey(key),
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: ink.withValues(alpha: .09),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: key == 'Saikyo'
                                  ? CustomPaint(
                                      size: const Size.square(17),
                                      painter: _ExchangeMark(ink),
                                    )
                                  : Icon(icon, size: 17, color: ink),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: key == 'Capture' || key == 'Confirm'
                                ? AnimatedSize(
                                    duration: const Duration(milliseconds: 440),
                                    curve: Curves.easeInOutSine,
                                    alignment: Alignment.centerLeft,
                                    child: _fadeText(
                                      label!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(
                                            color: ink.withValues(alpha: .83),
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  )
                                : TiltLabel(
                                    stable: true,
                                    child: Text(
                                      (label ?? _t(key)).replaceAll(
                                        'TON',
                                        _symbol,
                                      ),
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(
                                            color: colors.readableInk(
                                              ink.withValues(alpha: .81),
                                              secondary
                                                  ? colors.secondaryContainer
                                                        .withValues(alpha: .43)
                                                  : colors.primary.withValues(
                                                      alpha: .67,
                                                    ),
                                            ),
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                          ),
                          if (key != 'Copy' && key != 'Saikyo')
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 19,
                              color: ink,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (key == 'Refresh')
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 400),
                        switchInCurve: Curves.easeInOutSine,
                        switchOutCurve: Curves.easeInOutSine,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: ScaleTransition(
                            scale: Tween(
                              begin: .78,
                              end: 1.0,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: _refreshing
                            ? SizedBox(
                                key: const ValueKey('balance_spinner'),
                                height: 32,
                                width: double.infinity,
                                child: Center(
                                  child: RotationTransition(
                                    turns: _spin,
                                    child: SizedBox.square(
                                      dimension: 22,
                                      child: CircularProgressIndicator(
                                        semanticsLabel: _t('Refreshing'),
                                        value: .74,
                                        strokeWidth: 2.4,
                                        color: ink,
                                        strokeCap: StrokeCap.round,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _switchCurrency() {
    if (!_allowSwitch) return;
    _tooLong.remove('Value');
    FocusScope.of(context).unfocus();
    _amount.clear();
    setState(() {
      _usdt = !_usdt;
      _balance = _balances[_usdt];
      _error = _tooLong.isEmpty ? null : 'tonTooLong';
    });
    if (widget.action == TonAction.settings) {
      unawaited(globalPrefs.setBool(_assetPreference, _usdt));
    }
    if (_step == _Step.home) {
      // Keep at most one follow-up read. A late reply belongs to its original asset.
      if (_busy) {
        _refreshAgain = true;
      } else {
        unawaited(_run(_refresh));
      }
    }
  }

  _Step _afterBackup = _Step.pin;

  Future<void> _reveal() async {
    final origin = _step;
    final code = origin == _Step.home ? '' : _pin.text;
    _pin.clear();
    FocusScope.of(context).unfocus();
    final phrase = await _service.vault.recovery(code);
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.inactive) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (!mounted ||
        _step != origin ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      throw const WalletError('tonUnlock');
    }
    _afterBackup = origin;
    _phrase = phrase;
    _go(_Step.backup);
  }

  Widget _panel(List<Widget> children) => Card.filled(
    margin: EdgeInsets.zero,
    color: Theme.of(
      context,
    ).colorScheme.surfaceContainerLowest.withValues(alpha: .55),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: children,
      ),
    ),
  );

  Widget _statusPanel() => AnimatedSize(
    alignment: Alignment.topLeft,
    duration: const Duration(milliseconds: 540),
    curve: Curves.easeInOutSine,
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 520),
      switchInCurve: const Interval(.26, 1, curve: Curves.easeInOutSine),
      switchOutCurve: Curves.easeInOutSine,
      reverseDuration: const Duration(milliseconds: 260),
      layoutBuilder: (current, old) => Stack(
        alignment: Alignment.topLeft,
        children: [
          for (final item in old)
            Positioned(top: 0, left: 0, right: 0,
              child: ExcludeSemantics(child: IgnorePointer(child: item))),
          ?current,
        ],
      ),
      child: _status == null ? const SizedBox.shrink() : Semantics(
        key: ValueKey((_status, _details)),
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TiltLabel(stable: true, child: Text(Translations.t(_status!, context))),
            if (_details != null) ...[
              const SizedBox(height: 8),
              Text(_details!, textDirection: TextDirection.ltr),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _statusAction(bool visible, Widget button) => AnimatedSize(
    duration: const Duration(milliseconds: 450),
    curve: Curves.easeInOutSine,
    alignment: Alignment.topCenter,
    child: IgnorePointer(
      ignoring: !visible,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        switchInCurve: Curves.easeInOutSine,
        switchOutCurve: Curves.easeInOutSine,
        child: visible ? button : const SizedBox.shrink(),
      ),
    ),
  );

  List<Widget> _statusActions() => [
          _statusAction(_step == _Step.home || _pending,
            _button('Refresh', () => _run(_manualRefresh), secondary: true,
              label: _step == _Step.receipt ? _t('CheckStatus') : null)),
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
          _statusAction(_status == 'tonExpired',
            _button(
              'Dismiss',
              () => _run(() async {
                if (await _service.canDismiss()) {
                  await _service.vault.savePending(null);
                  if (!mounted) return;
                  _pending = false;
                  _status = null;
                  _details = null;
                  if (_step == _Step.receipt) {
                    Navigator.of(context).pop();
                    return;
                  }
                }
                await _refresh();
              }),
              secondary: true,
            )),
  ];

  List<Widget> _content() {
    final theme = Theme.of(context);
    if (!_ready && _step != _Step.restore) {
      return [
        if (_busy)
          const SizedBox(height: 48, child: Center(child: SizedBox.square(
            dimension: 19, child: CircularProgressIndicator(strokeWidth: 2),
          )))
        else
          _button('Retry', () => _run(_open)),
        if (_canRestore && !_busy)
          _button('Restore', () => _go(_Step.restore), secondary: true),
      ];
    }
    switch (_step) {
      case _Step.start:
        return [];
      case _Step.pin:
        return [
          Text(_t('PinHint')),
          _field('AppPin', _pin, secret: true),
          _button('Reveal', () => _run(_reveal)),
          if (_error == 'tonPinChanged')
            _button(
              'PinRebind',
              () => _run(_service.vault.rebindPin),
              secondary: true,
            ),
        ];
      case _Step.backup:
        final words = _phrase!.split(' ');
        return [
          Text(_t('Backup')),
          ExcludeSemantics(
            child: Opacity(
              opacity: _inactive && !_captureOpen ? 0 : 1,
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
          ),
          Text(_t('CaptureRisk')),
          _button(
            'Capture',
            () => _run(_allowCapture),
            secondary: true,
            label: _t(_captureOpen ? 'CaptureStop' : 'Capture'),
          ),
          _button('Saved', () => _go(_Step.home)),
        ];
      case _Step.restore:
        return [
          Text(_t(_service.vault.version == 5 ? 'RestoreHintV5' : 'RestoreHint')),
          _field('Phrase', _words, secret: true),
          Text(_t('PasswordHint')),
          _field('Pass', _password, secret: true),
          _field('Repeat', _repeat, secret: true),
          _button('Open', () => _run(_create)),
        ];
      case _Step.receipt:
        return [
          _statusPanel(),
          if (!_otherPending) ..._statusActions(),
        ];
      case _Step.home:
        return [
          _panel([
            Text(_service.vault.version == 5 ? _t('Funds').replaceAll('V4R2', 'V5R1') : _t('Funds')),
            _fadeText(
              _balance == null
                  ? '—'
                  : _usdt
                  ? '${formatTon(_balance!, decimals: 6)} USDT'
                  : '${formatGramBalance(_balance!)} GRAM',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurface,
              ),
            ),
            Text(_address, textDirection: TextDirection.ltr),
          ]),
          _statusPanel(),
          if (_device) ...[
            _button(
              'ShowWords',
              () => _run(() async {
                final protected = await PinService.hasPin();
                if (!mounted || _step != _Step.home) return;
                if (protected) {
                  _go(_Step.pin);
                } else {
                  await _reveal();
                }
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
          ..._statusActions(),
        ];
      case _Step.receive:
        return [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedCrossFade(
                firstChild: Text(_t('ReceiveHint')),
                secondChild: Text(_t('UsdtReceive')),
                crossFadeState: _usdt
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: Duration(
                  milliseconds: MediaQuery.disableAnimationsOf(context)
                      ? 0
                      : 520,
                ),
                firstCurve: Curves.easeInOutSine,
                secondCurve: Curves.easeInOutSine,
                sizeCurve: Curves.easeInOutSine,
                alignment: Alignment.topLeft,
              ),
              _usdtNote(
                Text(
                  _t('TopUpServices'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ],
          ),
          Center(
            child: PressScale(
              key: const ValueKey('wallet_receive_qr'),
              pressedScale: .95,
              maxTiltAngle: .095,
              artworkPerspective: true,
              scrollAxis: Axis.vertical,
              curve: Curves.easeInOutSine,
              releaseCurve: Curves.easeInOutSine,
              duration: const Duration(milliseconds: 310),
              releaseDuration: const Duration(milliseconds: 570),
              child: RepaintBoundary(
                child: Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(33),
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: .42),
                      width: 1.4,
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        theme.colorScheme.primary.withValues(alpha: .22),
                        theme.colorScheme.tertiary.withValues(alpha: .06),
                      ],
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(25),
                    child: ColoredBox(
                      color: const Color(0xffdce0e6),
                      // Only the active URI can be scanned, even mid-transition.
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey(_receiveUri),
                        duration: Duration(
                          milliseconds: MediaQuery.disableAnimationsOf(context)
                              ? 0
                              : 1060,
                        ),
                        tween: Tween(begin: 0, end: 1),
                        curve: Curves.easeInOutSine,
                        builder: (_, value, child) {
                          final center = -2.3 + 4.6 * value;
                          return Transform.translate(
                            offset: Offset(
                              (_usdt ? 1 : -1) * 7 * (1 - value),
                              0,
                            ),
                            child: ShaderMask(
                              blendMode: BlendMode.dstIn,
                              shaderCallback: (rect) => LinearGradient(
                                begin: Alignment(center - 1.1, -.3),
                                end: Alignment(center + 1.1, .3),
                                colors: const [
                                  Colors.white,
                                  Color(0xeaffffff),
                                  Color(0xbaffffff),
                                  Color(0x60ffffff),
                                ],
                                stops: const [0, .38, .72, 1],
                              ).createShader(rect),
                              child: child,
                            ),
                          );
                        },
                        child: QrImageView(
                          data: _receiveUri,
                          semanticsLabel: _receiveUri,
                          size: 232,
                          padding: const EdgeInsets.all(24),
                          backgroundColor: const Color(0xffdce0e6),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Text(_address, textDirection: TextDirection.ltr),
          _button('Copy', () async {
            try {
              await Clipboard.setData(ClipboardData(text: _address));
            } catch (_) {
              if (mounted) setState(() => _error = 'tonFailure');
            }
          }),
          _button('Saikyo', () {}, label: 'С помощью saikyo • скоро'),
        ];
      case _Step.send:
        return [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_t('SendHint')),
              _usdtNote(
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(_t(_supportsGasless ? 'GaslessHint' : 'Gas')),
                ),
              ),
            ],
          ),
          _field('Recipient', _to),
          _field('Value', _amount, decimal: true),
          _field('Comment', _memo),
          _button('Review', () => _run(_prepare)),
          _button('Saikyo', () {}, label: 'С помощью saikyo • скоро'),
        ];
      case _Step.confirm:
        final quote = _quote!;
        final transfer = quote.order.transfer;
        return [
          _panel([
            Text("${_t('Recipient')} • TON", style: theme.textTheme.labelLarge),
            Text(transfer.recipient.address, textDirection: TextDirection.ltr),
            Text(transfer.label, style: theme.textTheme.headlineSmall),
            if (transfer.memo.isNotEmpty) ...[
              Text(_t('Comment')),
              Text(transfer.memo),
            ],
            if (quote.order.gasless != null) ...[
              Text(_t('GaslessHint')),
              Text(_t('GaslessRelay')),
              Text(quote.order.gasless!.relay, textDirection: TextDirection.ltr),
              Text('${_t('NetworkFee')}: ${formatTon(quote.fee, decimals: 6)} USDT'),
              Text('${_t('Total')}: ${formatTon(quote.fee + transfer.amount, decimals: 6)} USDT'),
            ] else ...[
            if (_usdt) Text(_t('Gas')),
            Text('${_t('NetworkFee')} ≈ ${formatTon(quote.fee)} TON'),
            Text(
              '${_t('Total')} ≈ ${_usdt ? '${transfer.label} + ' : ''}${formatTon(quote.fee + transfer.attached)} TON',
            ),
            ],
          ]),
          Text(_t('Warning')),
          if (_transferPin) _field('AppPin', _pin, secret: true),
          if (!_device) _field('Pass', _password, secret: true),
          _button('Confirm', () => _run(_send), label: _busy ? _t('Signing') : _t(quote.order.gasless != null ? 'GaslessConfirm' : _usdt ? 'UsdtConfirm' : 'Confirm')),
          _button('Change', _back, secondary: true),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final root =
        _step == _Step.receipt ||
        _step == _Step.home ||
        _step == _Step.start ||
        (_step == _Step.receive && widget.action == TonAction.receive) ||
        (_step == _Step.send && widget.action == TonAction.send);
    return PopScope(
      canPop: root && (!_busy || _step == _Step.receipt),
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy && !root) _back();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          titleSpacing: 0,
          title: _fadeText(
            _step == _Step.receipt ? _t('Withdrawal') : _step == _Step.home
                ? _t('Settings')
                : _usdt
                ? 'USDT · TON'
                : 'TON · Mainnet',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          leading: PressScale(
            pressedScale: .66,
            minTapProgress: .72,
            enableTilt: true,
            maxTiltAngle: .23,
            releaseDuration: const Duration(milliseconds: 530),
            softTilt: true,
            child: BackButton(
              onPressed: _busy && _step != _Step.receipt
                  ? null
                  : root
                  ? () => Navigator.maybePop(context)
                  : _back,
            ),
          ),
          actions: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 440),
              switchInCurve: Curves.easeInOutSine,
              switchOutCurve: Curves.easeInOutSine,
              layoutBuilder: (active, old) => Stack(
                alignment: Alignment.centerRight,
                children: [
                  if (old.isNotEmpty) IgnorePointer(child: old.last),
                  ?active,
                ],
              ),
              child:
                  _ready &&
                      const [
                        _Step.home,
                        _Step.send,
                        _Step.receive,
                      ].contains(_step)
                  ? Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: PressScale(
                        key: const ValueKey('wallet_asset_switch'),
                        repeatGuard: Duration.zero,
                        pressedScale: .84,
                        softTilt: true,
                        minTapProgress: .55,
                        child: Material(
                          color: Theme.of(
                            context,
                          ).colorScheme.primaryContainer.withValues(alpha: .48),
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            onTap: _allowSwitch ? _switchCurrency : null,
                            splashFactory: NoSplash.splashFactory,
                            overlayColor: const WidgetStatePropertyAll(
                              Colors.transparent,
                            ),
                            borderRadius: BorderRadius.circular(18),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.swap_horiz_rounded,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onPrimaryContainer,
                                    size: 19,
                                  ),
                                  const SizedBox(width: 6),
                                  SizedBox(
                                    width: 44,
                                    child: TiltLabel(
                                      child: _fadeText(
                                        _usdt ? 'TON' : 'USDT',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onPrimaryContainer,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox(width: 92),
            ),
          ],
        ),
        body: SafeArea(
          child: TweenAnimationBuilder<double>(
            key: ValueKey(_step),
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context)
                  ? 0
                  : _step == _Step.confirm
                  ? 620
                  : 650,
            ),
            curve: Curves.easeInOutSine,
            tween: Tween(begin: 0, end: 1),
            builder: (_, value, child) => Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, 13 * (1 - value)),
                child: child,
              ),
            ),
            child: ListView(
              key: PageStorageKey(_step),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children:
                  [
                        ..._content(),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 360),
                          alignment: Alignment.topLeft,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            child: _error == null
                                ? const SizedBox.shrink()
                                : Semantics(
                                    key: ValueKey(_error),
                                    liveRegion: true,
                                    child: Text(
                                      Translations.t(_error!, context),
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        SizedBox(key: _errorAnchor, height: 1),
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

class _ExchangeMark extends CustomPainter {
  const _ExchangeMark(this.ink);
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(15, 3)
      ..lineTo(7, 3)
      ..quadraticBezierTo(2, 3, 2, 8)
      ..lineTo(10, 8)
      ..lineTo(7, 5.4);
    final pen = Paint()
      ..color = ink
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, pen);
    canvas.save();
    canvas.translate(size.width, size.height);
    canvas.scale(-1, -1);
    canvas.drawPath(path, pen..color = ink.withValues(alpha: .70));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ExchangeMark old) => ink != old.ink;
}
