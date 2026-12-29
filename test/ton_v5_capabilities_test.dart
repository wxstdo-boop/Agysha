import 'dart:convert';

import 'package:agysha/services/ton_v5_capabilities.dart';
import 'package:agysha/services/ton_wallet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ton_dart/ton_dart.dart';

void main() {
  final rawUsdt = TonAddress(usdtMaster).toRawAddress().toLowerCase();
  final relay = '0:${List.filled(64, 'a').join()}';
  test('V5 public descriptor is deterministic and distinct from V4/testnet', () {
    final key = TonPrivateKey.fromBytes(List<int>.filled(32, 7));
    addTearDown(key.dispose);
    final public = key.toPublicKey().toBytes();
    final main = deriveV5Account(publicKey: public, chain: TonChainId.mainnet);
    final again = deriveV5Account(publicKey: public, chain: TonChainId.mainnet);
    final test = deriveV5Account(publicKey: public, chain: TonChainId.testnet);
    // Independent public-key vectors computed with @ton/ton WalletContractV5R1.
    expect(main.address.toRawAddress(), '0:949bc8af02b9eb02b449c4e11d594f4befd433c8c6b665967b60a9f9dbfff3d0');
    expect(test.address.toRawAddress(), '0:f4353ed65c960a639e4abc7f605cd8cebae5e841cbdc2fad2c3d0806eabf4c75');
    expect(main.address.toRawAddress(), again.address.toRawAddress());
    expect(main.address.toRawAddress(), isNot(test.address.toRawAddress()));
    expect(main.address.toRawAddress(), isNot(WalletV4.create(publicKey: public).address.toRawAddress()));
    expect(test.address.isTestOnly, isTrue);
    expect(() => deriveV5Account(publicKey: [], chain: TonChainId.mainnet), throwsFormatException);
  });

  test('Identifies USDT only by verified master, not the ticker or name', () {
    final support = TonGaslessCapabilities.fromJson({
      'relay_address': relay,
      'gas_jettons': [{'master_id': rawUsdt}],
    });
    expect(support.supportsUsdt, isTrue);
    final absent = TonGaslessCapabilities.fromJson({
      'relay_address': relay,
      'gas_jettons': [{'master_id': relay, 'symbol': 'USDT'}],
    });
    expect(absent.supportsUsdt, isFalse);
    expect(() => TonGaslessCapabilities.fromJson({'relay_address': 'bad', 'gas_jettons': []}), throwsFormatException);
  });

  test('Configuration fetch is a read-only network-specific call', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.host, 'testnet.tonapi.io');
      expect(request.url.path, '/v2/gasless/config');
      expect(request.headers.containsKey('Authorization'), isFalse);
      return http.Response(jsonEncode({'relay_address': relay, 'gas_jettons': []}), 200);
    });
    addTearDown(client.close);
    final config = await TonGaslessCapabilities.fetch(client: client, chain: TonChainId.testnet);
    expect(config.supportsUsdt, isFalse);
  });
}
