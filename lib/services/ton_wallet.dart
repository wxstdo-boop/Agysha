import 'dart:convert';
import 'dart:math' show Random;
import 'package:http/http.dart' as http;
import 'pin_service.dart';
import 'ton_v5_quote_policy.dart';

import 'package:blockchain_utils/blockchain_utils.dart' as bu;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:characters/characters.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ton_dart/ton_dart.dart';

class WalletError implements Exception {
  const WalletError(this.message);
  final String message;
}

// https://tether.to/en/supported-protocols/ • TON Mainnet
const usdtMaster = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
final jettonGas = BigInt.from(50000000);

const gramDustNano = 5000000;

// Only the balance label hides dust. Quotes and signing use exact units.
String formatGramBalance(BigInt nano) =>
    nano <= BigInt.from(gramDustNano) ? '0' : formatTon(nano);

String formatTon(BigInt nano, {int decimals = 9}) {
  final digits = nano.toString().padLeft(decimals + 1, '0');
  final split = digits.length - decimals;
  final fraction = digits.substring(split).replaceFirst(RegExp(r'0+$'), '');
  return digits.substring(0, split) + (fraction.isEmpty ? '' : '.$fraction');
}

BigInt parseTon(String input, {bool usdt = false}) {
  final parts = input.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,10}(\.\d{1,9})?$').hasMatch(parts)) {
    throw WalletError(usdt ? 'tonSix' : 'tonAmount');
  }
  final fields = parts.split('.');
  if (usdt && fields.length == 2 && fields.last.length > 6) {
    throw const WalletError('tonSix');
  }
  final amount = BigInt.parse(
    fields.first +
        (fields.length == 1 ? '' : fields.last).padRight(usdt ? 6 : 9, '0'),
  );
  if (amount <= BigInt.zero) throw const WalletError('tonPositive');
  return amount;
}

class Transfer {
  Transfer._(this.recipient, this.amount, this.memo, this.usdt);
  final bool usdt;
  String get label => usdt
      ? '${formatTon(amount, decimals: 6)} USDT'
      : '${formatTon(amount)} TON';
  BigInt get attached => usdt ? jettonGas : amount;

  // TEP-74. Сумма токена в миллионных долях. Один нанотон для
  // transfer_notification, остаток газа возвращается отправителю.
  Cell messageBody(TonAddress owner) {
    final comment = TonHelper.buildMessageBody(memo.isEmpty ? null : memo);
    if (!usdt) return comment;
    final builder = beginCell()
        .storeUint(0x0f8a7ea5, 32)
        .storeUint(DateTime.now().microsecondsSinceEpoch, 64)
        .storeCoins(amount)
        .storeAddress(recipient)
        .storeAddress(owner)
        .storeBit(0)
        .storeCoins(BigInt.one);
    if (memo.isEmpty) return builder.storeBit(0).endCell();
    return builder.storeBit(1).storeRef(comment).endCell();
  }

  final TonAddress recipient;
  final BigInt amount;
  final String memo;

  factory Transfer.parse(
    String address,
    String value,
    String comment,
    TonAddress sender, {
    bool usdt = false,
  }) {
    final text = address.trim();
    const invalid = WalletError('tonAddress');
    if (!RegExp(r'^[UE]Q[\w-]{46}$').hasMatch(text)) throw invalid;
    late final TonAddress recipient;
    try {
      recipient = TonAddress(text, forceWorkchain: TonWorkChain.basechain);
    } catch (_) {
      throw invalid;
    }
    if (recipient.isTestOnly || recipient.hash.every((b) => b == 0)) {
      throw invalid;
    }
    if (recipient.toRawAddress() == sender.toRawAddress()) {
      throw const WalletError('tonSelf');
    }
    final memo = comment.trim();
    if (utf8.encode(memo).length > 120 ||
        RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]').hasMatch(memo)) {
      throw const WalletError('tonMemo');
    }
    return Transfer._(recipient, parseTon(value, usdt: usdt), memo, usdt);
  }
}

/// Одна и та же ячейка V4R2 для оценки комиссии и подписи.
class TonOrder {
  TonOrder(
    this.wallet,
    this.transfer,
    this.seqno,
    this.expires, {
    required this.deploy,
    this.jetton,
    this.version = 4,
    this.gasless,
  }) {
    if (version != 4 && version != 5) throw const WalletError('tonState');
    if (transfer.usdt != (jetton != null)) throw const WalletError('tonJetton');
    final review = gasless;
    if (review != null && (version != 5 || !transfer.usdt || review.owner.toRawAddress() != address.toRawAddress() || review.jetton.toRawAddress() != jetton!.toRawAddress() || review.validUntil < expires)) {
      throw const WalletError('tonGaslessQuote');
    }
  }
  final TonAddress? jetton;
  final WalletV4 wallet;
  final Transfer transfer;
  final int seqno;
  final int expires;
  final bool deploy;
  final int version;
  final GaslessUsdtReview? gasless;
  late final WalletV5R1? v5 = version == 5 ? walletV5For(wallet) : null;
  TonAddress get address => v5?.address ?? wallet.address;

  StateInit? get init => deploy ? (v5?.state?.initialState() ?? wallet.state!.initialState()) : null;

  // Задаём срок даже для seqno 0. В SDK первая подпись бессрочная,
  // и при потере ответа её можно было бы предъявить намного позже.
  late final Cell payload = version == 5 ? _v5Payload() : _v4Payload();

  Cell _v5Payload() => beginCell()
      .storeUint32((gasless == null ? WalletV5AuthType.external : WalletV5AuthType.internal).tag)
      .store(v5!.state!.context)
      .storeUint32(expires)
      .storeUint32(seqno)
      .store(OutActionsV5(actions: gasless?.actions ?? [OutActionSendMsg(
        mode: SendModeConst.payGasSeparately | SendModeConst.ignoreErrors,
        outMessage: TonHelper.internal(
          destination: jetton ?? transfer.recipient,
          amount: transfer.attached,
          bounce: transfer.usdt || transfer.recipient.isBounceable,
          body: transfer.messageBody(address),
        ),
      )]))
      .endCell();

  Cell _v4Payload() => beginCell()
      .storeUint(wallet.state!.subwallet, 32)
      .storeUint(expires, 32)
      .storeUint(seqno, 32)
      .storeUint(0, 8)
      .storeUint(SendModeConst.payGasSeparately, 8)
      .storeRef(
        TonHelper.internal(
          destination: jetton ?? transfer.recipient,
          amount: transfer.attached,
          bounce: transfer.usdt || transfer.recipient.isBounceable,
          body: transfer.messageBody(wallet.address),
        ).serialize(),
      )
      .endCell();

  Cell body(List<int> signature) {
    final builder = beginCell();
    if (version == 4) builder.storeBuffer(signature);
    builder.storeSlice(payload.beginParse());
    if (version == 5) builder.storeBuffer(signature);
    return builder.endCell();
  }

  Message signed(List<int> signature) {
    if (!wallet.state!.publicKey.verify(payload.hash(), signature)) {
      throw const WalletError('tonSignature');
    }
    return Message(
      info: CommonMessageInfoExternalIn(
        dest: address,
        importFee: BigInt.zero,
      ),
      init: init,
      body: body(signature),
    );
  }
}

/// Same verified signing key, separate standard wallet contract and address.
/// No creation of a new recovery secret and no movement of existing funds.
WalletV5R1 walletV5For(WalletV4 wallet) => WalletV5R1.create(
  publicKey: wallet.state!.publicKey.toBytes(),
  context: V5R1ClientContext(
    subwalletNumber: 0,
    chainId: TonChainId.mainnet,
    workchain: TonWorkChain.basechain,
  ),
);

String _generatePhrase(void _) {
  final mnemonic = bu.TonMnemonicGenerator().fromWordsNumber(24);
  try {
    return mnemonic.toStr();
  } finally {
    mnemonic.dispose();
  }
}

Future<String> generatePhrase() => compute(_generatePhrase, null);

SecretKey _derive(String password, List<int> salt) => SecretKey(
  bu.QuickCrypto.scryptDerive(utf8.encode(password), salt, n: 32768),
);

Future<String> _encrypt(({String phrase, String password}) args) async {
  final normalized = args.phrase.trim().toLowerCase().split(RegExp(r'\s+'));
  if (normalized.length != 24) throw const WalletError('tonWords');
  final mnemonic = bu.Mnemonic.fromString(normalized.join(' '));
  try {
    if (mnemonic.wordsCount() != 24 ||
        !mnemonic.toList().every(
          bu.TonMnemonicLanguages.english.wordList.contains,
        ) ||
        !bu.TonMnemonicValidator().isValid(mnemonic)) {
      throw const WalletError('tonWords');
    }
    final seed = bu.TonSeedGenerator(mnemonic).generate();
    try {
      final key = TonPrivateKey.fromBytes(seed.sublist(0, 32));
      try {
        final pub = key.toPublicKey().toBytes();
        final salt = bu.QuickCrypto.generateRandom(length: 16);
        final box = await AesGcm.with256bits().encrypt(
          seed.sublist(0, 32),
          secretKey: _derive(args.password, salt),
          aad: pub,
        );
        return jsonEncode({
          'public': base64Encode(pub),
          'salt': base64Encode(salt),
          'cipher': base64Encode(box.concatenation()),
        });
      } finally {
        key.dispose();
      }
    } finally {
      seed.zero();
    }
  } finally {
    mnemonic.dispose();
  }
}

Future<List<int>> _sign(
  ({String record, String password, List<int> digest}) args,
) async {
  final record = jsonDecode(args.record);
  final box = SecretBox.fromConcatenation(
    base64Decode(record['cipher']),
    nonceLength: 12,
    macLength: 16,
  );
  try {
    final bytes = await AesGcm.with256bits().decrypt(
      box,
      secretKey: _derive(args.password, base64Decode(record['salt'])),
      aad: base64Decode(record['public']),
    );
    try {
      final key = TonPrivateKey.fromBytes(bytes);
      try {
        return key.sign(args.digest);
      } finally {
        key.dispose();
      }
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  } on SecretBoxAuthenticationError {
    throw const WalletError('tonPassword');
  }
}

// Для нового кошелька храним одну запись в защищённом хранилище
// Android. Открытый адрес доступен без запроса PIN, слова и подпись — после него.
T _withKey<T>(String words, T Function(TonPrivateKey key) use) {
  final mnemonic = bu.Mnemonic.fromString(words);
  try {
    final seed = bu.TonSeedGenerator(mnemonic).generate();
    try {
      final key = TonPrivateKey.fromBytes(seed.sublist(0, 32));
      try {
        return use(key);
      } finally {
        key.dispose();
      }
    } finally {
      seed.zero();
    }
  } finally {
    mnemonic.dispose();
  }
}

String _newDeviceRecord(void _) {
  final phrase = _generatePhrase(null);
  return _withKey(
    phrase,
    (key) => jsonEncode({
      'public': base64Encode(key.toPublicKey().toBytes()),
      'phrase': phrase,
    }),
  );
}

List<int> _deviceSignature(({String phrase, List<int> digest}) args) =>
    _withKey(args.phrase, (key) => key.sign(args.digest));

class WalletQuota {
  WalletQuota({this.client});
  final http.Client? client;
  static const host = 'agysha-wallet-limit.mildpond512.chatgpt.site';
  static const limit = 1000;

  Future<int> _request(String? id) async {
    final api = client ?? http.Client();
    try {
      final request = http.Request(
        id == null ? 'GET' : 'POST',
        Uri.https(host, id == null ? '/v1/count' : '/v1/reserve'),
      )..followRedirects = false;
      if (id != null) request.headers['X-Reservation'] = id;
      final response = await api
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 9));
      final data = jsonDecode(response.body);
      if (response.statusCode == 409 &&
          data['used'] == limit &&
          data['accepted'] == false) {
        throw const WalletError('tonQuotaFull');
      }
      final used = data['used'];
      if (response.statusCode != 200 ||
          data['limit'] != limit ||
          used is! int ||
          used > limit ||
          used < 0 ||
          (id != null && (data['accepted'] != true || used == 0))) {
        throw const WalletError('tonQuotaOffline');
      }
      return used;
    } on WalletError {
      rethrow;
    } catch (_) {
      throw const WalletError('tonQuotaOffline');
    } finally {
      if (client == null) api.close();
    }
  }

  Future<int> count() => _request(null);
  Future<int> reserve(String id) => _request(id);
}

class WalletVault {
  WalletVault({WalletQuota? quota, this.version = 4})
      : assert(version == 4 || version == 5), quota = quota ?? WalletQuota();
  final int version;
  TonAddress addressFor(WalletV4 wallet) => version == 5 ? walletV5For(wallet).address : wallet.address;
  final WalletQuota quota;
  static const _reservation = 'agysha_wallet_reservation_v1';
  Future<String?> name(String address) =>
      _store.read(key: 'wallet_name_$address');
  Future<void> rename(String address, String value) async {
    final title = value.trim();
    if (title.isEmpty || title.characters.length > 20) {
      throw const WalletError('tonFailure');
    }
    await _store.write(key: 'wallet_name_$address', value: title);
  }

  static const _store = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: 'agysha_ton',
    ),
  );
  static const _key = 'agysha_ton_v4r2_v1';
  // Background checks only need the public address. They never read a seed.
  Future<String?> receiptOwner() => _store.read(key: 'ton_receipt_owner');
  Future<void> watchReceipts(String address) =>
      _store.write(key: 'ton_receipt_owner', value: address);
  static const _pending = 'agysha_ton_pending_v1';
  static const _pendingV5 = 'agysha_ton_v5_pending_v1';
  String get _pendingKey => version == 5 ? _pendingV5 : _pending;
  Future<bool> hasOtherPending() async =>
      await _store.read(key: version == 5 ? _pending : _pendingV5) != null;
  Future<bool> hasAnyPending() async => await pending() != null || await hasOtherPending();

  static const _auto = 'agysha_ton_device_v1';
  static const _public = 'agysha_ton_device_public_v1';
  static const _selected = 'agysha_ton_selected';
  static const _privacy = MethodChannel('agysha/ton_privacy');
  static Future<void>? _creating;

  Future<bool> hasDevice() => _store.containsKey(key: _auto);
  Future<bool> hasImported() => _store.containsKey(key: _key);
  Future<bool> isDevice() async =>
      await hasDevice() &&
      (await _store.read(key: _selected) != _key || !await hasImported());

  Future<void> switchAccount() async {
    if (await hasAnyPending()) throw const WalletError('tonPending');
    if (!await hasDevice() || !await hasImported()) {
      throw const WalletError('tonMissing');
    }
    await _store.write(key: _selected, value: await isDevice() ? _key : _auto);
  }

  // Закрепляем уже настроенный PIN при первом открытии, до показа слов.
  Future<void> _rememberCurrentPin() async {
    if (!PinService.hasPinSync() ||
        await _store.containsKey(key: _pinBinding)) {
      return;
    }
    final verifier = await PinService.exportVerifier();
    if (verifier == null) return;
    final binding = base64Encode(
      (await Sha256().hash(utf8.encode(verifier))).bytes,
    );
    if (!await _store.containsKey(key: _pinBinding) &&
        await PinService.exportVerifier() == verifier) {
      await _store.write(key: _pinBinding, value: binding);
    }
  }

  // В счётчик уходит только случайный номер брони.
  // Сохранённое подтверждение не даёт повторно занимать место после перезапуска.
  static const _counted = 'agysha_wallet_counted_v1';
  static Future<int>? _booking;
  Future<int> _book() async {
    final existing = _booking;
    if (existing != null) return existing;
    final result = _reserveOnce();
    _booking = result;
    try {
      return await result;
    } finally {
      _booking = null;
    }
  }

  Future<int> _reserveOnce() async {
    var id = await _store.read(key: _reservation);
    if (id == null) {
      final rng = Random.secure();
      id = List.generate(
        32,
        (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await _store.write(key: _reservation, value: id);
    }
    final used = await quota.reserve(id);
    await _store.write(key: _counted, value: used.toString());
    return used;
  }

  Future<int> reportedCount() async {
    // Старые адреса регистрируются в фоне. Ошибка сети не блокирует ключи.
    if (await hasDevice() && !await _store.containsKey(key: _counted)) {
      return _book();
    }
    return quota.count();
  }

  Future<void> _ensure() async {
    if (await hasDevice()) {
      await _rememberCurrentPin();
      return;
    }
    if (await hasImported()) return;
    await _book();
    final record = await compute(_newDeviceRecord, null);
    if (!await hasDevice() && !await hasImported()) {
      await _rememberCurrentPin();
      await _store.write(key: _auto, value: record);
      await _store.delete(key: _reservation);
      await _store.write(key: _public, value: jsonDecode(record)['public']);
    }
  }

  Future<WalletV4> openOrCreate() async {
    await (_creating ??= _ensure().whenComplete(() => _creating = null));
    return (await load()) ?? (throw const WalletError('tonMissing'));
  }

  static const _pinBinding = 'agysha_ton_app_pin_binding_v1';
  static const _attempts = 'agysha_ton_app_pin_attempts_v1';
  static bool _verifying = false;

  Future<void> _confirmDevice() async {
    final ok = await _privacy.invokeMethod<bool>('authenticate');
    if (ok != true) throw const WalletError('tonUnlock');
  }

  Future<String> _deviceWords() async {
    if (!await isDevice()) throw const WalletError('tonMissing');
    final raw = await _store.read(key: _auto);
    if (raw == null) throw const WalletError('tonMissing');
    return jsonDecode(raw)['phrase'] as String;
  }

  // Подтверждение Android доступно только отдельной командой смены привязки.
  Future<void> rebindPin() async {
    if (_verifying || !await isDevice()) throw const WalletError('tonBusy');
    final verifier = await PinService.exportVerifier();
    if (verifier == null) throw const WalletError('tonPinSetup');
    await _confirmDevice();
    if (await PinService.exportVerifier() != verifier) {
      throw const WalletError('tonPinSetup');
    }
    await _store.write(
      key: _pinBinding,
      value: base64Encode((await Sha256().hash(utf8.encode(verifier))).bytes),
    );
  }

  // Смена или импорт PIN не должны сами по себе открывать мнемонику.
  Future<String> recovery(String pin) async {
    if (_verifying) throw const WalletError('tonBusy');
    _verifying = true;
    try {
      if (!await isDevice()) throw const WalletError('tonMissing');
      if (!await PinService.hasPin()) {
        // Removing a PIN or clearing preferences must never bypass a binding.
        if (pin.isNotEmpty || await _store.containsKey(key: _pinBinding) ||
            await _store.containsKey(key: _attempts)) {
          throw const WalletError('tonPinSetup');
        }
        final phrase = await _deviceWords();
        if (await _store.containsKey(key: _pinBinding) ||
            !await isDevice() || await PinService.hasPin()) {
          throw const WalletError('tonPinSetup');
        }
        return phrase;
      }
      final state =
          jsonDecode(await _store.read(key: _attempts) ?? '[0,0]') as List;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now < state[1]) throw const WalletError('tonPinWait');
      final verifier = await PinService.exportVerifier();
      if (verifier == null) throw const WalletError('tonPinSetup');
      if (!RegExp(r'^\d{4}$').hasMatch(pin) ||
          !await PinService.verifyPin(pin)) {
        final count = (state[0] as int) + 1;
        await _store.write(
          key: _attempts,
          value: jsonEncode(count >= 5 ? [0, now + 60000] : [count, 0]),
        );
        throw WalletError(count >= 5 ? 'tonPinWait' : 'wrongPin');
      }
      final binding = base64Encode(
        (await Sha256().hash(utf8.encode(verifier))).bytes,
      );
      final previous = await _store.read(key: _pinBinding);
      if (previous != null && previous != binding) {
        throw const WalletError('tonPinChanged');
      }
      if (previous == null) {
        await _store.write(key: _pinBinding, value: binding);
      }
      if (await PinService.exportVerifier() != verifier) {
        throw const WalletError('tonPinSetup');
      }
      await _store.delete(key: _attempts);
      return await _deviceWords();
    } finally {
      _verifying = false;
    }
  }

  Future<WalletV4?> load() async {
    final device = await isDevice();
    if (device) {
      final cached = await _store.read(key: _public);
      if (cached != null) {
        return WalletV4.create(publicKey: base64Decode(cached));
      }
    }
    final record = await _store.read(key: device ? _auto : _key);
    if (record == null) return null;
    return WalletV4.create(
      publicKey: base64Decode(jsonDecode(record)['public']),
    );
  }

  Future<void> create(String phrase, String password) async {
    if (password.trim().characters.length < 4) {
      throw const WalletError('tonShort');
    }
    final record = await compute(_encrypt, (
      phrase: phrase,
      password: password,
    ));
    if (await _store.containsKey(key: _key)) {
      throw const WalletError('tonExists');
    }
    if (await hasAnyPending()) throw const WalletError('tonPending');
    await _store.write(key: _key, value: record);
    if (await hasDevice()) await _store.write(key: _selected, value: _key);
  }

  Future<List<int>> sign(String password, List<int> digest) async {
    if (await isDevice()) {
      // The confirmation sheet supplies the app PIN. Reuse the same binding,
      // attempt budget and no-PIN checks as the backup screen.
      final phrase = await recovery(password);
      return compute(_deviceSignature, (phrase: phrase, digest: digest));
    }
    final record = await _store.read(key: _key);
    if (record == null) throw const WalletError('tonMissing');
    return compute(_sign, (record: record, password: password, digest: digest));
  }

  Future<void> savePending(String? value) =>
      _store.write(key: _pendingKey, value: value);
  Future<String?> pending() => _store.read(key: _pendingKey);
}
