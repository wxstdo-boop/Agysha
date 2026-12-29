import 'dart:convert';

import 'package:agysha/services/ton_v5_capabilities.dart';
import 'package:agysha/services/ton_v5_test_order.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ton_dart/ton_dart.dart';

void main() {
  test('V5 initial message has finite expiry and verifies local test key', () {
    // Disposable deterministic test keys, never use as a real wallet.
    final key = TonPrivateKey.fromBytes(List<int>.filled(32, 7));
    final other = TonPrivateKey.fromBytes(List<int>.filled(32, 8));
    addTearDown(key.dispose);
    addTearDown(other.dispose);
    final wallet = deriveV5Account(publicKey: key.toPublicKey().toBytes(), chain: TonChainId.testnet);
    final recipient = deriveV5Account(publicKey: other.toPublicKey().toBytes(), chain: TonChainId.testnet).address;
    final order = V5TestOrder(wallet: wallet, seqno: 0, now: 1000, expires: 1100, recipient: recipient, nanoTon: BigInt.from(1000000));
    final slice = order.unsigned.beginParse();
    expect(slice.loadUint32(), WalletV5AuthType.external.tag);
    expect(slice.loadUint32(), 0x7ffffffd);
    expect(slice.loadUint32(), 1100);
    expect(slice.loadUint32(), 0);
    final signature = key.sign(order.unsigned.hash());
    final body = order.verifiedBody(signature);
    // Independent @ton/ton fixture from a deterministic test-only key.
    expect(base64Encode(body.hash()), 'HtFIYKUxY3h7l9J9/uBQ0Pp7rrEQzt9BGlg+WL5gV/Q=');
    expect(() => order.verifiedBody(other.sign(order.unsigned.hash())), throwsFormatException);
    expect(() => V5TestOrder(
      wallet: deriveV5Account(publicKey: key.toPublicKey().toBytes(), chain: TonChainId.mainnet),
      seqno: 0, now: 1000, expires: 1100, recipient: recipient, nanoTon: BigInt.one,
    ), throwsFormatException);
  });
}
