import 'wallet_devnet.dart';

/// The ordinary and F-Droid builds intentionally do not ship the SDK.
/// The staging tool replaces this file only in a fresh test checkout.
TestWalletSession createWalletDevnetSession() => const _DisabledSession();

class _DisabledSession implements TestWalletSession {
  const _DisabledSession();

  @override
  bool get configured => false;

  Never _unavailable() => throw StateError('Devnet wallet not included');

  @override
  Future<String?> restore() async => _unavailable();

  @override
  Future<String> signIn() async => _unavailable();

  @override
  Future<void> signOut() async => _unavailable();

  @override
  Future<void> browserResumed() async => _unavailable();
}
