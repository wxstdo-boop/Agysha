import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/pin_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/ton_service.dart';
import 'package:agysha/services/wallet_receipts.dart';
import 'package:agysha/services/ton_wallet.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ton_dart/ton_dart.dart';

// Публичный тестовый вектор @ton/crypto и @ton/ton. Никогда не пополнять.
const _words =
    'awkward toe accident february food truck voice drill oven tilt job erase warrior course hotel chimney hazard noble express buddy barely matter youth glory';
const _address = 'UQAbdcDW9iOCacq_J5EMkPuMxK7Yqqs_fRnPwaxrDn0SO2Dt';
const _recipient = 'UQCXhTIYi7zucgALWCxYRAHjwJbLDyZVUZVOa-FzD7UA5P5O';
const _password = 'sample password';
final _error = throwsA(isA<WalletError>());

void main() {
  test('GRAM dust is hidden only in the balance label', () {
    expect(formatGramBalance(BigInt.from(10)), '0');
    expect(formatGramBalance(BigInt.from(5000000)), '0');
    expect(formatGramBalance(BigInt.from(5000001)), '0.005000001');
    expect(formatTon(BigInt.from(10)), '0.00000001');
    expect(formatTon(BigInt.from(10), decimals: 6), '0.00001');
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('Входящие без повторов и прошлых операций, после финализации', () async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    final notices = <String>[];
    WalletActivity row(
      String id, {
      bool ok = true,
      bool incoming = true,
      bool finalised = true,
    }) => (
      id: id,
      recipient: _address,
      asset: 'USDT',
      amount: '2.07',
      timestamp: 5,
      success: ok,
      finalised: finalised,
      incoming: incoming,
    );
    Future<void> notify(int id, String amount) async {
      notices.add(amount);
    }

    await processReceipts('a', [
      row('old'),
      row('new', finalised: false),
    ], notify);
    expect(notices, isEmpty);
    final items = [
      row('new'),
      row('new'),
      row('old'),
      row('failed', ok: false),
      row('out', incoming: false),
    ];
    await processReceipts('a', items, notify);
    await processReceipts('a', items, notify);
    expect(notices, ['+2.07 USDT']);
  });
  test(
    'Для нового импортированного ключа пароль от четырёх символов',
    () async {
      final vault = WalletVault();
      await expectLater(vault.create(_words, '123'), _error);
      await vault.create(_words, '1234');
      expect((await vault.load())!.address.address, _address);
      await expectLater(vault.sign('0000', List.filled(32, 0)), _error);
      expect(await vault.sign('1234', List.filled(32, 0)), hasLength(64));
    },
  );
  test(
    'История распознаёт собственные TON и USDT, игнорирует поддельные и сторонние токены',
    () async {
      final owner = TonAddress(_address).toRawAddress();
      final peer = TonAddress(_recipient).toRawAddress();
      final master = TonAddress(usdtMaster).toRawAddress();
      Map<String, dynamic> row(
        String type,
        String id,
        Map<String, String> details,
      ) => {
        'type': type,
        'action_id': id,
        'success': id != 'failed',
        'finality': 'finalized',
        'end_utime': 1729280048,
        'details': details,
      };
      final api = TonCenter(
        MockClient((request) async {
          if (request.url.path == '/api/v3/jetton/wallets') {
            return http.Response(
              jsonEncode({
                'jetton_wallets': [
                  {
                    'owner': owner,
                    'jetton': master,
                    'address': peer,
                    'balance': '1000001',
                  },
                ],
              }),
              200,
            );
          }
          expect(request.url.path, '/api/v3/actions');
          expect(request.url.queryParameters['account'], _address);
          return http.Response(
            jsonEncode({
              'actions': [
                row('jetton_transfer', 'fake', {
                  'asset': peer,
                  'amount': '1000000',
                  'sender': peer,
                  'receiver': owner,
                }),
                row('jetton_transfer', 'wrong-wallet', {
                  'asset': master,
                  'amount': '1234567',
                  'sender': peer,
                  'receiver': owner,
                  'receiver_jetton_wallet': owner,
                }),
                row('ton_transfer', 'tiny', {
                  'source': peer,
                  'destination': owner,
                  'value': '1000000',
                })..remove('finality'),
                row('ton_transfer', 'dust', {
                  'source': peer,
                  'destination': owner,
                  'value': '5000000',
                }),
                row('jetton_transfer', 'micro', {
                  'receiver_jetton_wallet': peer,
                  'asset': master,
                  'amount': '5000',
                  'sender': peer,
                  'receiver': owner,
                }),
                row('jetton_transfer', 'ok', {
                  'receiver_jetton_wallet': peer,
                  'asset': master,
                  'amount': '1000001',
                  'sender': peer,
                  'receiver': owner,
                }),
                row('ton_transfer', 'failed', {
                  'source': owner,
                  'destination': peer,
                  'value': '100000000',
                }),
                row('ton_transfer', 'received', {
                  'source': master,
                  'destination': owner,
                  'value': '20000000',
                }),
                row('jetton_transfer', 'sent', {
                  'sender': owner,
                  'receiver': peer,
                  'asset': master,
                  'amount': '2000000',
                }),
                for (var i = 0; i < 5; i++)
                  row('ton_transfer', 'older$i', {
                    'source': owner,
                    'destination': peer,
                    'value': '100000000',
                  }),
                row('ton_transfer', 'other', {
                  'source': master,
                  'destination': peer,
                  'value': '200000000',
                }),
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      final items = await api.activity(_address);
      expect(items.map((e) => e.id), [
        'ok',
        'failed',
        'received',
        'sent',
        'older0',
        'older1',
        'older2',
        'older3',
        'older4',
      ]);
      expect(items.first.amount, '1.000001');
      expect(items.first.incoming, isTrue);
      expect(TonAddress(items.first.recipient).toRawAddress(), peer);
      expect(TonAddress(items.last.recipient).toRawAddress(), peer);
      expect(TonAddress(items[2].recipient).toRawAddress(), master);
      expect(TonAddress(items[3].recipient).toRawAddress(), peer);
      expect(items.last.amount, '0.1');
      expect(items.last.incoming, isFalse);
      expect(items[1].success, isFalse);
    },
  );
  test(
    'Публичный курс USDT без адреса, устаревшие цены отбрасываются',
    () async {
      var age = 10;
      final api = TonCenter(
        MockClient((request) async {
          expect(request.url.host, 'api.coingecko.com');
          expect(request.url.queryParameters, {
            'ids': 'tether',
            'vs_currencies': 'rub',
            'include_last_updated_at': 'true',
          });
          return http.Response(
            jsonEncode({
              'tether': {
                'rub': 81.71,
                'last_updated_at':
                    DateTime.now().millisecondsSinceEpoch ~/ 1000 - age,
              },
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      expect(await api.rubKopecks(), 8171);
      expect(api.recentRubKopecks, 8171);
      age = 1000;
      expect(await api.rubKopecks(), isNull);
      final fallback = TonCenter(
        MockClient((request) async {
          if (request.url.host != 'api.coinpaprika.com') {
            return http.Response('', 429);
          }
          return http.Response(
            jsonEncode({
              'id': 'usdt-tether',
              'symbol': 'USDT',
              'last_updated': DateTime.now().toUtc().toIso8601String(),
              'quotes': {
                'RUB': {'price': 80.04},
              },
            }),
            200,
          );
        }),
      );
      addTearDown(fallback.close);
      expect(await fallback.displayRate(), 8004);
    },
  );
  test(
    'В TON учитываются все девять цифр и не подменяется ошибочный ответ',
    () async {
      var balance = '2000000001';
      var secondary = '0';
      final api = TonCenter(
        MockClient((request) async {
          if (request.url.path == '/api/v2/getAddressBalance') {
            expect(request.url.queryParameters['address'], _address);
            return http.Response(
              jsonEncode({'ok': true, 'result': secondary}),
              200,
            );
          }
          expect(request.url.path, '/api/v2/getWalletInformation');
          return http.Response(
            jsonEncode({
              'ok': true,
              'result': {
                'balance': balance,
                'seqno': 31,
                'wallet_type': 'wallet v4 r2',
                'account_state': 'active',
              },
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      expect(formatTon((await api.account(_address)).balance), '2.000000001');
      balance = '0';
      expect(await api.displayTonBalance(_address), BigInt.zero);
      secondary = '1';
      await expectLater(api.displayTonBalance(_address), _error);
      balance = '-1';
      await expectLater(api.account(_address), _error);
    },
  );

  test('Старое устройство занимает одно место без отправки адреса', () async {
    FlutterSecureStorage.setMockInitialValues({
      'agysha_ton_device_v1': 'local-only',
    });
    final methods = <String>[];
    final quota = WalletQuota(
      client: MockClient((request) async {
        methods.add(request.method);
        expect(request.body, isEmpty);
        expect(request.url.query, isEmpty);
        return http.Response('{"used":1,"limit":1000,"accepted":true}', 200);
      }),
    );
    expect(await WalletVault(quota: quota).reportedCount(), 1);
    expect(await WalletVault(quota: quota).reportedCount(), 1);
    expect(methods, ['POST', 'GET']);
  });
  test('После 429 повторяется только чтение баланса', () async {
    var calls = 0;
    final api = TonCenter(
      MockClient((request) async {
        calls++;
        if (request.method == 'POST' || calls == 1) {
          return http.Response('', 429);
        }
        return http.Response('{"jetton_wallets":[]}', 200);
      }),
    );
    addTearDown(api.close);
    expect((await api.usdt(_address)).balance, BigInt.zero);
    expect(calls, 2);
    await expectLater(api.broadcast('test'), _error);
    expect(calls, 3);
    for (final (code, key) in [
      (400, 'tonRelayRejected'),
      (408, 'tonNetwork'),
      (503, 'tonNetwork'),
    ]) {
      var sent = 0;
      final relay = TonCenter(
        MockClient((_) async {
          sent++;
          return http.Response('', code);
        }),
      );
      addTearDown(relay.close);
      await expectLater(
        relay.broadcast('test'),
        throwsA(isA<WalletError>().having((e) => e.message, 'message', key)),
      );
      expect(sent, 1);
    }
  });
  test(
    'Без места нет нового адреса, повторная заявка использует тот же номер',
    () async {
      final requests = <String>[];
      final vault = WalletVault(
        quota: WalletQuota(
          client: MockClient((request) async {
            expect(request.url.path, '/v1/reserve');
            expect(request.body, isEmpty);
            requests.add(request.headers['X-Reservation']!);
            return requests.length == 1
                ? http.Response('', 503)
                : http.Response(
                    '{"used":1000,"limit":1000,"accepted":false}',
                    409,
                  );
          }),
        ),
      );
      for (final key in ['tonQuotaOffline', 'tonQuotaFull']) {
        await expectLater(
          vault.openOrCreate(),
          throwsA(isA<WalletError>().having((e) => e.message, 'причина', key)),
        );
        expect(await vault.hasDevice(), isFalse);
      }
      expect(requests.first, hasLength(64));
      expect(requests.last, requests.first);
      await vault.create(_words, _password);
      expect((await vault.openOrCreate()).address.address, _address);
      expect(requests, hasLength(2));
    },
  );

  test('Две чистые установки создают разные кошельки и не передают ключи серверу', () async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    final reservations = <String>[];
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/reserve');
      expect(request.method, 'POST');
      expect(request.body, isEmpty);
      final id = request.headers['X-Reservation']!;
      expect(id, matches(RegExp(r'^[0-9a-f]{64}$')));
      reservations.add(id);
      return http.Response('{"used":1,"limit":1000,"accepted":true}', 200);
    });
    addTearDown(client.close);
    final first = WalletVault(quota: WalletQuota(client: client));
    final firstWallet = await first.openOrCreate();
    expect((await first.openOrCreate()).address.address, firstWallet.address.address);

    // Simulate fresh storage on another device. No real device is cleared.
    FlutterSecureStorage.setMockInitialValues({});
    final second = WalletVault(quota: WalletQuota(client: client));
    final secondWallet = await second.openOrCreate();
    expect(secondWallet.address.address, isNot(firstWallet.address.address));
    expect((await second.openOrCreate()).address.address, secondWallet.address.address);
    expect(reservations, hasLength(2));
    expect(reservations[0], isNot(reservations[1]));
  });

  test(
    'Имя кошелька хранится отдельно для каждого адреса, до 20 символов',
    () async {
      final vault = WalletVault();
      await vault.rename(_address, '🦊' * 20);
      expect(await WalletVault().name(_address), '🦊' * 20);
      expect(await vault.name(_recipient), isNull);
      await expectLater(vault.rename(_address, 'а' * 21), _error);
    },
  );

  test(
    'Один адрес на два открытия, общий PIN для слов и подписи, запрет обхода привязки',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('agysha/ton_privacy');
      var allow = false;
      var prompts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        prompts++;
        return call.method == 'authenticate' && allow;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var reservations = 0;
      final vault = WalletVault(
        quota: WalletQuota(
          client: MockClient((request) async {
            reservations++;
            expect(request.method, reservations == 1 ? 'POST' : 'GET');
            return http.Response(
              '{"used":1000,"limit":1000,"accepted":true}',
              200,
            );
          }),
        ),
      );
      final wallets = await Future.wait([
        vault.openOrCreate(),
        WalletVault().openOrCreate(),
      ]);
      expect(reservations, 1);
      expect(await vault.reportedCount(), 1000);
      expect(reservations, 2);
      final wallet = wallets.first;
      expect(wallet.address.address, wallets.last.address.address);
      expect(await vault.isDevice(), true);
      final order = TonOrder(
        wallet,
        Transfer.parse(_recipient, '1', '', wallet.address),
        0,
        1800000000,
        deploy: true,
      );
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
      await expectLater(vault.recovery('2468'), _error);
      expect((await vault.recovery('')).split(' '), hasLength(24));
      expect(order.signed(await vault.sign('', order.payload.hash())).init, isNotNull);
      await PinService.setPin('2468');
      await expectLater(vault.recovery('1111'), _error);
      expect((await vault.recovery('2468')).split(' '), hasLength(24));
      expect(prompts, 0);
      await expectLater(vault.sign('', order.payload.hash()), _error);
      allow = true;
      expect((await vault.recovery('2468')).split(' '), hasLength(24));
      allow = false;
      expect((await vault.recovery('2468')).split(' '), hasLength(24));
      await PinService.removePin();
      await expectLater(vault.sign('', order.payload.hash()), _error);
      await expectLater(vault.recovery(''), _error);
      await PinService.setPin('1357');
      await expectLater(vault.recovery('1357'), _error);
      await expectLater(vault.sign('', order.payload.hash()), _error);
      expect(prompts, 0);
      await expectLater(vault.rebindPin(), _error);
      allow = true;
      await vault.rebindPin();
      allow = false;
      expect((await vault.recovery('1357')).split(' '), hasLength(24));
      expect(order.signed(await vault.sign('1357', order.payload.hash())).init, isNotNull);
      for (var i = 0; i < 5; i++) {
        await expectLater(vault.recovery('0000'), _error);
      }
      allow = true;
      await expectLater(
        vault.recovery('1357'),
        throwsA(
          isA<WalletError>().having((e) => e.message, 'пауза', 'tonPinWait'),
        ),
      );
      await expectLater(vault.sign('1357', order.payload.hash()), _error);
      await vault.create(_words, _password);
      expect((await vault.openOrCreate()).address.address, _address);
      await vault.switchAccount();
      expect((await vault.load())!.address.address, wallet.address.address);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'USDT TEP-74 хранит миллионные доли, получателя, возврат газа и комментарий',
    () {
      final owner = TonAddress(_address);
      expect(() => parseTon('0.0000001', usdt: true), _error);
      final transfer = Transfer.parse(
        _recipient,
        '1,234567',
        'тест',
        owner,
        usdt: true,
      );
      final native = Transfer.parse(_recipient, '0.01', '001924', owner);
      final body = native.messageBody(owner).beginParse();
      expect(body.loadUint32(), 0);
      expect(body.loadStringTail(), '001924');
      expect(transfer.label, '1.234567 USDT');
      expect(transfer.attached, parseTon('0.05'));
      final slice = transfer.messageBody(owner).beginParse();
      expect(slice.loadUint32(), 0x0f8a7ea5);
      slice.skip(64);
      expect(slice.loadCoins(), BigInt.from(1234567));
      expect(
        slice.loadAddress().toRawAddress(),
        TonAddress(_recipient).toRawAddress(),
      );
      expect(slice.loadAddress().toRawAddress(), owner.toRawAddress());
      expect(slice.loadBit(), false);
      expect(slice.loadCoins(), BigInt.one);
      expect(slice.loadBit(), true);
      final memo = slice.loadRef().beginParse();
      expect(memo.loadUint32(), 0);
      expect(memo.loadStringTail(), 'тест');
    },
  );

  test('USDT блокирует расхождение адресов TonAPI и Toncenter', () async {
    final jetton = TonAddress(usdtMaster).toRawAddress().toLowerCase();
    final api = TonCenter(
      MockClient(
        (request) async => http.Response(
          jsonEncode(
            request.url.host == 'toncenter.com'
                ? {
                    'jetton_wallets': [
                      {
                        'owner': _address,
                        'jetton': jetton,
                        'address': _recipient,
                        'balance': '2000000',
                      },
                    ],
                  }
                : {
                    'balance': '2000000',
                    'wallet_address': {
                      'address': TonAddress(_address).toRawAddress(),
                    },
                    'jetton': {'address': jetton, 'decimals': 6},
                  },
          ),
          200,
        ),
      ),
    );
    addTearDown(api.close);
    await expectLater(
      api.checkUsdt(_address, BigInt.one),
      throwsA(
        isA<WalletError>().having((e) => e.message, 'причина', 'tonJetton'),
      ),
    );
  });

  test('Суммы хранятся в нанотонах без округления', () {
    for (final text in [
      '0',
      '-1',
      '+3',
      '1e3',
      '1.0000000001',
      'NaN',
      '',
      '1,0.2',
    ]) {
      expect(() => parseTon(text), _error);
    }
    expect(parseTon('0,000000001'), BigInt.one);
    expect(formatTon(parseTon('9876543210.123456789')), '9876543210.123456789');
  });

  test(
    'Отсекаются testnet, адрес без контрольной суммы, опечатки, сжигание и самоперевод',
    () {
      final sender = TonAddress(_address);
      final to = TonAddress(_recipient);
      for (final address in [
        to.toFriendly(testOnly: true).address,
        to.toRawAddress(),
        '${_recipient.substring(0, 47)}A',
        'UQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAJKZ',
        sender.toFriendly(bounceable: true).address,
      ]) {
        expect(() => Transfer.parse(address, '1', '', sender), _error);
      }
      expect(() => Transfer.parse(_recipient, '1', 'я' * 61, sender), _error);
    },
  );

  test(
    'Восстановление V4R2, шифрование, подпись и формат совместимы с @ton/ton',
    () async {
      final vault = WalletVault();
      await vault.create(_words, _password);
      final wallet = (await vault.load())!;
      expect(wallet.address.address, _address);
      expect(
        (await const FlutterSecureStorage().readAll()).toString(),
        isNot(contains('awkward')),
      );
      final transfer = Transfer.parse(
        _recipient,
        '1.234567809',
        'тест',
        wallet.address,
      );
      final order = TonOrder(wallet, transfer, 42, 1800000000, deploy: false);
      expect(
        base64Encode(order.payload.hash()),
        'eDIOnOYiW1zWj7DwXpwl/D8HErzd+qfEcxqHPnn9rSg=',
      );
      await expectLater(vault.sign('wrong', order.payload.hash()), _error);
      final signature = await vault.sign(_password, order.payload.hash());
      final message = order.signed(signature);
      expect(message.init, isNull);
      expect(
        Message.deserialize(message.serialize().beginParse()).body.hash(),
        message.body.hash(),
      );
      expect(
        () => TonOrder(
          wallet,
          transfer,
          43,
          1800000000,
          deploy: false,
        ).signed(signature),
        _error,
      );
    },
  );

  test('Новая фраза из 24 слов восстанавливает кошелёк', () async {
    final words = await generatePhrase();
    expect(words.split(' '), hasLength(24));
    final vault = WalletVault();
    await vault.create(words.replaceAll(' ', '  \n '), _password);
    expect((await vault.load())!.address.address, startsWith('UQ'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'Первый перевод: оценка без подписи, одно вещание, неизвестный результат защищён от повтора',
    () async {
      final vault = WalletVault();
      await vault.create(_words, _password);
      final wallet = (await vault.load())!;
      var broadcasts = 0;
      var balance = 1000000000;
      String? bodyHash;
      final api = TonCenter(
        MockClient((request) async {
          expect(request.url.host, 'toncenter.com');
          expect(request.body, isNot(contains(_password)));
          expect(request.body, isNot(contains('awkward')));
          http.Response ok(Object result) =>
              http.Response(jsonEncode({'ok': true, 'result': result}), 200);
          switch (request.url.pathSegments.last) {
            case 'getWalletInformation':
              return ok({
                'account_state': 'uninitialized',
                'balance': '$balance',
              });
            case 'estimateFee':
              final data = jsonDecode(request.body);
              expect(data['ignore_chksig'], true);
              expect(data['init_code'], isNotEmpty);
              expect(data['init_data'], isNotEmpty);
              expect(
                Cell.fromBase64(data['body']).beginParse().loadBuffer(64),
                List.filled(64, 0),
              );
              return ok({
                'source_fees': {
                  'in_fwd_fee': 1,
                  'storage_fee': 2,
                  'gas_fee': 3,
                  'fwd_fee': 4,
                },
              });
            case 'sendBocReturnHash':
              broadcasts++;
              final msg = Message.deserialize(
                Cell.fromBase64(jsonDecode(request.body)['boc']).beginParse(),
              );
              expect(msg.init, isNotNull);
              bodyHash = base64Encode(msg.body.hash());
              throw http.ClientException('timeout');
            case 'getTransactions':
              return ok([
                {
                  'in_msg': {'body_hash': bodyHash},
                  'out_msgs': [{}],
                },
              ]);
            default:
              fail('Лишний запрос');
          }
        }),
      );
      final service = TonService(vault, api);
      final transfer = Transfer.parse(_recipient, '1', '', wallet.address);
      await expectLater(service.prepare(wallet, transfer), _error);
      balance += 1000000;
      final quote = await service.prepare(wallet, transfer);
      expect(quote.fee, BigInt.from(10));
      final sending = service.send(quote, _password);
      await expectLater(service.send(quote, _password), _error);
      await expectLater(
        sending,
        throwsA(
          isA<WalletError>().having((e) => e.message, 'статус', 'tonUnknown'),
        ),
      );
      expect(await vault.pending(), isNotNull);
      await expectLater(TonService(vault, api).send(quote, _password), _error);
      expect(broadcasts, 1);
      expect((await service.checkPending(_address))?.key, 'tonRecorded');
      expect(await vault.pending(), isNull);
      api.close();
    },
  );
}
