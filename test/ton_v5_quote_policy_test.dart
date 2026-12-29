import 'package:agysha/services/ton_v5_capabilities.dart';
import 'package:agysha/services/ton_v5_quote_policy.dart';
import 'package:agysha/services/ton_wallet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ton_dart/ton_dart.dart';

void main() {
  // Synthetic addresses only: no balances, keys or network requests.
  TonAddress addr(String digit) => TonAddress('0:${List.filled(64, digit).join()}');
  final owner = addr('1'), jetton = addr('2'), relay = addr('3'), recipient = addr('4');
  final config = TonGaslessCapabilities.fromJson({
    'relay_address': relay.toRawAddress(),
    'gas_jettons': [{'master_id': TonAddress(usdtMaster).toRawAddress()}],
  });
  final principal = beginCell().storeUint(0x0f8a7ea5, 32).storeUint(1, 64)
    .storeCoins(BigInt.from(1000000)).storeAddress(recipient).storeAddress(owner)
    .storeBit(0).storeCoins(BigInt.one).storeBit(0).endCell();
  Cell feeBody(TonAddress to) => beginCell().storeUint(0x0f8a7ea5, 32)
    .storeUint(2, 64).storeCoins(BigInt.from(10000)).storeAddress(to)
    .storeAddress(owner).storeBit(0).storeCoins(BigInt.zero).storeBit(0).endCell();
  Map<String, Object> estimate({TonAddress? to, int count = 2, int deadline = 1100, String principalNanoTon = '50000000'}) {
    final msg = <String, Object>{'address': jetton.toRawAddress(), 'amount': principalNanoTon, 'payload': principal.toHex()};
    final fee = <String, Object>{'address': jetton.toRawAddress(), 'amount': '50000000', 'payload': feeBody(to ?? relay).toHex()};
    return {'from': owner.toRawAddress(), 'relay_address': relay.toRawAddress(), 'protocol_name': 'gasless', 'valid_until': deadline, 'commission': '10000', 'messages': [msg, fee, if(count > 2) fee]};
  }
  GaslessUsdtReview check(Map<String, Object> body) => GaslessUsdtReview.validate(
    estimate: body, config: config, owner: owner, verifiedUsdtWallet: jetton,
    approvedPrincipal: principal, approvedPrincipalNanoTon: BigInt.from(50000000),
    maximumFeeUsdt: BigInt.from(20000), maximumFeeMessageNanoTon: BigInt.from(50000000), now: 1000,
  );
  test('Checks a plain two-message quote without signing or transmitting', () {
    expect(check(estimate()).fee, BigInt.from(10000));
    // Real relayers may attach less TON without changing the token payload.
    expect(check(estimate(principalNanoTon: '25000001')).fee, BigInt.from(10000));
    expect(() => check(estimate(principalNanoTon: '0')), throwsFormatException);
    expect(() => check(estimate(principalNanoTon: '50000001')), throwsFormatException);
  });
  test('Rejects an extra transfer, changed relay destination, or stale quote', () {
    expect(() => check(estimate(count: 3)), throwsFormatException);
    expect(() => check(estimate(to: recipient)), throwsFormatException);
    expect(() => check(estimate(deadline: 1001)), throwsFormatException);
    expect(() => check(estimate()..['commission'] = '999999999'), throwsFormatException);
  });
}
