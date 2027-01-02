import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:ton_dart/ton_dart.dart';

import 'ton_wallet.dart';
import 'ton_v5_capabilities.dart';
import 'ton_v5_quote_policy.dart';

typedef Account = ({BigInt balance, int seqno, bool deploy});
typedef Quote = ({TonOrder order, BigInt fee});

typedef WalletActivity = ({
  String id,
  // Address shown in history: sender for credits, destination for debits.
  String recipient,
  String asset,
  String amount,
  bool incoming,
  int timestamp,
  bool success,
  bool finalised,
});

/// Ориентировочный коридор курса USDT → ₽ для подписи баланса: 95–97 ₽,
/// расчёт ведём по середине — 96 ₽. Это не биржевая котировка, а понятный
/// пользователю ориентир рядом с живым курсом.
const int usdtReferenceRubRateLow = 95;
const int usdtReferenceRubRate = 96;
const int usdtReferenceRubRateHigh = 97;

/// Стоимость [microUsdt] в целых рублях по ориентировочному курсу [rate].
/// [microUsdt] — сумма в микро-USDT (1 USDT = 1 000 000).
int usdtRubles(BigInt microUsdt, {int rate = usdtReferenceRubRate}) =>
    ((microUsdt * BigInt.from(rate) + BigInt.from(500000)) ~/
            BigInt.from(1000000))
        .toInt();

class TonCenter {
  TonCenter([http.Client? client]) : _client = client ?? http.Client();
  final http.Client _client;
  void close() => _client.close();

  // Адрес и сумма остаются на устройстве. Получаем только публичный курс.
  int? _recentRate;
  int _validUntil = 0;

  // A transient failure must never extend the original quote's lifetime.
  int? get recentRubKopecks {
    final remaining =
        _validUntil - DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return remaining > 0 && remaining <= 960 ? _recentRate : null;
  }

  Future<int?> displayRate() async {
    final primary = await rubKopecks() ?? recentRubKopecks;
    if (primary != null) return primary;
    try {
      final reply = await _client
          .get(
            Uri.https('api.coinpaprika.com', '/v1/tickers/usdt-tether', {
              'quotes': 'RUB',
            }),
          )
          .timeout(const Duration(seconds: 5));
      if (reply.statusCode != 200) return null;
      final data = jsonDecode(reply.body);
      if (data['id'] != 'usdt-tether' || data['symbol'] != 'USDT') return null;
      final stamp =
          DateTime.parse(data['last_updated']).millisecondsSinceEpoch ~/ 1000;
      final age = DateTime.now().millisecondsSinceEpoch ~/ 1000 - stamp;
      final price = data['quotes']['RUB']['price'] as num;
      if (age < -60 || age > 900 || !price.isFinite || price < .01) return null;
      _validUntil = stamp + 900;
      _recentRate = (price * 100).round();
      return _recentRate;
    } catch (_) {
      return null;
    }
  }

  Future<int?> rubKopecks() async {
    try {
      final result = await _client
          .get(
            Uri.https('api.coingecko.com', '/api/v3/simple/price', {
              'ids': 'tether',
              'vs_currencies': 'rub',
              'include_last_updated_at': 'true',
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (result.statusCode != 200) return null;
      final data = jsonDecode(result.body)['tether'];
      final age =
          DateTime.now().millisecondsSinceEpoch ~/ 1000 -
          (data['last_updated_at'] as int);
      final rate = data['rub'] as num;
      if (age < -60 || age > 900 || !rate.isFinite || rate <= 0) return null;
      final resultKopecks = (rate * 100).round();
      if (resultKopecks <= 0) return null;
      _validUntil = (data['last_updated_at'] as int) + 900;
      _recentRate = resultKopecks;
      return resultKopecks;
    } catch (_) {
      return null;
    }
  }

  // Резервируем слот до ожидания, чтобы два одновременных обновления
  // не стартовали в одну миллисекунду. POST никогда не повторяется.
  DateTime? _lastCall;
  Future<void> _pace() async {
    final now = DateTime.now();
    final next = _lastCall?.add(const Duration(milliseconds: 1100));
    if (next == null ||
        !next.isAfter(now) ||
        next.difference(now).inSeconds > 10) {
      _lastCall = now;
      return;
    }
    _lastCall = next;
    await Future<void>.delayed(next.difference(now));
  }

  Future<dynamic> _request(
    String path,
    Map<String, dynamic> data, {
    bool post = false,
    bool v3 = false,
    bool crossCheck = false,
    bool retry = true,
  }) async {
    if (!crossCheck) await _pace();
    final uri = Uri.https(
      crossCheck ? 'tonapi.io' : 'toncenter.com',
      crossCheck
          ? '/v2/$path'
          : v3
          ? '/api/v3/$path'
          : '/api/v2/$path',
      post ? null : data.map((key, value) => MapEntry(key, value.toString())),
    );
    final request = http.Request(post ? 'POST' : 'GET', uri)
      ..followRedirects = false;
    if (post) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(data);
    }
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
      if (retry &&
          !post &&
          (response.statusCode == 429 || response.statusCode >= 500)) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        return await _request(
          path,
          data,
          v3: v3,
          crossCheck: crossCheck,
          retry: false,
        );
      }
      if (response.statusCode == 429) throw const WalletError('tonLimit');
      if (post &&
          (path == 'sendBocReturnHash' || path == 'gasless/send') &&
          response.statusCode >= 400 &&
          response.statusCode < 500 &&
          response.statusCode != 408) {
        throw const WalletError('tonRelayRejected');
      }
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (v3 || crossCheck) return decoded;
        if (decoded['ok'] == true) return decoded['result'];
      }
    } on WalletError {
      rethrow;
    } catch (_) {
      // Не выводим ответ, подписанный пакет или адреса в журнал.
    }
    throw const WalletError('tonNetwork');
  }

  // Используем только адреса участников и официальный master USDT.
  // Имена, ссылки и комментарии из произвольных токенов не отображаем.
  Future<List<WalletActivity>> activity(String owner) async =>
      (await activityPage(owner)).items;

  Future<({List<WalletActivity> items, int? next})> activityPage(
    String owner, {
    int offset = 0,
  }) async {
    final raw = TonAddress(owner).toRawAddress().toLowerCase();
    final master = TonAddress(usdtMaster).toRawAddress().toLowerCase();
    final data = await _request('actions', {
      'account': owner,
      'limit': 30,
      'offset': offset,
      'sort': 'desc',
    }, v3: true);
    final result = <WalletActivity>[];
    Future<String?>? verifiedWallet;
    for (final row in data['actions'] as List) {
      final token = row['type'] == 'jetton_transfer';
      if (!token && row['type'] != 'ton_transfer') continue;
      final details = row['details'];
      if (details is! Map) continue;
      if (token && details['asset'].toString().toLowerCase() != master) {
        continue;
      }
      // Reject spoofed receiver wallets even when token metadata says USDT.
      if (token && details['receiver'].toString().toLowerCase() == raw) {
        final dest = details['receiver_jetton_wallet']
            ?.toString()
            .toLowerCase();
        if (dest == null || !RegExp(r'^0:[a-f0-9]{64}$').hasMatch(dest)) {
          continue;
        }
        final contract = await (verifiedWallet ??= usdt(
          owner,
        ).then((v) => v.contract?.toRawAddress().toLowerCase()));
        if (dest != contract) continue;
      }
      final from = details[token ? 'sender' : 'source']
          .toString()
          .toLowerCase();
      final to = details[token ? 'receiver' : 'destination']
          .toString()
          .toLowerCase();
      if (from == to || (from != raw && to != raw)) continue;
      final units = BigInt.tryParse(
        details[token ? 'amount' : 'value'].toString(),
      );
      final stamp = row['end_utime'];
      final id = row['action_id'];
      if (units == null ||
          units <= BigInt.zero ||
          stamp is! int ||
          stamp <= 0 ||
          stamp > 8640000000000 ||
          id is! String ||
          row['success'] is! bool) {
        continue;
      }
      // Indexers may omit finality or report a pending trace. Hide dust
      // consistently in history only, without touching balances or receipts.
      if (units <= BigInt.from(token ? 5000 : gramDustNano)) {
        continue;
      }
      var recipient = '';
      try {
        recipient = TonAddress(to == raw ? from : to).toFriendly(bounceable: false).address;
      } catch (_) {
        // Keep the transfer visible even if the indexer omitted its address.
      }
      result.add((
        recipient: recipient,
        id: id,
        asset: token ? 'USDT' : 'TON',
        amount: formatTon(units, decimals: token ? 6 : 9),
        incoming: to == raw,
        timestamp: stamp,
        success: row['success'] as bool,
        finalised: row['finality'] == 'finalized',
      ));
    }
    final count = (data['actions'] as List).length;
    return (items: result, next: count == 30 ? offset + count : null);
  }

  // For display only. Transfer preparation always uses the account state and seqno.
  Future<BigInt> displayTonBalance(String address) async {
    final value = (await account(address)).balance;
    if (value != BigInt.zero) return value;
    final check = await _request('getAddressBalance', {'address': address});
    if (BigInt.tryParse(check.toString()) != BigInt.zero) {
      throw const WalletError('tonNetwork');
    }
    return value;
  }

  Future<BigInt> displayTonBalanceV5(String address) async {
    final value = (await accountV5(address)).balance;
    if (value != BigInt.zero) return value;
    final check = await _request('getAddressBalance', {'address': address});
    if (BigInt.tryParse(check.toString()) != BigInt.zero) throw const WalletError('tonNetwork');
    return value;
  }

  Future<TonGaslessCapabilities> gaslessConfig() => TonGaslessCapabilities.fetch(client: _client, chain: TonChainId.mainnet);
  static String _hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  Future<Object?> estimateGasless({required TonAddress owner, required List<int> publicKey, required Cell message}) => _request('gasless/estimate/${TonAddress(usdtMaster).toRawAddress()}', {
    'wallet_address': owner.toRawAddress(), 'wallet_public_key': _hex(publicKey),
    'messages': [{'boc': message.toHex()}], 'throw_error_if_not_enough_jettons': true,
  }, post: true, crossCheck: true);
  Future<void> broadcastGasless({required String bocHex, required List<int> publicKey}) async {
    final result = await _request('gasless/send', {'boc': bocHex, 'wallet_public_key': _hex(publicKey)}, post: true, crossCheck: true);
    if (result is! Map || result['protocol_name'] != 'gasless') throw const WalletError('tonUnknown');
  }

  Future<Account> account(String address) => _account(address, 'wallet v4 r2');

  Future<Account> accountV5(String address) => _account(address, 'wallet v5 r1');

  Future<Account> _account(String address, String walletType) async {
    final data = await _request('getWalletInformation', {'address': address});
    final deploy = data['account_state'] == 'uninitialized';
    final balance = BigInt.tryParse(data['balance'].toString());
    if (balance == null || balance.isNegative) {
      throw const WalletError('tonNetwork');
    }
    if (!deploy &&
        (data['account_state'] != 'active' ||
            data['wallet_type'] != walletType)) {
      throw const WalletError('tonState');
    }
    return (
      balance: balance,
      seqno: deploy ? 0 : data['seqno'] as int,
      deploy: deploy,
    );
  }

  Future<({BigInt balance, TonAddress? contract})> usdt(String owner) async {
    final data = await _request('jetton/wallets', {
      'jetton_address': usdtMaster,
      'owner_address': owner,
    }, v3: true);
    final rows = data['jetton_wallets'] as List;
    if (rows.isEmpty) return (balance: BigInt.zero, contract: null);
    if (rows.length != 1) throw const WalletError('tonJetton');
    final row = rows.single;
    if (TonAddress(row['owner']).toRawAddress().toLowerCase() !=
            TonAddress(owner).toRawAddress().toLowerCase() ||
        TonAddress(row['jetton']).toRawAddress().toLowerCase() !=
            TonAddress(usdtMaster).toRawAddress().toLowerCase()) {
      throw const WalletError('tonJetton');
    }
    final balance = BigInt.parse(row['balance'].toString());
    final contract = TonAddress(row['address']);
    if (balance.isNegative || contract.workchain.id != 0) {
      throw const WalletError('tonJetton');
    }
    return (balance: balance, contract: contract);
  }

  Future<TonAddress> checkUsdt(String owner, BigInt amount) async {
    final token = await usdt(owner);
    if (token.balance < amount || token.contract == null) {
      throw const WalletError('tonNoUsdt');
    }
    final other = await _request(
      'accounts/$owner/jettons/$usdtMaster',
      {},
      crossCheck: true,
    );
    if (other['jetton']['decimals'] != 6 ||
        other['jetton']['address'].toString().toLowerCase() !=
            TonAddress(usdtMaster).toRawAddress().toLowerCase() ||
        other['wallet_address']['address'].toString().toLowerCase() !=
            token.contract!.toRawAddress().toLowerCase() ||
        BigInt.parse(other['balance'].toString()) < amount) {
      throw const WalletError('tonJetton');
    }
    return token.contract!;
  }

  Future<BigInt> estimate(TonOrder order) async {
    final init = order.init;
    final result = await _request('estimateFee', {
      'address': order.address.address,
      'body': order.body(List.filled(64, 0)).toBase64(),
      if (init != null) ...{
        'init_code': init.code!.toBase64(),
        'init_data': init.data!.toBase64(),
      },
      'ignore_chksig': true,
    }, post: true);
    final fees = result['source_fees'];
    var total = BigInt.zero;
    for (final name in ['in_fwd_fee', 'storage_fee', 'gas_fee', 'fwd_fee']) {
      final value = BigInt.parse(fees[name].toString());
      if (value.isNegative) throw const WalletError('tonFee');
      total += value;
    }
    if (total == BigInt.zero) throw const WalletError('tonFee');
    return total;
  }

  Future<void> broadcast(String boc) async {
    final result = await _request('sendBocReturnHash', {
      'boc': boc,
    }, post: true);
    if (result['hash'] is! String) throw const WalletError('tonUnknown');
  }

  Future<bool> hasOutgoing(String address, String bodyHash) =>
      _hasOutgoing(address, bodyHash, null);

  Future<bool> hasGaslessOutgoing(
    String address,
    String bodyHash,
    String principalHash,
  ) => _hasOutgoing(address, bodyHash, principalHash);

  Future<bool> _hasOutgoing(
    String address,
    String bodyHash,
    String? principalHash,
  ) async {
    final transactions = await _request('getTransactions', {
      'address': address,
      'limit': 20,
    });
    if (transactions is! List) throw const WalletError('tonNetwork');
    return transactions.any(
      (tx) =>
          tx is Map && tx['in_msg'] is Map &&
          tx['in_msg']['body_hash'] == bodyHash &&
          tx['out_msgs'] is List &&
          (tx['out_msgs'] as List).any(
            (msg) =>
                msg is Map &&
                (principalHash == null || msg['body_hash'] == principalHash),
          ),
    );
  }
}

class TonService {
  TonService(this.vault, this.api);
  final WalletVault vault;
  final TonCenter api;
  static bool _sending = false;
  int get _now => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  void _checkBalance(Account account, BigInt cost) {
    if (account.balance < cost) throw const WalletError('tonBalance');
  }

  Future<Quote> prepare(WalletV4 wallet, Transfer transfer, {bool gasless = false}) async {
    // A failed V5 USDT quote must never fall back to spending native TON.
    if (gasless || (vault.version == 5 && transfer.usdt)) {
      return _prepareGasless(wallet, transfer);
    }
    final address = vault.addressFor(wallet).address;
    final state = await (vault.version == 5 ? api.accountV5(address) : api.account(address));
    if (transfer.usdt && state.balance < transfer.attached) {
      throw const WalletError('tonGasMissing');
    }
    _checkBalance(state, transfer.attached);
    final jetton = transfer.usdt
        ? await api.checkUsdt(address, transfer.amount)
        : null;
    final order = TonOrder(
      wallet,
      transfer,
      state.seqno,
      _now + 180,
      deploy: state.deploy,
      jetton: jetton,
      version: vault.version,
    );
    final fee = await api.estimate(order);
    _checkBalance(state, transfer.attached + fee);
    return (order: order, fee: fee);
  }

  Future<Quote> _prepareGasless(WalletV4 wallet, Transfer transfer) async {
    if (vault.version != 5 || !transfer.usdt || await vault.hasAnyPending()) {
      throw const WalletError('tonGaslessQuote');
    }
    try {
      final owner = vault.addressFor(wallet);
      final state = await api.accountV5(owner.address);
      final config = await api.gaslessConfig();
      if (!config.supportsUsdt || config.relayAddress == owner.toRawAddress().toLowerCase() ||
          config.relayAddress == transfer.recipient.toRawAddress().toLowerCase()) {
        throw const WalletError('tonGaslessQuote');
      }
      final jetton = await api.checkUsdt(owner.address, transfer.amount);
      final principal = transfer.messageBody(TonAddress(config.relayAddress));
      final estimate = await api.estimateGasless(owner: owner,
        publicKey: wallet.state!.publicKey.toBytes(),
        message: TonHelper.internal(destination: jetton, amount: transfer.attached,
          bounce: true, body: principal).serialize());
      final now = _now;
      final cap = BigInt.from(1000000);
      final review = GaslessUsdtReview.validate(
        estimate: estimate, config: config, owner: owner, verifiedUsdtWallet: jetton,
        approvedPrincipal: principal, approvedPrincipalNanoTon: transfer.attached,
        maximumFeeUsdt: transfer.amount < cap ? transfer.amount : cap,
        maximumFeeMessageNanoTon: jettonGas, now: now,
      );
      final verified = await api.checkUsdt(owner.address, transfer.amount + review.fee);
      if (verified.toRawAddress() != jetton.toRawAddress()) throw const WalletError('tonJetton');
      final expires = review.validUntil < now + 180 ? review.validUntil : now + 180;
      return (order: TonOrder(wallet, transfer, state.seqno, expires, deploy: state.deploy,
        jetton: jetton, version: 5, gasless: review), fee: review.fee);
    } on WalletError {
      rethrow;
    } catch (_) {
      throw const WalletError('tonGaslessQuote');
    }
  }

  Future<void> send(Quote quote, String password) async {
    if (_sending) throw const WalletError('tonBusy');
    _sending = true;
    try {
      if (await vault.pending() != null) throw const WalletError('tonPending');
      final order = quote.order;
      if (order.version != vault.version || await vault.hasOtherPending()) {
        throw const WalletError('tonPending');
      }
      final review = order.gasless;
      if (order.version == 5 && order.transfer.usdt && review == null) {
        throw const WalletError('tonGaslessQuote');
      }
      if (review != null) {
        if (quote.fee != review.fee) throw const WalletError('tonGaslessQuote');
        final selected = await vault.load();
        if (selected == null || vault.addressFor(selected).toRawAddress() != order.address.toRawAddress()) {
          throw const WalletError('tonStale');
        }
        final config = await api.gaslessConfig();
        if (!config.supportsUsdt || config.relayAddress != review.relay) {
          throw const WalletError('tonGaslessQuote');
        }
      }
      if (order.transfer.usdt) {
        final verified = await api.checkUsdt(
          order.address.address,
          order.transfer.amount + (review?.fee ?? BigInt.zero),
        );
        if (verified.toRawAddress() != order.jetton!.toRawAddress()) {
          throw const WalletError('tonJetton');
        }
      }
      final current = await (order.version == 5 ? api.accountV5(order.address.address) : api.account(order.address.address));
      if (current.seqno != order.seqno ||
          current.deploy != order.deploy ||
          order.expires <= _now + 15) {
        throw const WalletError('tonStale');
      }
      if (review == null) _checkBalance(current, order.transfer.attached + quote.fee);
      final signature = await vault.sign(password, order.payload.hash());
      final message = order.signed(signature);
      if (order.expires <= _now + 15 || await vault.hasAnyPending()) throw const WalletError('tonStale');
      // Finish local serialization first. A local error cannot have reached
      // the network and must not leave the wallet waiting for a receipt.
      final cell = message.serialize();
      final packet = review == null ? cell.toBase64() : cell.toHex();
      // Сохраняем до запроса. Обрыв связи не означает отказ сети.
      await vault.savePending(
        jsonEncode({
          'expires': order.expires,
          'owner': order.address.toRawAddress(),
          if (review != null) ...{
            'gasless': true,
            'principalHash': review.principalHash,
          },
          'body': base64Encode(message.body.hash()),
          'label': order.transfer.label,
          'to': order.transfer.recipient.address,
        }),
      );
      try {
        if (review == null) {
          await api.broadcast(packet);
        } else {
          await api.broadcastGasless(bocHex: packet, publicKey: order.wallet.state!.publicKey.toBytes());
        }
      } on WalletError catch (e) {
        if (e.message == 'tonRelayRejected') rethrow;
        if (e.message == 'tonLimit') throw const WalletError('tonRelayLimit');
        throw const WalletError('tonUnknown');
      } catch (_) {
        throw const WalletError('tonUnknown');
      }
    } finally {
      _sending = false;
    }
  }

  Future<({String key, String details})?> checkPending(String address) async {
    final saved = await vault.pending();
    if (saved == null) return null;
    final pending = jsonDecode(saved);
    final label = pending['label'] ?? "${pending['amount']} TON";
    final details = "$label → ${pending['to']}";
    if (pending['owner'] != null && pending['owner'] != TonAddress(address).toRawAddress()) throw const WalletError('tonPending');
    bool getExpired() => _now > pending['expires'] + 30;
    // On V5 the relay fee can be sent independently of the principal.
    // Older entries without the exact approved body require manual review.
    final gasless = pending['gasless'] == true;
    final principal = pending['principalHash'];
    if (!gasless || principal is String) {
      try {
        final recorded = gasless
            ? await api.hasGaslessOutgoing(address, pending['body'], principal)
            : await api.hasOutgoing(address, pending['body']);
        if (recorded) {
          // A slow check must never remove a newer journal entry.
          if (await vault.pending() != saved) return null;
          await vault.savePending(null);
          return (key: 'tonRecorded', details: details);
        }
      } on WalletError {
        // Expiry only allows manual reconciliation. It says nothing about
        // delivery, and never authorizes an automatic second submission.
        if (!getExpired()) return (key: 'tonUnknown', details: details);
      }
    }
    return (key: getExpired() ? 'tonExpired' : 'tonWaiting', details: details);
  }

  Future<bool> canDismiss() async {
    final saved = await vault.pending();
    return saved != null && _now > jsonDecode(saved)['expires'] + 30;
  }
}
