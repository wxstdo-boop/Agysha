import 'package:ton_dart/ton_dart.dart';

/// Testnet-only builder for verifying the V5 serialization and local
/// signature separately from the V4 runtime. It intentionally has no network
/// client or broadcasting method. Never accept a mainnet wallet here.
class V5TestOrder {
  V5TestOrder({
    required this.wallet,
    required this.seqno,
    required this.now,
    required this.expires,
    required this.recipient,
    required this.nanoTon,
  }) {
    if (!wallet.chainId.isTestnet || !wallet.address.isTestOnly ||
        !recipient.isTestOnly || wallet.state == null ||
        seqno < 0 || seqno >= (1 << 32) || expires <= now + 15 ||
        expires > now + 180 || expires >= (1 << 32) ||
        nanoTon <= BigInt.zero || nanoTon > BigInt.from(1000000000) ||
        recipient.toRawAddress() == wallet.address.toRawAddress()) {
      throw const FormatException('Invalid testnet V5 order');
    }
  }
  final WalletV5R1 wallet;
  final int seqno;
  final int now;
  final int expires;
  final TonAddress recipient;
  final BigInt nanoTon;

  /// Explicitly set the expiry even for seqno zero (the current convenience
  /// SDK serializer would otherwise write an infinite timestamp for seqno 0).
  late final Cell unsigned = beginCell()
      .storeUint32(WalletV5AuthType.external.tag)
      .store(wallet.state!.context)
      .storeUint32(expires)
      .storeUint32(seqno)
      .store(OutActionsV5(actions: [OutActionSendMsg(
        mode: SendModeConst.payGasSeparately | SendModeConst.ignoreErrors,
        outMessage: TonHelper.internal(
          destination: recipient,
          amount: nanoTon,
          bounce: recipient.isBounceable,
          body: TonHelper.buildMessageBody(null),
        ),
      )]))
      .endCell();

  Cell verifiedBody(List<int> signature) {
    if (signature.length != 64 ||
        !wallet.state!.publicKey.verify(unsigned.hash(), signature)) {
      throw const FormatException('Invalid testnet V5 signature');
    }
    return beginCell().storeSlice(unsigned.beginParse()).storeBuffer(signature).endCell();
  }
}
