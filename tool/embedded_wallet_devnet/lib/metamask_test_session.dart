import 'package:flutter/foundation.dart';
import 'package:web3auth_flutter/enums.dart';
import 'package:web3auth_flutter/input.dart';
import 'package:web3auth_flutter/web3auth_flutter.dart';
import 'package:web3dart/web3dart.dart';

import 'devnet_wallet.dart';

/// This package is never included in the production Agysha application.
class MetaMaskTestSession implements TestWalletSession {
  MetaMaskTestSession({
    String clientId = const String.fromEnvironment(
      'AGYSHA_DEMO_EMBEDDED_CLIENT_ID',
    ),
    String googleConnectionId = const String.fromEnvironment(
      'AGYSHA_DEMO_GOOGLE_CONNECTION_ID',
    ),
  }) : _clientId = clientId.trim(),
       _googleConnectionId = googleConnectionId.trim();

  static const redirect = 'w3a://com.wetcorp.agysha_wallet_devnet';

  final String _clientId;
  final String _googleConnectionId;
  bool _initialized = false;

  @override
  bool get configured =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      _clientId.isNotEmpty;

  Future<void> _ensureInitialized() async {
    if (!configured) {
      throw StateError('Test wallet not configured');
    }
    if (_initialized) return;
    await Web3AuthFlutter.init(
      Web3AuthOptions(
        clientId: _clientId,
        redirectUrl: redirect,
        web3AuthNetwork: Web3AuthNetwork.sapphire_devnet,
        defaultChainId: '0xaa36a7',
        chains: [
          Chains(
            chainId: '0xaa36a7',
            rpcTarget: 'https://ethereum-sepolia-rpc.publicnode.com',
            displayName: 'Ethereum Sepolia',
            ticker: 'SEP ETH',
            tickerName: 'Sepolia Ether',
          ),
        ],
        enableLogging: false,
        isFlutterAnalytics: false,
        includeUserDataInToken: false,
      ),
    );
    _initialized = true;
  }

  @override
  Future<String?> restore() async {
    await _ensureInitialized();
    // An absent session is also reported as an exception by the SDK.
    // Do not swallow platform/network errors; surface a generic recoverable
    // restore failure in the view, and allow explicit login afterwards.
    await Web3AuthFlutter.initialize();
    return _publicAddress();
  }

  @override
  Future<String> signIn() async {
    await _ensureInitialized();
    await Web3AuthFlutter.connectTo(
      LoginParams(
        authConnection: AuthConnection.google,
        authConnectionId: _googleConnectionId.isEmpty
            ? null
            : _googleConnectionId,
      ),
    );
    final publicAddress = await _publicAddress();
    if (publicAddress == null) {
      throw StateError('No wallet address');
    }
    return publicAddress;
  }

  Future<String?> _publicAddress() async {
    // Official Flutter SDK currently exports a key for EVM address derivation.
    // It is transient in this method only, never persisted, returned or logged.
    final key = await Web3AuthFlutter.getPrivateKey();
    if (key.isEmpty) return null;
    return EthPrivateKey.fromHex(key).address.eip55With0x;
  }

  @override
  Future<void> signOut() async {
    await _ensureInitialized();
    await Web3AuthFlutter.logout();
  }

  @override
  Future<void> browserResumed() async {
    if (_initialized) {
      await Web3AuthFlutter.setCustomTabsClosed();
    }
  }
}
