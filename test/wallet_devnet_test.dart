import 'dart:convert';

import 'package:agysha/services/wallet_devnet.dart';
import 'package:agysha/screens/wallet_screen.dart';
import 'package:agysha/services/wallet_devnet_session.dart';
import 'package:material_ui/material_ui.dart';
import 'package:agysha/widgets/wallet_devnet_card.dart';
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
        if (json['method'] == 'eth_chainId') {
          return reply('0xaa36a7', json['id']);
        }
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

  Future<void> tapVisible(WidgetTester tester, String label) async {
    final target = find.text(label);
    final scroll = find
        .descendant(
          of: find.byType(WalletScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, 160, scrollable: scroll);
    }
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('standard wallet contains no test feature or login', (
    tester,
  ) async {
    expect(createWalletDevnetSession().configured, isFalse);
    await tester.pumpWidget(const MaterialApp(home: WalletScreen()));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('AGYЛЁК🦊'), findsOneWidget);
    expect(find.byType(WalletDevnetCard), findsNothing);
    expect(find.text('Войти через Google'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'main wallet test mode: explicit login, test balance and logout',
    (tester) async {
      final session = FakeSession();
      var queries = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: WalletScreen(
            devnetSession: session,
            devnetBalanceClient: MockClient((request) async {
              queries++;
              final json = jsonDecode(request.body) as Map<String, dynamic>;
              return reply(
                json['method'] == 'eth_chainId' ? '0xaa36a7' : '0x1',
                json['id'],
              );
            }),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('MetaMask • тестовый кошелёк'), findsOneWidget);
      expect(session.loginCalls, 0);
      expect(queries, 0);
      await tapVisible(tester, 'Войти через Google');
      expect(find.text(address), findsOneWidget);
      expect(queries, 0);
      await tapVisible(tester, 'Проверить тестовый баланс');
      expect(
        find.textContaining('0.000000000000000001 SEP ETH'),
        findsOneWidget,
      );
      expect(queries, 2);
      await tapVisible(tester, 'Выйти из тестовой сессии');
      expect(find.text(address), findsNothing);
      expect(find.textContaining('SEP ETH'), findsNothing);
      expect(session.logoutCalls, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('restore action is explicit and does not request balance', (
    tester,
  ) async {
    final session = FakeSession();
    await tester.pumpWidget(
      MaterialApp(
        home: WalletScreen(
          devnetSession: session,
          devnetBalanceClient: MockClient(
            (_) async => fail('Unexpected balance request'),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text(address), findsNothing);
    await tapVisible(tester, 'Восстановить тестовую сессию');
    expect(find.text(address), findsOneWidget);
    expect(session.loginCalls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'failed logout masks account and allows retry without leaking exceptions',
    (tester) async {
      final session = FakeSession()..failLogout = true;
      await tester.pumpWidget(
        MaterialApp(
          home: WalletScreen(
            devnetSession: session,
            devnetBalanceClient: MockClient((_) async => fail('No request')),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await tapVisible(tester, 'Войти через Google');
      final before = tester.getSize(find.byType(WalletDevnetCard)).height;
      await tapVisible(tester, 'Выйти из тестовой сессии');
      expect(find.text(address), findsNothing);
      expect(find.textContaining('private exception'), findsNothing);
      expect(find.text('Войти через Google'), findsNothing);
      expect(find.text('Выйти из тестовой сессии'), findsOneWidget);
      expect(
        tester.getSize(find.byType(WalletDevnetCard)).height,
        greaterThanOrEqualTo(before),
      );
      session.failLogout = false;
      await tapVisible(tester, 'Выйти из тестовой сессии');
      expect(session.logoutCalls, 2);
      // A confirmed logout may shrink the card above the current viewport.
      // Scroll back to it before asserting the account-free state.
      final login = find.text('Войти через Google');
      if (login.evaluate().isEmpty) {
        final scroll = find
            .descendant(
              of: find.byType(WalletScreen),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(login, -160, scrollable: scroll);
      }
      expect(login, findsOneWidget);
      expect(find.text(address), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
