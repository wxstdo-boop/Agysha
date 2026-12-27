import 'dart:convert';

import 'package:http/http.dart' as http;

abstract interface class TestWalletSession {
  bool get configured;
  Future<String?> restore();
  Future<String> signIn();
  Future<void> signOut();
  Future<void> browserResumed();
}

/// Read-only Sepolia RPC. No signing or transaction method exists here.
class SepoliaBalanceReader {
  SepoliaBalanceReader(this._client);

  final http.Client _client;
  static final _endpoint = Uri.parse(
    'https://ethereum-sepolia-rpc.publicnode.com',
  );
  static final _addressPattern = RegExp(r'^0x[0-9a-fA-F]{40}$');
  static final _quantityPattern = RegExp(r'^0x(?:0|[1-9a-fA-F][0-9a-fA-F]*)$');

  static bool validAddress(String address) => _addressPattern.hasMatch(address);

  Future<BigInt> balance(String address) async {
    if (!validAddress(address)) {
      throw const FormatException('Invalid public address');
    }
    // Never accept a balance from a mainnet or otherwise wrong-network RPC.
    final chain = await _request('eth_chainId', const [], 1);
    if (_parseQuantity(chain) != BigInt.from(11155111)) {
      throw const FormatException('Unexpected network');
    }
    return _parseQuantity(
      await _request('eth_getBalance', [address, 'latest'], 2),
    );
  }

  Future<String> _request(String method, List<String> params, int id) async {
    final response = await _client
        .post(
          _endpoint,
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'jsonrpc': '2.0',
            'method': method,
            'params': params,
            'id': id,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw const FormatException('RPC unavailable');
    }
    final Object? decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> ||
        decoded['jsonrpc'] != '2.0' ||
        decoded['id'] != id ||
        decoded['error'] != null ||
        decoded['result'] is! String) {
      throw const FormatException('Invalid RPC response');
    }
    return decoded['result'] as String;
  }

  static BigInt _parseQuantity(String value) {
    if (!_quantityPattern.hasMatch(value)) {
      throw const FormatException('Invalid RPC quantity');
    }
    return BigInt.parse(value.substring(2), radix: 16);
  }

  static String formatEther(BigInt wei) {
    final unit = BigInt.from(10).pow(18);
    final whole = wei ~/ unit;
    final fraction = (wei % unit).toString().padLeft(18, '0');
    // Show exact precision; do not silently display a tiny balance as zero.
    final trimmed = fraction.replaceFirst(RegExp(r'0+$'), '');
    return trimmed.isEmpty ? '$whole' : '$whole.$trimmed';
  }
}
