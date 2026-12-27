import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart' as bu;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ton_dart/ton_dart.dart';

class WalletError implements Exception {
  const WalletError(this.message);
  final String message;
}

String formatTon(BigInt nano) {
  final digits = nano.toString().padLeft(10, '0');
  final split = digits.length - 9;
  final fraction = digits.substring(split).replaceFirst(RegExp(r'0+$'), '');
  return digits.substring(0, split) + (fraction.isEmpty ? '' : '.$fraction');
}

BigInt parseTon(String input) {
  final parts = input.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,10}(\.\d{1,9})?$').hasMatch(parts)) {
    throw const WalletError('tonAmount');
  }
  final fields = parts.split('.');
  final amount = BigInt.parse(
    fields.first + (fields.length == 1 ? '' : fields.last).padRight(9, '0'),
  );
  if (amount <= BigInt.zero) throw const WalletError('tonPositive');
  return amount;
}

class Transfer {
  Transfer._(this.recipient, this.amount, this.memo);
  final TonAddress recipient;
  final BigInt amount;
  final String memo;

  factory Transfer.parse(
    String address,
    String value,
    String comment,
    TonAddress sender,
  ) {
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
    return Transfer._(recipient, parseTon(value), memo);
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
  });
  final WalletV4 wallet;
  final Transfer transfer;
  final int seqno;
  final int expires;
  final bool deploy;

  StateInit? get init => deploy ? wallet.state!.initialState() : null;

  // Задаём срок даже для seqno 0. В SDK первая подпись бессрочная,
  // и при потере ответа её можно было бы предъявить намного позже.
  late final Cell payload = beginCell()
      .storeUint(wallet.state!.subwallet, 32)
      .storeUint(expires, 32)
      .storeUint(seqno, 32)
      .storeUint(0, 8)
      .storeUint(SendModeConst.payGasSeparately, 8)
      .storeRef(
        TonHelper.internal(
          destination: transfer.recipient,
          amount: transfer.amount,
          bounce: transfer.recipient.isBounceable,
          body: TonHelper.buildMessageBody(
            transfer.memo.isEmpty ? null : transfer.memo,
          ),
        ).serialize(),
      )
      .endCell();

  Cell body(List<int> signature) => beginCell()
      .storeBuffer(signature)
      .storeSlice(payload.beginParse())
      .endCell();

  Message signed(List<int> signature) {
    if (!wallet.state!.publicKey.verify(payload.hash(), signature)) {
      throw const WalletError('tonSignature');
    }
    return Message(
      info: CommonMessageInfoExternalIn(
        dest: wallet.address,
        importFee: BigInt.zero,
      ),
      init: init,
      body: body(signature),
    );
  }
}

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
  final mnemonic = bu.Mnemonic.fromString(args.phrase.trim().toLowerCase());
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

class WalletVault {
  static const _store = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: 'agysha_ton',
    ),
  );
  static const _key = 'agysha_ton_v4r2_v1';
  static const _pending = 'agysha_ton_pending_v1';

  Future<WalletV4?> load() async {
    final record = await _store.read(key: _key);
    if (record == null) return null;
    return WalletV4.create(
      publicKey: base64Decode(jsonDecode(record)['public']),
    );
  }

  Future<void> create(String phrase, String password) async {
    if (password.trim().length < 10) throw const WalletError('tonShort');
    final record = await compute(_encrypt, (
      phrase: phrase,
      password: password,
    ));
    if (await _store.containsKey(key: _key)) {
      throw const WalletError('tonExists');
    }
    await _store.write(key: _key, value: record);
  }

  Future<List<int>> sign(String password, List<int> digest) async {
    final record = await _store.read(key: _key);
    if (record == null) throw const WalletError('tonMissing');
    return compute(_sign, (record: record, password: password, digest: digest));
  }

  Future<void> savePending(String? value) =>
      _store.write(key: _pending, value: value);
  Future<String?> pending() => _store.read(key: _pending);
}
