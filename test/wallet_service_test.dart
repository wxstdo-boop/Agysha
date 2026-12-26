import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/wallet_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await WalletService.instance.resetForTesting();
  });

  test('пополнение сохраняет баланс и историю', () async {
    final wallet = WalletService.instance;
    expect(await wallet.topUp(12550), isTrue);
    expect(wallet.balanceCents, 12550);
    expect(wallet.transactions, hasLength(1));
    expect(wallet.transactions.first.amountCents, 12550);
  });

  test('P2P-перевод списывает баланс только при достаточных средствах', () async {
    final wallet = WalletService.instance;
    await wallet.topUp(10000);

    expect(
      await wallet.sendP2P(amountCents: 2500, recipient: '+7 900 000-00-00'),
      isTrue,
    );
    expect(wallet.balanceCents, 7500);
    expect(
      await wallet.sendP2P(amountCents: 8000, recipient: 'Друг'),
      isFalse,
    );
    expect(wallet.balanceCents, 7500);
  });

  test('входящий P2P-платёж увеличивает баланс и сохраняется', () async {
    final wallet = WalletService.instance;
    expect(
      await wallet.receiveP2P(amountCents: 3200, sender: 'Мария'),
      isTrue,
    );
    expect(wallet.balanceCents, 3200);
    expect(wallet.transactions.first.title, 'P2P-поступление');
  });

  test('вывод списывает баланс и сохраняет назначение', () async {
    final wallet = WalletService.instance;
    await wallet.topUp(5000);
    expect(
      await wallet.withdraw(amountCents: 1500, destination: 'Карта •••• 1234'),
      isTrue,
    );
    expect(wallet.balanceCents, 3500);
    expect(wallet.transactions.first.subtitle, 'Карта •••• 1234');
  });
}
