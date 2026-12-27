import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/bank_directory.dart';
import 'package:agysha/screens/ton_wallet_screen.dart';
import 'package:agysha/screens/wallet_screen.dart';
import 'package:agysha/services/ton_service.dart';
import 'package:agysha/services/ton_wallet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:ton_dart/ton_dart.dart' show WalletV4, TonPrivateKey, TonAddress;

const _channel = MethodChannel('agysha/ton_privacy');

class _Vault extends WalletVault {
  bool local = false;
  @override
  Future<bool> isDevice() async => local;
  final key = TonPrivateKey.fromBytes(List.filled(32, 7));
  String? saved;
  int signatures = 0;
  @override
  Future<bool> hasDevice() async => local;
  @override
  Future<bool> hasImported() async => !local;
  @override
  Future<WalletV4> load() async =>
      WalletV4.create(publicKey: key.toPublicKey().toBytes());
  @override
  Future<String?> pending() async => saved;
  @override
  Future<void> savePending(String? value) async => saved = value;
  @override
  Future<List<int>> sign(String password, List<int> digest) async {
    if (password != 'test') throw const WalletError('tonPassword');
    signatures++;
    return key.sign(digest);
  }
}

class _Api extends TonCenter {
  @override
  Future<({BigInt balance, TonAddress? contract})> usdt(String owner) async =>
      (balance: BigInt.from(3500000), contract: null);
  int submitted = 0;
  int seqno = 1;
  @override
  Future<Account> account(String address) async =>
      (balance: BigInt.from(2000000000), seqno: seqno, deploy: false);
  @override
  Future<BigInt> estimate(TonOrder order) async => BigInt.from(5000000);
  @override
  Future<void> broadcast(String boc) async {
    submitted++;
  }
}

void main() {
  testWidgets('Пять операций сменяются свайпом и возвращаются назад', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WalletHistoryPager(
          count: 8,
          row: (index) => Text('Запись $index'),
          more: () { calls++; },
        ),
      ),
    ));
    final pages = find.byType(PageView);
    expect(find.text('Запись 0').hitTestable(), findsOneWidget);
    expect(find.text('Запись 4').hitTestable(), findsOneWidget);
    expect(find.text('Запись 5').hitTestable(), findsNothing);
    await tester.drag(pages, const Offset(-610, 0));
    await tester.pumpAndSettle();
    expect(find.text('Запись 5').hitTestable(), findsOneWidget);
    expect(find.text('Запись 7').hitTestable(), findsOneWidget);
    expect(calls, 1);
    await tester.drag(pages, const Offset(610, 0));
    await tester.pumpAndSettle();
    expect(find.text('Запись 0').hitTestable(), findsOneWidget);
  });

  const recipient = 'UQCXhTIYi7zucgALWCxYRAHjwJbLDyZVUZVOa-FzD7UA5P5O';
  testWidgets(
    'Настройки ограничивают фразу и оба новых пароля без обрезки вставки',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel,
        (call) async => null,
      );
      final vault = _Vault()..local = true;
      final api = _Api();
      addTearDown(api.close);
      await tester.pumpWidget(
        LocaleProvider(
          locale: const Locale('ru'),
          child: MaterialApp(
            home: Scaffold(
              body: TonWalletScreen(service: TonService(vault, api)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final restore = find.text('Восстановить по 24 словам');
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      for (final entry in {'Phrase': 256, 'Pass': 128, 'Repeat': 128}.entries) {
        final field = find.byKey(ValueKey(entry.key));
        await tester.ensureVisible(field);
        final widget = tester.widget<TextField>(field);
        expect(widget.maxLength, entry.value);
        await tester.enterText(field, 'a' * (entry.value + 1));
        await tester.pump();
        expect(widget.controller!.text, isEmpty);
      }
    },
  );
  testWidgets(
    'В компактном окне адрес USDT и TON общий, QR зависит от актива',
    (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel,
        (call) async => null,
      );
      final vault = _Vault();
      final api = _Api();
      addTearDown(api.close);
      await tester.pumpWidget(
        LocaleProvider(
          locale: const Locale('ru'),
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showWalletCard(
                    context,
                    TonWalletScreen(
                      service: TonService(vault, api),
                      action: TonAction.receive,
                      usdt: true,
                    ),
                    protected: true,
                  ),
                  child: const Text('Открыть'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();
      final address = (await vault.load()).address.address;
      expect(
        tester.widget<QrImageView>(find.byType(QrImageView)).semanticsLabel,
        'ton://transfer/$address?jetton=$usdtMaster',
      );
      expect(find.textContaining('Walt или laveshka'), findsOneWidget);
      final qr = find.byKey(const ValueKey('wallet_receive_qr'));
      final hold = await tester.startGesture(tester.getCenter(qr));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 310));
      expect(tester.widget<QrImageView>(find.byType(QrImageView)).semanticsLabel,
          'ton://transfer/$address?jetton=$usdtMaster');
      await hold.up();
      final toggle = find.byKey(const ValueKey('wallet_asset_switch'));
      for (var i = 0; i < 3; i++) {
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 55));
      }
      await tester.pumpAndSettle();
      expect(
        tester.widget<QrImageView>(find.byType(QrImageView)).semanticsLabel,
        'ton://transfer/$address',
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(TonWalletScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Переход из AGYЛЁК без защиты экрана не открывает ввод секретов',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
        call,
      ) async {
        if (call.arguments == true) {
          throw PlatformException(code: 'privacy_failed');
        }
        return null;
      });
      await tester.pumpWidget(
        const LocaleProvider(
          locale: Locale('ru'),
          child: MaterialApp(home: WalletScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.byType(TonWalletScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TonWalletScreen),
          matching: find.text('Повторить'),
        ),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byType(TonWalletScreen)).height,
        lessThanOrEqualTo(438),
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Создать кошелёк'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'На узком экране QR содержит адрес, подпись требует подтверждения и пароля',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final protected = <bool>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
        call,
      ) async {
        protected.add(call.arguments as bool);
        return null;
      });
      final vault = _Vault();
      final api = _Api();
      addTearDown(api.close);
      await tester.pumpWidget(
        LocaleProvider(
          locale: const Locale('ru'),
          child: MaterialApp(
            home: TonWalletScreen(service: TonService(vault, api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(protected, [true]);
      expect(find.text('2 TON'), findsOneWidget);
      final refresh = find.text('Обновить баланс и статус');
      await tester.ensureVisible(refresh);
      final action = find.byKey(const ValueKey('wallet_action_Refresh'));
      final before = tester.getSize(action);
      await tester.tap(refresh);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.getSize(action), before);
      expect(tester.widget<AnimatedOpacity>(
        find.byKey(const ValueKey('wallet_label_Refresh')),
      ).opacity, 0);
      final swap = find.byKey(const ValueKey('wallet_asset_switch'));
      await tester.tap(swap);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(find.text('TON'), findsOneWidget);
      await tester.tap(swap);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(refresh, findsOneWidget);
      expect(find.text('2 TON'), findsOneWidget);
      expect(find.text('Получить TON'), findsNothing);
      expect(find.text('Отправить TON'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        LocaleProvider(
          locale: const Locale('ru'),
          child: MaterialApp(
            home: TonWalletScreen(
              action: TonAction.send,
              service: TonService(vault, api),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final asset = find.byKey(const ValueKey('wallet_asset_switch'));
      await tester.tap(asset);
      await tester.pumpAndSettle();
      expect(find.text('Сумма в USDT'), findsOneWidget);
      expect(find.textContaining('Для USDT контракту'), findsOneWidget);
      await tester.tap(asset);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Для USDT контракту'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Сумма в TON'), findsOneWidget);
      expect(find.textContaining('Для USDT контракту'), findsNothing);
      for (final entry in {
        'Recipient': 200,
        'Value': 50,
        'Comment': 100,
      }.entries) {
        final field = tester.widget<TextField>(find.byKey(ValueKey(entry.key)));
        expect(field.maxLength, entry.value);
        expect(field.decoration?.counterText, '');
        expect(
          field.magnifierConfiguration,
          TextMagnifierConfiguration.disabled,
        );
      }
      await tester.enterText(
        find.byKey(const ValueKey('Recipient')),
        recipient,
      );
      final amount = find.byKey(const ValueKey('Value'));
      await tester.enterText(amount, '9' * 51);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
      expect(find.textContaining('Ввод отклонён'), findsOneWidget);
      await tester.enterText(amount, '1,1');
      await tester.enterText(find.byKey(const ValueKey('Comment')), 'Код 123');
      await tester.ensureVisible(find.text('Рассчитать комиссию'));
      await tester.tap(find.text('Рассчитать комиссию'));
      await tester.pumpAndSettle();
      expect(find.text(recipient), findsOneWidget);
      expect(find.text('Комментарий / memo'), findsOneWidget);
      expect(find.text('Код 123'), findsOneWidget);
      expect(find.text('Итого ≈ 1.105 TON'), findsOneWidget);
      expect(vault.signatures, 0);
      final submit = find.text('Подписать и отправить TON');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(api.submitted, 0);
      await tester.enterText(find.byKey(const ValueKey('Pass')), 'test');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(api.submitted, 1);
      expect(vault.signatures, 1);
      expect(find.textContaining('Ожидает подтверждения'), findsOneWidget);
      expect(find.text('Отправить TON'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(protected, [true, false, true, false]);
    },
  );

  test(
    'Если seqno изменился между просмотром и отправкой, запрос в сеть не уходит',
    () async {
      final vault = _Vault();
      final api = _Api();
      addTearDown(api.close);
      final wallet = await vault.load();
      final service = TonService(vault, api);
      final quote = await service.prepare(
        wallet,
        Transfer.parse(recipient, '1', '', wallet.address),
      );
      api.seqno++;
      await expectLater(
        service.send(quote, 'test'),
        throwsA(
          isA<WalletError>().having((e) => e.message, 'статус', 'tonStale'),
        ),
      );
      expect(api.submitted, 0);
      expect(await vault.pending(), isNull);
    },
  );
}
