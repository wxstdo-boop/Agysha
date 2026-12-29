import 'dart:convert';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/ton_wallet_screen.dart';
import 'package:agysha/services/prefs.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agysha/services/ton_service.dart';
import 'package:agysha/services/ton_wallet.dart';
import 'package:agysha/services/ton_v5_capabilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ton_dart/ton_dart.dart';

TonAddress addr(String digit) => TonAddress('0:${List.filled(64, digit).join()}');
const recipient = 'UQCXhTIYi7zucgALWCxYRAHjwJbLDyZVUZVOa-FzD7UA5P5O';
class TestVault extends WalletVault {
  TestVault() : super(version: 5);
  final key = TonPrivateKey.fromBytes(List<int>.filled(32, 7));
  String? saved;
  int signatures = 0;
  @override
  Future<bool> isDevice() async => false;
  @override
  Future<bool> hasDevice() async => false;
  @override
  Future<bool> hasImported() async => true;
  @override
  Future<WalletV4?> load() async => WalletV4.create(publicKey: key.toPublicKey().toBytes());
  @override
  Future<String?> pending() async => saved;
  @override
  Future<bool> hasOtherPending() async => false;
  @override
  Future<void> savePending(String? value) async { saved = value; }
  @override
  Future<List<int>> sign(String password, List<int> digest) async {
    signatures++;
    return key.sign(digest);
  }
}

class TestApi extends TonCenter {
  TestApi([http.Client? client])
    : super(
        client ?? MockClient((_) async => throw StateError('Unexpected HTTP')),
      );
  final jetton = addr('2');
  final relay = addr('3');
  bool malformed = false;
  bool rejectSubmit = false;
  int submissions = 0;
  String? submitted;
  final checks = <BigInt>[];
  @override
  Future<Account> accountV5(String address) async => (balance: BigInt.zero, seqno: 0, deploy: true);
  @override
  Future<TonAddress> checkUsdt(String owner, BigInt amount) async {
    checks.add(amount);
    return jetton;
  }
  @override
  Future<TonGaslessCapabilities> gaslessConfig() async => TonGaslessCapabilities.fromJson({
    'relay_address': relay.toRawAddress(),
    'gas_jettons': [{'master_id': TonAddress(usdtMaster).toRawAddress()}],
  });
  @override
  Future<Object?> estimateGasless({required TonAddress owner, required List<int> publicKey, required Cell message}) async {
    final principal = MessageRelaxed.deserialize(message.beginParse()).body;
    final slice = principal.beginParse();
    expect(slice.loadUint32(), 0x0f8a7ea5);
    slice.loadUint64();
    expect(slice.loadCoins(), BigInt.from(1000000));
    expect(slice.loadAddress().toRawAddress(), TonAddress(recipient).toRawAddress());
    expect(slice.loadAddress().toRawAddress(), relay.toRawAddress());
    final fee = beginCell().storeUint(0x0f8a7ea5, 32).storeUint(2, 64)
      .storeCoins(BigInt.from(10000)).storeAddress(malformed ? addr('4') : relay)
      .storeAddress(owner).storeBit(0).storeCoins(BigInt.zero).storeBit(0).endCell();
    return {
      'from': owner.toRawAddress(), 'relay_address': relay.toRawAddress(),
      'protocol_name': 'gasless', 'valid_until': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 120,
      'commission': '10000', 'messages': [
        {'address': jetton.toRawAddress(), 'amount': '50000000', 'payload': fee.toHex()},
        {'address': jetton.toRawAddress(), 'amount': '50000000', 'payload': principal.toHex()},
      ],
    };
  }
  @override
  Future<void> broadcastGasless({required String bocHex, required List<int> publicKey}) async {
    submissions++;
    submitted = bocHex;
    if (rejectSubmit) throw const WalletError('tonNetwork');
  }
  @override
  Future<void> broadcast(String boc) async => fail('Unexpected ordinary broadcast');
}

void main() {
  testWidgets('V5 USDT send screen discloses exact fee before signing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    const channel = MethodChannel('agysha/ton_privacy');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) async => null);
    final vault = TestVault();
    final api = TestApi();
    addTearDown(vault.key.dispose);
    addTearDown(api.close);
    await tester.pumpWidget(LocaleProvider(locale: const Locale('ru'), child: MaterialApp(
      home: Scaffold(body: TonWalletScreen(action: TonAction.send, usdt: true, service: TonService(vault, api))),
    )));
    await tester.pumpAndSettle();
    final toggle = find.text('Оплатить комиссию в USDT (V5, тестовый режим)');
    expect(toggle, findsNothing);
    for (final entry in {'Recipient': recipient, 'Value': '1'}.entries) {
      final field = find.byKey(ValueKey(entry.key));
      await tester.ensureVisible(field);
      await tester.enterText(field, entry.value);
      await tester.pumpAndSettle();
    }
    final review = find.byKey(const ValueKey('wallet_action_Review'));
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Комиссия сети: 0.01 USDT'), findsOneWidget);
    expect(find.text('Итого: 1.01 USDT'), findsOneWidget);
    expect(find.text('Подписать и отправить USDT'), findsOneWidget);
    expect(vault.signatures, 0);
    expect(api.submissions, 0);
    await tester.pumpWidget(const SizedBox());
  });

  test('Mock V5 gasless confirmation signs only on send and locks uncertain transfer', () async {
    final vault = TestVault();
    final outgoing = <Map<String, String>>[];
    String? body;
    final api = TestApi(
      MockClient((request) async {
        expect(request.url.pathSegments.last, 'getTransactions');
        return http.Response(
          jsonEncode({
            'ok': true,
            'result': [
              {
                'in_msg': {'body_hash': body},
                'out_msgs': outgoing,
              },
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(vault.key.dispose);
    addTearDown(api.close);
    final wallet = (await vault.load())!;
    final owner = vault.addressFor(wallet);
    final transfer = Transfer.parse(recipient, '1', '', owner, usdt: true);
    final service = TonService(vault, api);
    final legacy = TonOrder(wallet, transfer, 0,
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + 120,
        deploy: true, version: 5, jetton: api.jetton);
    await expectLater(
      service.send((order: legacy, fee: BigInt.one), ''),
      throwsA(isA<WalletError>().having((e) => e.message, 'reason', 'tonGaslessQuote')),
    );
    expect(vault.signatures, 0);
    final quote = await service.prepare(wallet, transfer);
    expect(quote.fee, BigInt.from(10000));
    expect(quote.order.gasless!.actions, hasLength(2));
    expect(quote.order.payload.beginParse().loadUint32(), WalletV5AuthType.internal.tag);
    expect(api.checks.last, BigInt.from(1010000));
    expect(vault.signatures, 0);
    expect(api.submissions, 0);
    api.rejectSubmit = true;
    await expectLater(service.send(quote, ''), throwsA(isA<WalletError>()));
    expect(vault.signatures, 1);
    expect(api.submissions, 1);
    final message = Message.deserialize(Cell.fromHex(api.submitted!).beginParse());
    expect(message.body.beginParse().loadUint32(), WalletV5AuthType.internal.tag);
    expect(message.init, isNotNull);
    expect(jsonDecode(vault.saved!)['owner'], owner.toRawAddress());
    expect(jsonDecode(vault.saved!)['gasless'], true);
    await expectLater(service.send(quote, ''), throwsA(isA<WalletError>()));
    expect(api.submissions, 1);
    body = base64Encode(message.body.hash());
    outgoing.add({'body_hash': 'fee-only'});
    expect((await service.checkPending(owner.address))?.key, 'tonWaiting');
    expect(vault.saved, isNotNull);
    outgoing.add({'body_hash': quote.order.gasless!.principalHash});
    expect((await service.checkPending(owner.address))?.key, 'tonRecorded');
    expect(vault.saved, isNull);
    expect(api.submissions, 1);
  });

  test('Invalid fee recipient is rejected before signing', () async {
    final vault = TestVault();
    final api = TestApi()..malformed = true;
    addTearDown(vault.key.dispose);
    addTearDown(api.close);
    final wallet = (await vault.load())!;
    final service = TonService(vault, api);
    final transfer = Transfer.parse(recipient, '1', '', vault.addressFor(wallet), usdt: true);
    await expectLater(service.prepare(wallet, transfer), throwsA(isA<WalletError>()));
    expect(vault.signatures, 0);
    expect(api.submissions, 0);
  });

  test('Gasless requests encode exact API hex fields with no normal broadcast', () async {
    var calls = 0;
    final key = List<int>.filled(32, 7);
    final cell = beginCell().endCell();
    final api = TonCenter(MockClient((request) async {
      calls++;
      expect(request.url.host, 'tonapi.io');
      expect(request.method, 'POST');
      final body = jsonDecode(request.body);
      expect(body['wallet_public_key'], '07' * 32);
      if (calls == 1) {
        expect(request.url.path, '/v2/gasless/estimate/${TonAddress(usdtMaster).toRawAddress()}');
        expect(body['wallet_address'], addr('1').toRawAddress());
        expect(body['messages'], [{'boc': cell.toHex()}]);
        expect(body['throw_error_if_not_enough_jettons'], true);
      } else {
        expect(request.url.path, '/v2/gasless/send');
        expect(body['boc'], cell.toHex());
      }
      return http.Response('{"protocol_name":"gasless"}', 200);
    }));
    addTearDown(api.close);
    await api.estimateGasless(owner: addr('1'), publicKey: key, message: cell);
    await api.broadcastGasless(bocHex: cell.toHex(), publicKey: key);
    expect(calls, 2);
  });
}
