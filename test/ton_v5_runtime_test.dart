import 'dart:convert';

import 'package:agysha/services/ton_service.dart';
import 'package:agysha/services/ton_wallet.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ton_dart/ton_dart.dart';

// Public test fixture; never send funds to addresses derived from these words.
const words = 'awkward toe accident february food truck voice drill oven tilt job erase warrior course hotel chimney hazard noble express buddy barely matter youth glory';
const password = 'test password';
const recipient = 'UQCXhTIYi7zucgALWCxYRAHjwJbLDyZVUZVOa-FzD7UA5P5O';

class _OfflineApi extends TonCenter {
  String? checked;
  String? broadcasted;
  @override
  Future<Account> accountV5(String address) async {
    checked = address;
    return (balance: BigInt.from(1000000000), seqno: 0, deploy: true);
  }
  @override
  Future<Account> account(String address) async => throw StateError('V4 path used for V5');
  @override
  Future<BigInt> estimate(TonOrder order) async {
    expect(order.version, 5);
    expect(order.init, isNotNull);
    return BigInt.from(1000000);
  }
  @override
  Future<void> broadcast(String boc) async { broadcasted = boc; }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('Existing V4 recovery remains valid and V5 uses a distinct address', () async {
    final old = WalletVault();
    final v5 = WalletVault(version: 5);
    await old.create(words, password);
    final loaded = (await old.load())!;
    expect(old.addressFor(loaded).address, 'UQAbdcDW9iOCacq_J5EMkPuMxK7Yqqs_fRnPwaxrDn0SO2Dt');
    expect(v5.addressFor(loaded).toRawAddress(), isNot(old.addressFor(loaded).toRawAddress()));
    final before = v5.addressFor(loaded).toRawAddress();
    final restored = (await v5.load())!;
    expect(v5.addressFor(restored).toRawAddress(), before);
    expect(await old.pending(), isNull);
    expect(await v5.pending(), isNull);
  });

  test('V5 service keeps finite initial expiry and distinct pending state (mock network)', () async {
    final old = WalletVault();
    final v5 = WalletVault(version: 5);
    await old.create(words, password);
    final wallet = (await v5.load())!;
    final address = v5.addressFor(wallet);
    final api = _OfflineApi();
    addTearDown(api.close);
    final service = TonService(v5, api);
    final transfer = Transfer.parse(recipient, '0.1', '', address);
    final quote = await service.prepare(wallet, transfer);
    expect(api.checked, address.address);
    final slice = quote.order.payload.beginParse();
    expect(slice.loadUint32(), WalletV5AuthType.external.tag);
    expect(slice.loadUint32(), 0x7fffff11);
    expect(slice.loadUint32(), quote.order.expires);
    expect(slice.loadUint32(), 0);
    await service.send(quote, password);
    expect(api.broadcasted, isNotNull);
    expect(await old.pending(), isNull);
    expect(await old.hasOtherPending(), isTrue);
    final pending = jsonDecode((await v5.pending())!);
    expect(pending['to'], transfer.recipient.address);
    await expectLater(old.switchAccount(), throwsA(isA<WalletError>()));
  });
}
