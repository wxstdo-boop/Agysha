import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import '../l10n/translations.dart';
import 'ton_wallet_screen.dart';
import '../services/ton_service.dart';
import '../services/prefs.dart';
import '../services/background_update_check.dart' show scheduleWalletReceipts;
import '../services/wallet_receipts.dart';
import '../services/ton_wallet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/wallet_api_service.dart';
import '../widgets/smooth_typing.dart';
import '../widgets/rename_item_dialog.dart';
import '../utils/design_tokens.dart';
import '../utils/page_transitions.dart' show RouteSurface;
import '../utils/name_text.dart';
import '../utils/italic_controller.dart';
import '../utils/snackbar.dart';
import '../widgets/bank_directory.dart';
import '../widgets/wallet_help.dart';
import '../widgets/wallet_card.dart';
import '../widgets/wallet_version_switch.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../widgets/smooth_tooltip.dart' show BackButtonTooltip;

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  Timer? _timer;
  Timer? _hintTimer;
  late final _hintExit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1440),
  );

  // Both hints share a timeline, including when a lazy list mounts one late.
  // Fade the text before reclaiming its space so no line is cut in half.
  Widget _temporaryHint({required Widget child}) => AnimatedBuilder(
    animation: _hintExit,
    child: RepaintBoundary(child: child),
    builder: (_, child) {
      final t = _hintExit.value;
      if (t == 1) return const SizedBox.shrink();
      final opacity = 1 - Curves.easeInOutSine.transform((t / .46).clamp(0, 1));
      final height = 1 - Curves.easeInOutSine.transform(
        ((t - .22) / .78).clamp(0, 1),
      );
      return ClipRect(child: Align(
        alignment: Alignment.topCenter,
        heightFactor: height,
        child: ExcludeSemantics(
          excluding: opacity == 0,
          child: Opacity(opacity: opacity, child: child),
        ),
      ));
    },
  );
  final _banks = BankDirectoryController();
  final _apiTon = TonCenter();
  final _vaultV4 = WalletVault();
  final _vaultV5 = WalletVault(version: 5);
  static const _concealedKey = 'wallet_balance_concealed';
  bool _concealed = false;

  void _toggleConcealment() {
    if (_switchingWallet || _dialog || !mounted) return;
    setState(() => _concealed = !_concealed);
    unawaited(globalPrefs.setBool(_concealedKey, _concealed));
  }

  Widget _privateAmount(Widget amount) => TweenAnimationBuilder<double>(
    tween: Tween(end: _concealed ? 1 : 0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 720),
    curve: Curves.easeInOutSine,
    child: ExcludeSemantics(excluding: _concealed, child: amount),
    builder: (context, t, child) => Stack(
      alignment: Alignment.centerLeft,
      children: [
        Opacity(opacity: (1 - t * 1.7).clamp(0, 1), child: child),
        Positioned.fill(
          child: Opacity(
            opacity: (t * 1.7 - .7).clamp(0, 1),
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text('******', semanticsLabel: 'Баланс скрыт',
                style: Theme.of(context).textTheme.headlineMedium),
            ),
          ),
        ),
      ],
    ),
  );

  static const _versionKey = 'wallet_selected_ton_version';
  static const _enableV5Preview = bool.fromEnvironment(
    'AGYSHA_V5_PREVIEW', defaultValue: true,
  );
  int _walletVersion = 4;
  int? _switchTarget;
  bool get _switchingWallet => _switchTarget != null;
  late final _accountFade = AnimationController(vsync: this, value: 1);
  WalletVault get _vault => _walletVersion == 5 ? _vaultV5 : _vaultV4;

  // Screen-local, public display data only. Never reuse a quote or a signing
  // decision. An imported account can have the same version but a new address.
  final _views = <String, ({
    BigInt? amount, int? rate, List<WalletActivity>? rows, int? next,
    DateTime? refreshed,
  })>{};
  DateTime? _refreshed;

  Future<void> _switchWalletVersion(int version) async {
    if (_dialog || _switchingWallet || version == _walletVersion) return;
    if (!_enableV5Preview) {
      _toast(context, 'V5 пока не подключён');
      return;
    }
    setState(() => _switchTarget = version);
    final hidden = _accountFade.animateTo(0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeInOutSine,
    );
    try {
      final target = version == 5 ? _vaultV5 : _vaultV4;
      // Browsing another version is safe. Signing and changing the key
      // still check both journals under the existing service lock.
      final targetPending = await target.pending() != null;
      final wallet = await target.openOrCreate();
      final address = target.addressFor(wallet).address;
      final device = await target.isDevice();
      final title = await target.name(address);
      if (!mounted || _dialog) return;
      await hidden;
      if (!mounted || _dialog) return;
      final old = _owner;
      if (old != null) {
        _views[old] = (amount: _usdt, rate: _rate, rows: _activity,
          next: _nextHistory, refreshed: _refreshed);
      }
      final view = _views.remove(address);
      _reservedHistoryHeight = view?.rows == null
          ? _historyBox.currentContext?.size?.height
          : null;
      ++_revisionTon;
      _retryBalance?.cancel();
      setState(() {
        _walletVersion = version;
        _pending = targetPending;
        _owner = address;
        _device = device;
        _title = title;
        _usdt = view?.amount;
        _rate = view?.rate;
        _refreshed = view?.refreshed;
        _balanceError = null;
        _activity = view?.rows;
        _historyFailed = false;
        _nextHistory = view?.next;
        _loadingOlder = false;
        _olderFailed = false;
        _historyEpoch++;
      });
      _revealAccount();
      final stamp = view?.refreshed;
      if (stamp == null || view?.rows == null || view?.amount == null ||
          DateTime.now().difference(stamp).inSeconds >= 30) {
        unawaited(_syncTon());
      } else {
        unawaited(_receipts(address, view!.rows!));
      }
      await globalPrefs.setInt(_versionKey, version);
    } catch (e) {
      if (mounted) _toast(context, Translations.t(e is WalletError ? e.message : 'tonStorage', context));
    } finally {
      if (mounted) {
        if (_walletVersion != version) _revealAccount();
        setState(() => _switchTarget = null);
      }
    }
  }

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  final _historyBox = GlobalKey();
  double? _reservedHistoryHeight;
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
  Future<void> _updateQuota() async {
    try {
      await _vault.reportedCount();
    } on WalletError {
      // Creation still enforces the quota independently.
    } on PlatformException {
      // Retry the report on the next visit.
    }
  }

  Future<void> _rename() async {
    final address = _owner;
    if (address == null || _dialog || _switchingWallet) return;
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
    final vault = _vault;
    var readingNetwork = false;
    try {
      final wallet = await vault.openOrCreate();
      final device = await vault.isDevice();
      final pending = await vault.pending() != null;
      if (!mounted || revision != _revisionTon) return;
      final address = vault.addressFor(wallet).address;
      final title = address == _owner ? _title : await vault.name(address);
      if (!mounted || revision != _revisionTon) return;
      unawaited(_updateQuota());
      setState(() {
        if (_owner != address) {
          _title = title;
          _refreshed = null;
          _views.clear();
          _reservedHistoryHeight = null;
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
        if (_activity == null) _historyFailed = false;
        _owner = address;
        _device = device;
      });
      readingNetwork = true;
      final price = _apiTon.displayRate();
      final balance = _apiTon.usdt(address);
      unawaited(_loadActivity(address, revision));
      final amount = (await balance).balance;
      if (!mounted || revision != _revisionTon) return;
      if (_usdt == null) setState(() => _usdt = amount);
      final rate = await price ?? _apiTon.recentRubKopecks;
      if (!mounted || revision != _revisionTon) return;
      setState(() {
        _usdt = amount;
        _rate = rate ?? _rate;
        _refreshed = DateTime.now();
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

  String? _watching;
  Future<void> _receipts(String address, List<WalletActivity> rows) async {
    try {
      if (_watching != address) {
        await _vault.watchReceipts(address);
        await scheduleWalletReceipts();
        if (!mounted || _owner != address) return;
        _watching = address;
      }
    } catch (_) {
      /* The foreground check also works without WorkManager. */
    }
    if (!mounted || _owner != address) return;
    try {
      await syncReceipts(address, rows);
    } catch (_) {
      /* Retry on the next sync. */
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
          if (keep) ...old.skip(overlap).where((row) => !ids.contains(row.id)),
        ].take(WalletHistoryPager.limit).toList(growable: false);
        _nextHistory = _activity!.length >= WalletHistoryPager.limit ? null
            : keep && _nextHistory != null
            ? math.max(page.next!, _nextHistory!)
            : page.next;
        _historyEpoch++;
        _loadingOlder = false;
        _olderFailed = false;
        _historyFailed = false;
      });
      unawaited(_receipts(address, page.items));
    } catch (_) {
      if (mounted && revision == _revisionTon && _activity == null) {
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
        _activity = [...rows, ...page.items.where((row) => ids.add(row.id))]
            .take(WalletHistoryPager.limit).toList(growable: false);
        _nextHistory = _activity!.length >= WalletHistoryPager.limit ? null : page.next;
      });
    } catch (_) {
      if (mounted && epoch == _historyEpoch) {
        setState(() => _olderFailed = true);
      }
    } finally {
      if (mounted && epoch == _historyEpoch) {
        setState(() => _loadingOlder = false);
      }
    }
  }

  String _when(int stamp) {
    final time = DateTime.fromMillisecondsSinceEpoch(stamp * 1000);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.day)}.${two(time.month)}.${time.year} · ${two(time.hour)}:${two(time.minute)}';
  }

  Widget _transferMark(IconData icon, Color ink) => Container(
    width: 34,
    height: 34,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      color: ink.withValues(alpha: .095),
      border: Border.all(color: ink.withValues(alpha: .16)),
    ),
    child: Icon(icon, size: 20, color: ink.withValues(alpha: .73)),
  );

  Widget _recent(ThemeData theme) {
    final items = _activity;
    final count = (items?.length ?? 0) + (_pending ? 1 : 0);
    final pending = _pending;
    Widget row(int index) {
      if (pending && index == 0) {
        return GestureDetector(
          onTap: () => _crypto(TonAction.send),
          child: const ListTile(
            leading: Icon(Icons.schedule_rounded),
            title: TiltLabel(child: Text('Проверить отправку')),
            subtitle: TiltLabel(child: Text('Ожидает проверки в сети')),
          ),
        );
      }
      final item = items![index - (pending ? 1 : 0)];
      return Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              _transferMark(
                !item.success
                    ? Icons.report_gmailerrorred_rounded
                    : !item.finalised
                    ? Icons.hourglass_top_rounded
                    : item.asset == 'USDT'
                    ? (item.incoming
                          ? Icons.savings_outlined
                          : Icons.send_rounded)
                    : (item.incoming
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded),
                !item.success
                    ? theme.colorScheme.error
                    : !item.finalised
                    ? theme.colorScheme.onSurfaceVariant
                    : item.incoming
                    ? theme.colorScheme.primary
                    : theme.colorScheme.tertiary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TiltLabel(
                      stable: true,
                      child: Text(
                        !item.success
                            ? 'Не выполнено'
                            : !item.finalised
                            ? 'В обработке'
                            : item.incoming
                            ? 'Получено'
                            : 'Отправлено',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(height: 1.22),
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: TiltLabel(
                        stable: true,
                        child: Text(
                          _when(item.timestamp),
                          style: theme.textTheme.bodySmall?.copyWith(height: 1.24),
                        ),
                      ),
                    ),
                    if (item.recipient.length > 10)
                      TiltLabel(
                        stable: true,
                        child: Text(
                          '${item.recipient.substring(0, 6)}…${item.recipient.substring(item.recipient.length - 2)}',
                          maxLines: 1,
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.24,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: TiltLabel(
                    stable: true,
                    child: Text(
                      "${!item.success || !item.finalised
                          ? ''
                          : item.incoming
                          ? '+'
                          : '−'}${item.amount} ${item.asset}",
                      textAlign: TextAlign.end,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: item.success && item.incoming && item.finalised
                            ? theme.colorScheme.primary
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final message = WalletHistoryTransition.status(
      hasOwner: _owner != null,
      received: items?.length,
      failed: _historyFailed,
      pending: pending,
      more: _nextHistory != null,
    );
    // Keep one size animation alive across accounts. Reset only the
    // switcher so another address's rows can never fade back into view.
    return WalletHistoryTransition(
      account: _owner,
      reservedHeight: items == null && !pending && !_historyFailed
          ? _reservedHistoryHeight : null,
      message: message,
      populated: count > 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null) TiltLabel(stable: true, child: Text(message)),
          if (count > 0)
            WalletHistoryPager(
              key: ValueKey(_owner),
              count: count,
              row: (index) => PressScale(
                pressedScale: .97,
                curve: Curves.easeInOutSine,
                releaseCurve: Curves.easeInOutSine,
                duration: const Duration(milliseconds: 470),
                releaseDuration: const Duration(milliseconds: 670),
                scrollAxis: Axis.vertical,
                child: row(index),
              ),
              more: _nextHistory == null ? null : _olderActivity,
            ),
          if (_nextHistory != null)
            Center(
              child: TextButton(
                onPressed: _loadingOlder ? null : _olderActivity,
                child: TiltLabel(
                  stable: true,
                  child: Text(
                    _loadingOlder
                        ? 'Загрузка…'
                        : _olderFailed
                        ? 'Повторить загрузку'
                        : 'Загрузить ещё',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _crypto(TonAction action) async {
    if (_dialog || _switchingWallet) return;
    _dialog = true;
    if (action == TonAction.settings) setState(() => _turns += .5);
    try {
      await showWalletCard(
        context,
        TonWalletScreen(
          action: action,
          usdt: action == TonAction.settings ? null : true,
          initialOwner: _owner,
          initialUsdt: _balanceError == null ? _usdt : null,
          service: TonService(_vault, _apiTon),
        ),
        protected: true,
      );
    } finally {
      if (mounted) setState(() => _dialog = false);
    }
    if (mounted) await _syncTon();
  }

  Widget _smoothValue(String value, TextStyle? style, {bool title = false}) => SizedBox(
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
          stable: true,
          child: title
              ? Text.rich(nameSpan(value, style ?? const TextStyle()), maxLines: 1)
              : Text(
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

  void _revealAccount() {
    _accountFade.animateTo(1,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero : const Duration(milliseconds: 420),
      curve: Curves.easeInOutSine,
    );
  }

  Widget _accountContent(Widget child, {bool history = false}) => FadeTransition(
    opacity: _accountFade,
    child: AnimatedOpacity(
      opacity: history || _owner != null || _balanceError != null ? 1 : 0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero : const Duration(milliseconds: 720),
      curve: Curves.easeInOutSine,
      child: IgnorePointer(ignoring: _switchingWallet, child: child),
    ),
  );

  // Only the account-specific fields disappear. Recreate their internal
  // counters at zero opacity so a previous balance can never fade back in.
  Widget _accountField(String field, Widget child) => _accountContent(
    KeyedSubtree(key: ValueKey((field, _owner)), child: child),
  );

  Widget _balanceCard(ThemeData theme) {
    // Transport failures retry in the background. Keep local storage and
    // account warnings visible without adding controls to the card.
    final warning = _owner == null ? _balanceError : null;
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
    final rubles = cents != null && cents.isValidInt ? cents.toInt() : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _accountField('name', _smoothValue(
                    _owner == null ? ' ' : (_title ?? 'Баланс кошелька'),
                    theme.textTheme.titleSmall,
                    title: true,
                  )),
                  TiltLabel(
                    stable: true,
                    child: Text('USDT / ₽', style: theme.textTheme.labelSmall),
                  ),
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
        _privateAmount(_accountField('usdt', _smoothValue(
          amount == null ? '— USDT' : "${formatTon(amount, decimals: 6)} USDT",
          theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
        ))),
        _privateAmount(DefaultTextStyle.merge(
          style: theme.textTheme.titleMedium?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
            fontWeight: FontWeight.w700,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _accountContent(AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 760),
                  curve: Curves.easeInOutSine,
                  alignment: Alignment.centerLeft,
                  child: KeyedSubtree(
                    key: ValueKey(_owner),
                    child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 660),
                    switchInCurve: const Interval(
                      .26,
                      1,
                      curve: Curves.easeInOutSine,
                    ),
                    switchOutCurve: const Interval(
                      .45,
                      1,
                      curve: Curves.easeInOutSine,
                    ),
                    layoutBuilder: (current, old) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        if (old.isNotEmpty)
                          Positioned(
                            left: 0,
                            child: ExcludeSemantics(child: old.last),
                          ),
                        ?current,
                      ],
                    ),
                    child: rubles == null
                        ? const TiltLabel(
                            key: ValueKey('missing_rubles'),
                            stable: true,
                            child: Text('—'),
                          )
                        : TweenAnimationBuilder<int>(
                            key: ValueKey(_owner),
                            tween: IntTween(begin: rubles, end: rubles),
                            duration: Duration(
                              milliseconds:
                                  MediaQuery.disableAnimationsOf(context)
                                  ? 0
                                  : 880,
                            ),
                            curve: Curves.easeInOutSine,
                            builder: (_, value, _) => Text(
                              '≈ ${_formatRub(value).replaceFirst(" ₽", "")}',
                              key: const ValueKey('rub_equivalent'),
                            ),
                          ),
                  ),
                ))),
                const TiltLabel(stable: true, child: Text(' / 50 000 ₽')),
              ],
            ),
          ),
        )),
        _accountField('deals', _owner == null
            ? const SizedBox(height: 48)
            : DailyDeals(owner: _owner!)),

        // Lay out the real reminder even before the local address resolves.
        // Its space is reserved while the card face is transparent.
        _accountContent(AnimatedSize(
          duration: const Duration(milliseconds: 620),
          curve: Curves.easeInOutSine,
          alignment: Alignment.topLeft,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            switchInCurve: Curves.easeInOutSine,
            switchOutCurve: Curves.easeInOutSine,
            child: TiltLabel(
              stable: true,
              key: ValueKey((warning, _owner == null || _device)),
              child: Text(
                Translations.t(
                  warning ?? (_owner == null || _device ? 'tonBackupNotice' : 'tonLegacy'),
                  context,
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: warning == null
                      ? theme.colorScheme.onPrimaryContainer.withValues(alpha: .68)
                      : null,
                ),
              ),
            ),
          ),
        )),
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
    if (_android && _enableV5Preview && globalPrefs.getInt(_versionKey) == 5) {
      _walletVersion = 5;
    }
    _concealed = globalPrefs.getBool(_concealedKey) ?? false;
    _hintTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        _hintExit.value = 1;
      } else {
        _hintExit.forward();
      }
    });

    _garlandController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 22500),
    );
    WidgetsBinding.instance.addObserver(this);
    didChangeAppLifecycleState(
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
    );
  }

  Animation<double>? _entrance;
  bool _started = false;

  void _onEntrance(AnimationStatus status) {
    if (!mounted || _started || status != AnimationStatus.completed) return;
    _started = true;
    _entrance?.removeStatusListener(_onEntrance);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_syncTon());
      unawaited(_banks.refresh());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _entrance?.removeStatusListener(_onEntrance);
      _entrance = ModalRoute.of(context)?.animation;
      _entrance?.addStatusListener(_onEntrance);
      _onEntrance(_entrance?.status ?? AnimationStatus.completed);
    }
    if (MediaQuery.disableAnimationsOf(context) ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      _garlandController.stop();
    } else if (!_garlandController.isAnimating) {
      _garlandController.repeat();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _retryBalance?.cancel();
    _hintTimer?.cancel();
    _hintExit.dispose();
    _entrance?.removeStatusListener(_onEntrance);
    _banks.dispose();
    _apiTon.close();
    _accountFade.dispose();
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
    final icon = switch (text) {
      String s when s.contains('QR') => Icons.qr_code_scanner_rounded,
      String s when s.contains('реестр') => Icons.account_balance_rounded,
      String s when s.contains('Платёж создан') => Icons.receipt_long_rounded,
      String s when s.contains('Заявка') => Icons.outgoing_mail,
      String s when s.contains('не подтвердил') => Icons.gpp_bad_rounded,
      String s when s.contains('приложение банка') =>
        Icons.open_in_new_off_rounded,
      String s when s.contains('вывод') || s.contains('Вывод') =>
        Icons.money_off_rounded,
      String s when s.contains('СБП') => Icons.link_off_rounded,
      _ => Icons.account_balance_wallet_outlined,
    };
    showBeautifulSnackBar(target, message: text, icon: icon);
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
                    smoothCursor: true,
                    builder: (style) => TextFormField(
                      showCursor: !SmoothTyping.animatedCaret(sheetContext),
                      selectionControls: SmoothTyping.balls(context),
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
                    smoothCursor: true,
                    builder: (style) => TextFormField(
                      showCursor: !SmoothTyping.animatedCaret(sheetContext),
                      selectionControls: SmoothTyping.balls(context),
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
                    smoothCursor: true,
                    builder: (style) => TextFormField(
                      showCursor: !SmoothTyping.animatedCaret(sheetContext),
                      selectionControls: SmoothTyping.balls(context),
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
            color: theme.colorScheme.surfaceContainerHigh.withValues(
              alpha: .39,
            ),
            border: Border.all(
              color: theme.colorScheme.onSurface.withValues(alpha: .075),
            ),
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Opacity(opacity: icon == Icons.help_outline_rounded ? .61 : 1, child: Icon(icon, size: 24)),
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
    return RouteSurface(color: wine, child: Scaffold(
      backgroundColor: wine,
      appBar: AppBar(
        backgroundColor: wine,

        leading: const BackButtonTooltip(),
        centerTitle: true,
        title: WalletVersionSwitch(
          version: _switchTarget ?? _walletVersion,
          enabled: _android && !_dialog && !_switchingWallet,
          onChanged: _switchWalletVersion,
        ),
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
            IgnorePointer(
              ignoring: _switchingWallet,
              child: WalletFlipCard(
              onShake: _toggleConcealment,
              accountFade: _accountFade,
              owner: _owner,
              garland: _garlandController,
              front: RepaintBoundary(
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
                        Color.lerp(
                          theme.colorScheme.primaryContainer,
                          const Color(0xffadb7c9),
                          .22,
                        )!,
                        theme.colorScheme.primaryContainer,
                        Color.lerp(
                          theme.colorScheme.secondaryContainer,
                          Colors.white,
                          .105,
                        )!,
                        theme.colorScheme.secondaryContainer,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(Radii.lg),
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
                        _privateAmount(TweenAnimationBuilder<double>(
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
                        )),
                        const SizedBox(height: Spacing.sm),
                        _privateAmount(Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(Radii.pill),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween<double>(
                                    begin: 0,
                                    end: (balanceCents ?? 0) / _maxBalanceCents,
                                  ),
                                  duration: const Duration(milliseconds: 680),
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
                                key: ValueKey((balanceCents, _maxBalanceCents)),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        )),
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
            )),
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
                      onTap: _sbpConfigured
                          ? _checkSbp
                          : () => _toast(
                              context,
                              'Сканирование QR пока недоступно',
                            ),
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
                                          : 'Сканировать QR для оплаты',
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSecondaryContainer
                                                .withValues(alpha: .80),
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                  TiltLabel(
                                    child: Text(
                                      _sbpConfigured
                                          ? 'Оплата в приложении банка'
                                          : 'Скоро',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSecondaryContainer
                                                .withValues(alpha: _sbpConfigured ? 1 : .62),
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
                    TiltLabel(
                      stable: true,
                      child: Text(
                        'История операций',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: Spacing.sm),
                    if (_android)
                      KeyedSubtree(
                        key: _historyBox,
                        child: _accountContent(_recent(theme), history: true),
                      ),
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
                                    title: TiltLabel(
                                      stable: true,
                                      child: Text('Пока нет операций'),
                                    ),
                                    subtitle: TiltLabel(
                                      stable: true,
                                      child: Text(
                                        'Подтверждённые операции появятся здесь',
                                      ),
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
                                      leading: _transferMark(
                                        switch (type) {
                                          'topup' => Icons.add_card_rounded,
                                          'bot_topup' =>
                                            Icons.smart_toy_outlined,
                                          'payout' => Icons.outbox_rounded,
                                          _ =>
                                            incoming
                                                ? Icons.south_west_rounded
                                                : Icons.north_east_rounded,
                                        },
                                        incoming
                                            ? theme.colorScheme.primary
                                            : theme.colorScheme.tertiary,
                                      ),
                                      title: TiltLabel(
                                        stable: true,
                                        child: Text(title),
                                      ),
                                      subtitle: TiltLabel(
                                        stable: true,
                                        child: Text(
                                          transaction[incoming ? 'sender' : 'recipient']
                                                  ?.toString() ??
                                              transaction['status']
                                                  ?.toString() ??
                                              '',
                                        ),
                                      ),
                                      trailing: TiltLabel(
                                        stable: true,
                                        child: Text(
                                          '${incoming ? '+' : '−'}${_formatRub(amount.abs())}',
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                color: incoming
                                                    ? theme.colorScheme.primary
                                                    : theme
                                                          .colorScheme
                                                          .onSurface,
                                                fontWeight: FontWeight.w800,
                                              ),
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
                    _temporaryHint(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TiltLabel(
                          stable: true,
                          child: Text(
                            'Отдельная карта, до 15000₽, 5 отправителей в день и 50 в месяц, в один платёж. Оборот до 1 миллиона в месяц и 100k в день, не выводи сразу — будь холоден всегда.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              height: 1.35,
                              color: theme.colorScheme.onSurfaceVariant
                                  .withValues(alpha: .65),
                            ),
                          ),
                        ),
                      ),
                    ),
                    BankDirectorySection(controller: _banks),
                    const SizedBox(height: Spacing.lg),
                    TiltLabel(
                      stable: true,
                      child: Text(
                        'Powered by MetaMask Embedded Wallets🫶',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            _temporaryHint(
              child: const Padding(
                padding: EdgeInsets.only(top: Spacing.sm),
                child: _ServerNotice(),
              ),
            ),
          ],
        ),
      ),
    ));
  }
}

class _ServerNotice extends StatelessWidget {
  const _ServerNotice();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.onSurface.withValues(alpha: .10)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.dns_outlined, size: 20, color: cs.onSurface.withValues(alpha: .62)),
            const SizedBox(width: 10),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TiltLabel(stable: true, child: Text(
                  'Серверная часть приложения',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: cs.onSurface.withValues(alpha: .78),
                  ),
                )),
                const SizedBox(height: 4),
                TiltLabel(stable: true, child: Text(
                  'Agysha бесплатна и FOSS как приложение. Рублёвые '
                  'операции требуют отдельного лицензированного '
                  'провайдера и договора. Ключи не входят в APK.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurface.withValues(alpha: .68),
                  ),
                )),
              ],
            )),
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
    if (MediaQuery.disableAnimationsOf(context) ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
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

/// The horizontal gesture does not compete with pull-to-refresh.
class WalletHistoryPager extends StatefulWidget {
  static const limit = 30;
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
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = math.min(widget.count, WalletHistoryPager.limit);
    final height = 28 + MediaQuery.textScalerOf(context).scale(52);
    Widget page(int index) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = index * 5; i < math.min(index * 5 + 5, count); i++)
          SizedBox(height: height, child: widget.row(i)),
      ],
    );
    if (count <= 5) return page(0);
    final pageCount = (count + 4) ~/ 5;
    return SizedBox(
      height: 5 * height,
      child: PageView.builder(
        controller: _pages,
        itemCount: pageCount,
        onPageChanged: (index) {
          if (count < WalletHistoryPager.limit && index >= pageCount - 2 && index > 0) widget.more?.call();
        },
        itemBuilder: (_, index) => page(index),
      ),
    );
  }
}

/// Only the incoming page sets the target height. The old message fades
/// in place, without a second layout change at the end of the fade.
class WalletHistoryTransition extends StatelessWidget {
  const WalletHistoryTransition({
    super.key,
    required this.populated,
    this.account,
    this.reservedHeight,
    this.message,
    required this.child,
  });
  static String? status({
    required bool hasOwner,
    required int? received,
    required bool failed,
    required bool pending,
    required bool more,
  }) {
    if (!hasOwner || pending || more || (received ?? 0) > 0) return null;
    if (received == 0) return 'Переводов TON и USDT пока нет';
    return failed ? 'История временно недоступна' : 'Загружаем операции…';
  }

  final String? message;
  final bool populated;
  final String? account;
  final double? reservedHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedSize(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 760),
      alignment: Alignment.topCenter,
      curve: Curves.easeInOutSine,
      child: AnimatedSwitcher(
        key: ValueKey(account),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 720),
        reverseDuration: reduced
            ? Duration.zero
            : const Duration(milliseconds: 360),
        switchInCurve: const Interval(.34, 1, curve: Curves.easeInOutSine),
        switchOutCurve: Curves.easeInOutSine,
        layoutBuilder: (current, old) => Stack(
          alignment: Alignment.topLeft,
          children: [
            for (final outgoing in old)
              Positioned(
                key: outgoing.key,
                left: 0,
                right: 0,
                top: 0,
                child: IgnorePointer(child: ExcludeSemantics(child: outgoing)),
              ),
            ?current,
          ],
        ),
        child: ConstrainedBox(
          key: ValueKey((populated, message)),
          constraints: BoxConstraints(minHeight: reservedHeight ?? 0),
          child: Align(alignment: Alignment.topLeft, heightFactor: 1, child: child),
        ),
      ),
    );
  }
}
