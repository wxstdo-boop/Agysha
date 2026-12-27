import 'dart:convert';

import 'package:agysha_wallet_devnet/devnet_wallet.dart';
import 'package:agysha_wallet_devnet/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const address = '0x0000000000000000000000000000000000000001';

class FakeSession implements TestWalletSession {
  FakeSession({this.configured = true});

  @override
  final bool configured;
  int loginCalls = 0;
  int logoutCalls = 0;
  bool failLogout = false;

  @override
  Future<String?> restore() async => address;
  @override
  Future<String> signIn() async {
    loginCalls++;
    return address;
  }

  @override
  Future<void> signOut() async {
    logoutCalls++;
    if (failLogout) throw StateError('private exception');
  }

  @override
  Future<void> browserResumed() async {}
}

http.Response reply(Object result, Object? id) => http.Response(
  jsonEncode({'jsonrpc': '2.0', 'result': result, 'id': id}),
  200,
);

void main() {
  test('balance reader verifies Sepolia and uses read-only methods', () async {
    final methods = <String>[];
    final reader = SepoliaBalanceReader(
      MockClient((request) async {
        final json = jsonDecode(request.body) as Map<String, dynamic>;
        methods.add(json['method'] as String);
        expect(request.url.host, 'ethereum-sepolia-rpc.publicnode.com');
        if (json['method'] == 'eth_chainId')
          return reply('0xaa36a7', json['id']);
        expect(json['params'], [address, 'latest']);
        return reply('0xde0b6b3a7640000', json['id']);
      }),
    );
    expect(await reader.balance(address), BigInt.from(10).pow(18));
    expect(methods, ['eth_chainId', 'eth_getBalance']);
  });

  test('wrong network rejects before address is queried', () async {
    var count = 0;
    final reader = SepoliaBalanceReader(
      MockClient((request) async {
        count++;
        return reply('0x1', 1);
      }),
    );
    await expectLater(reader.balance(address), throwsFormatException);
    expect(count, 1);
  });

  test('malformed public address is rejected without network', () async {
    final reader = SepoliaBalanceReader(
      MockClient((request) async {
        fail('Invalid public address must not be sent');
      }),
    );
    await expectLater(reader.balance('not-an-address'), throwsFormatException);
  });

  test('wei precision does not round a nonzero balance to zero', () {
    expect(
      SepoliaBalanceReader.formatEther(BigInt.one),
      '0.000000000000000001',
    );
  });

  testWidgets('disabled build has no sign-in action', (tester) async {
    final session = FakeSession(configured: false);
    await tester.pumpWidget(
      WalletDemoApp(
        session: session,
        client: MockClient((_) async => fail('No request')),
      ),
    );
    expect(find.text('Войти через Google'), findsNothing);
    expect(session.loginCalls, 0);
  });

  testWidgets(
    'login, explicit balance query and logout clear displayed account',
    (tester) async {
      final session = FakeSession();
      var queries = 0;
      await tester.pumpWidget(
        WalletDemoApp(
          session: session,
          client: MockClient((request) async {
            queries++;
            final json = jsonDecode(request.body) as Map<String, dynamic>;
            return reply(
              json['method'] == 'eth_chainId' ? '0xaa36a7' : '0x1',
              json['id'],
            );
          }),
        ),
      );
      await tester.tap(find.text('Войти через Google'));
      await tester.pumpAndSettle();
      expect(find.text(address), findsOneWidget);
      expect(queries, 0);
      await tester.tap(find.text('Проверить тестовый баланс'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('0.000000000000000001 SEP ETH'),
        findsOneWidget,
      );
      expect(queries, 2);
      await tester.tap(find.text('Выйти из тестовой сессии'));
      await tester.pumpAndSettle();
      expect(find.text(address), findsNothing);
      expect(find.textContaining('SEP ETH'), findsNothing);
      expect(session.logoutCalls, 1);
    },
  );

  testWidgets(
    'failed logout masks account and allows retry without leaking exceptions',
    (tester) async {
      final session = FakeSession()..failLogout = true;
      await tester.pumpWidget(
        WalletDemoApp(
          session: session,
          client: MockClient((_) async => fail('No request')),
        ),
      );
      await tester.tap(find.text('Войти через Google'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Выйти из тестовой сессии'));
      await tester.pumpAndSettle();
      expect(find.text(address), findsNothing);
      expect(find.textContaining('private exception'), findsNothing);
      expect(find.text('Войти через Google'), findsNothing);
      expect(find.text('Выйти из тестовой сессии'), findsOneWidget);
      session.failLogout = false;
      await tester.tap(find.text('Выйти из тестовой сессии'));
      await tester.pumpAndSettle();
      expect(find.text('Войти через Google'), findsOneWidget);
    },
  );
}
