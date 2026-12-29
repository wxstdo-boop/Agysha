import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ton_dart/ton_dart.dart';

import 'ton_wallet.dart' show usdtMaster;

/// Derives only the public account descriptor. Nothing is deployed or signed.
/// The caller must obtain the public key from the correct, verified account;
/// keep the existing V4 record and its recovery path intact.
WalletV5R1 deriveV5Account({
  required List<int> publicKey,
  required TonChainId chain,
}) {
  if (publicKey.length != 32 || publicKey.any((b) => b < 0 || b > 255)) {
    throw const FormatException('Invalid TON public key');
  }
  final context = V5R1ClientContext(
    subwalletNumber: 0,
    chainId: chain,
    workchain: TonWorkChain.basechain,
  );
  return WalletV5R1.create(publicKey: publicKey, context: context);
}

/// Read-only provider discovery. A config is not a fee quote and cannot
/// authorize a transfer. In particular availability of a jetton does not
/// imply that a specific account or transaction qualifies for gasless.
class TonGaslessCapabilities {
  const TonGaslessCapabilities._(this.relayAddress, this.feeJettons);

  final String relayAddress;
  final Set<String> feeJettons;

  bool get supportsUsdt =>
      feeJettons.contains(TonAddress(usdtMaster).toRawAddress().toLowerCase());

  static String _raw(Object? value) {
    if (value is! String || !RegExp(r'^0:[0-9a-fA-F]{64}$').hasMatch(value)) {
      throw const FormatException('Invalid gasless account identifier');
    }
    if (value.substring(2).split('').every((c) => c == '0')) {
      throw const FormatException('Invalid gasless account identifier');
    }
    return value.toLowerCase();
  }

  factory TonGaslessCapabilities.fromJson(Object? value) {
    if (value is! Map || value['gas_jettons'] is! List) {
      throw const FormatException('Invalid gasless configuration');
    }
    final rows = value['gas_jettons'] as List;
    if (rows.length > 1000) {
      throw const FormatException('Invalid gasless configuration');
    }
    final jettons = <String>{};
    for (final row in rows) {
      if (row is! Map) throw const FormatException('Invalid fee jetton');
      jettons.add(_raw(row['master_id']));
    }
    return TonGaslessCapabilities._(
      _raw(value['relay_address']),
      Set.unmodifiable(jettons),
    );
  }

  static Future<TonGaslessCapabilities> fetch({
    required http.Client client,
    required TonChainId chain,
  }) async {
    final host = chain == TonChainId.testnet ? 'testnet.tonapi.io' : 'tonapi.io';
    final request = http.Request('GET', Uri.https(host, '/v2/gasless/config'))
      ..followRedirects = false;
    final response = await client.send(request).timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) {
      // Do not infer that a failed request means no commission or no support.
      throw const FormatException('Gasless configuration unavailable');
    }
    final body = await response.stream.bytesToString().timeout(const Duration(seconds: 6));
    if (body.length > 128000) {
      throw const FormatException('Gasless configuration too large');
    }
    return TonGaslessCapabilities.fromJson(jsonDecode(body));
  }
}
