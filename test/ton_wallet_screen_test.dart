import 'dart:async';
import 'dart:convert';
import 'package:agysha/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/widgets/bank_directory.dart';
import 'package:agysha/screens/ton_wallet_screen.dart';
import 'package:agysha/screens/wallet_screen.dart';
import 'package:agysha/widgets/wallet_version_switch.dart';
import 'package:agysha/services/ton_service.dart';
import 'package:agysha/services/ton_wallet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:ton_dart/ton_dart.dart'
    show WalletV4, TonPrivateKey, TonAddress;

const _channel = MethodChannel('agysha/ton_privacy');

class _Vault extends WalletVault {
  _Vault({super.version});
  bool local = false;
  @override
  Future<String> recovery(String pin) async {
    expect(pin, globalPrefs.containsKey('app_pin') ? '1234' : '');
    return List.generate(24, (i) => 'word$i').join(' ');
  }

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
  Future<bool> hasOtherPending() async => false;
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
  Completer<void>? delivery;
  int submitted = 0;
  bool confirmed = false;
  @override
  Future<bool> hasOutgoing(String address, String bodyHash) async => confirmed;

  int nano = 2000000000;
  int seqno = 1;
  @override
  Future<Account> account(String address) async =>
      (balance: BigInt.from(nano), seqno: seqno, deploy: false);
  @override
  Future<BigInt> estimate(TonOrder order) async => BigInt.from(5000000);
  @override
  Future<void> broadcast(String boc) async {
    submitted++;
    await delivery?.future;
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
  });
  testWidgets('V5 keeps its relay note throughout the switch to TON', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (_) async => null);
    final api = _Api();
    addTearDown(api.close);
    await tester.pumpWidget(LocaleProvider(
      locale: const Locale('ru'),
      child: MaterialApp(home: TonWalletScreen(
        usdt: true,
        action: TonAction.send,
        service: TonService(_Vault(version: 5)..local = true, api),
      )),
    ));
    await tester.pumpAndSettle();
    final relay = find.textContaining('Ретранслятор оплачивает');
    expect(relay, findsOneWidget);
    expect(find.textContaining('Бета в основной сети'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('wallet_asset_switch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(relay, findsOneWidget);
    expect(find.textContaining('Для USDT контракту'), findsNothing);
    await tester.pumpAndSettle();
    expect(relay, findsNothing);
    expect(api.submitted, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Истёкшая подпись при сбое сети остаётся до проверки истории', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (_) async => null);
    final vault = _Vault();
    vault.saved = jsonEncode({'expires': 1, 'body': 'pending', 'label': '1 TON', 'to': 'test'});
    var checks = 0;
    final api = TonCenter(MockClient((request) async {
      expect(request.url.path, '/api/v2/getTransactions');
      checks++;
      return http.Response('', 403);
    }));
    addTearDown(api.close);
    await tester.pumpWidget(LocaleProvider(
      locale: const Locale('ru'),
      child: MaterialApp(home: TonWalletScreen(
        service: TonService(vault, api), action: TonAction.send,
      )),
    ));
    await tester.pumpAndSettle();
    expect(checks, 1);
    expect(find.textContaining('Срок подписи истёк'), findsOneWidget);
    expect(find.text('Я проверил историю, снять блокировку'), findsOneWidget);
    expect(find.text('Настройки кошелька'), findsNothing);
    expect(vault.saved, isNotNull);
    expect(vault.signatures, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Шестая операция не расширяет пять строк истории', (tester) async {
    Future<Size> layout(int count) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(child: WalletHistoryPager(
          count: count,
          row: (index) => Text('Запись $index'),
        )),
      ));
      await tester.pump();
      return tester.getSize(find.byType(WalletHistoryPager));
    }

    final before = await layout(5);
    expect(before.height, 400);
    final row = tester.getSize(find.text('Запись 0'));
    expect(await layout(6), before);
    expect(tester.getSize(find.text('Запись 0')), row);
    expect(find.text('1 / 2'), findsNothing);
  });

  testWidgets('История заканчивается на тридцатой операции', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: WalletHistoryPager(
        count: 36,
        row: (index) => Text('Запись ${index + 1}'),
        more: () => fail('Лимит уже достигнут'),
      )),
    ));
    final pages = tester.widget<PageView>(find.byType(PageView));
    expect(pages.childrenDelegate.estimatedChildCount, 6);
    pages.controller!.jumpToPage(5);
    await tester.pumpAndSettle();
    expect(find.text('Запись 30').hitTestable(), findsOneWidget);
    expect(find.text('Запись 31'), findsNothing);
  });

  testWidgets('Пять операций сменяются свайпом и возвращаются назад', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WalletHistoryPager(
            count: 8,
            row: (index) => Text('Запись $index'),
            more: () {
              calls++;
            },
          ),
        ),
      ),
    );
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

  testWidgets('Без PIN слова открываются по запросу и закрываются по таймеру', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (_) async => null);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = _Api();
    addTearDown(api.close);
    await tester.pumpWidget(LocaleProvider(
      locale: const Locale('ru'),
      child: MaterialApp(home: Scaffold(body: TonWalletScreen(
        service: TonService(_Vault()..local = true, api),
      ))),
    ));
    await tester.pumpAndSettle();
    final action = find.byKey(const ValueKey('wallet_action_ShowWords'));
    expect(find.text('24. word23'), findsNothing);
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('24. word23'), findsOneWidget);
    expect(find.byKey(const ValueKey('AppPin')), findsNothing);
    await tester.pump(const Duration(seconds: 61));
    await tester.pumpAndSettle();
    expect(find.text('24. word23'), findsNothing);
    expect(action, findsOneWidget);
  });

  testWidgets('Снимок фразы только по запросу и только на 15 секунд', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await globalPrefs.setString('app_pin', 'verifier');
    final events = <bool>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      if (call.method == 'captureBackup') events.add(call.arguments as bool);
      return null;
    });
    final api = _Api();
    addTearDown(api.close);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Scaffold(
            body: TonWalletScreen(
              service: TonService(_Vault()..local = true, api),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String id) async {
      final action = find.byKey(ValueKey('wallet_action_$id'));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
    }

    await tap('ShowWords');
    await tester.enterText(find.byKey(const ValueKey('AppPin')), '1234');
    await tap('Reveal');
    expect(events, isEmpty);
    await tap('Capture');
    expect(events, [true]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(events, [true]);
    expect(find.text('Запретить снимки'), findsOneWidget);
    await tester.pump(const Duration(seconds: 16));
    expect(events, [true, false]);
    await tester.pumpAndSettle();
    await tap('Capture');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    expect(events, [true, false, true, false]);
    // Paused applications do not draw a new frame until resumed.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('1. word0'), findsNothing);
    expect(find.byKey(const ValueKey('AppPin')),findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  const recipient = 'UQCXhTIYi7zucgALWCxYRAHjwJbLDyZVUZVOa-FzD7UA5P5O';
  test(
    'Недостаток TON для USDT останавливает расчёт до подписи и отправки',
    () async {
      final api = _Api()..nano = 1000;
      addTearDown(api.close);
      final vault = _Vault();
      final wallet = await vault.load();
      final transfer = Transfer.parse(
        recipient,
        '1',
        '',
        wallet.address,
        usdt: true,
      );
      await expectLater(
        TonService(vault, api).prepare(wallet, transfer),
        throwsA(
          isA<WalletError>().having(
            (e) => e.message,
            'message',
            'tonGasMissing',
          ),
        ),
      );
      expect(vault.signatures, 0);
      expect(api.submitted, 0);
      expect(vault.saved, isNull);
    },
  );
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
      expect(
        tester.widget<QrImageView>(find.byType(QrImageView)).semanticsLabel,
        'ton://transfer/$address?jetton=$usdtMaster',
      );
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
      await globalPrefs.setInt('wallet_selected_ton_version', 5);
      await tester.pumpWidget(
        const LocaleProvider(
          locale: Locale('ru'),
          child: MaterialApp(home: WalletScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.widget<WalletVersionSwitch>(
        find.byType(WalletVersionSwitch),
      ).version, 5);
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
      expect(find.text('3.5 USDT'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('wallet_asset_switch')));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        LocaleProvider(
          locale: const Locale('ru'),
          child: MaterialApp(
            home: TonWalletScreen(service: TonService(vault, api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 GRAM'), findsOneWidget);
      final refresh = find.text('Обновить баланс и статус');
      await tester.ensureVisible(refresh);
      final action = find.byKey(const ValueKey('wallet_action_Refresh'));
      final before = tester.getSize(action);
      await tester.tap(refresh);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.getSize(action), before);
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('wallet_label_Refresh')),
            )
            .opacity,
        0,
      );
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
      expect(find.text('2 GRAM'), findsOneWidget);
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
      await tester.pumpAndSettle();
      expect(submit.hitTestable(), findsOneWidget);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(api.submitted, 0);
      await tester.enterText(find.byKey(const ValueKey('Pass')), 'test');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      expect(submit.hitTestable(), findsOneWidget);
      api.delivery = Completer<void>();
      await tester.tap(submit);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final field = tester.widget<TextField>(find.byKey(const ValueKey('Pass')));
      expect(field.controller!.text, 'test');
      expect(field.obscureText, isTrue);
      expect(field.readOnly, isTrue);
      api.delivery!.complete();
      await tester.pumpAndSettle();
      expect(api.submitted, 1);
      expect(vault.signatures, 1);
      expect(find.textContaining('Ожидает подтверждения'), findsOneWidget);
      expect(find.text('Настройки кошелька'), findsNothing);
      expect(find.text('Баланс недоступен'), findsNothing);
      expect(find.text('Проверить статус'), findsOneWidget);
      api.confirmed = true;
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.textContaining('Сеть зафиксировала'), findsOneWidget);
      expect(api.submitted, 1);
      expect(vault.saved, isNull);
      expect(find.text('Отправить TON'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(protected, [true, false, true, false, true, false]);
    },
  );

  test(
    'USDT от расчёта до одной отправки с повторной проверкой контракта',
    () async {
      final vault = _Vault();
      final wallet = await vault.load();
      final owner = wallet.address.toRawAddress();
      final master = TonAddress(usdtMaster).toRawAddress();
      final contract = TonAddress('0:${'a' * 64}').toRawAddress();
      var checks = 0;
      var posts = 0;
      final api = TonCenter(
        MockClient((request) async {
          http.Response ok(Object result) =>
              http.Response(jsonEncode({'ok': true, 'result': result}), 200);
          final url = request.url;
          if (url.host == 'tonapi.io') {
            checks++;
            expect(
              url.path,
              '/v2/accounts/${wallet.address.address}/jettons/$usdtMaster',
            );
            return http.Response(
              jsonEncode({
                'jetton': {'address': master, 'decimals': 6},
                'balance': '3456789',
                'wallet_address': {'address': contract},
              }),
              200,
            );
          }
          expect(url.host, 'toncenter.com');
          switch (url.path) {
            case '/api/v2/getWalletInformation':
              return ok({
                'wallet_type': 'wallet v4 r2',
                'account_state': 'active',
                'seqno': 8,
                'balance': '200000000',
              });
            case '/api/v3/jetton/wallets':
              expect(
                url.queryParameters['owner_address'],
                wallet.address.address,
              );
              expect(url.queryParameters['jetton_address'], usdtMaster);
              return http.Response(
                jsonEncode({
                  'jetton_wallets': [
                    {
                      'owner': owner,
                      'jetton': master,
                      'balance': '3456789',
                      'address': contract,
                    },
                  ],
                }),
                200,
              );
            case '/api/v2/estimateFee':
              return ok({
                'source_fees': {
                  'in_fwd_fee': 1,
                  'storage_fee': 1,
                  'gas_fee': 1000000,
                  'fwd_fee': 1,
                },
              });
            case '/api/v2/sendBocReturnHash':
              posts++;
              expect(request.method, 'POST');
              expect(base64Decode(jsonDecode(request.body)['boc']), isNotEmpty);
              expect(vault.saved, isNotNull);
              return ok({'hash': 'test'});
            default:
              fail('Unexpected service path ${url.path}');
          }
        }),
      );
      addTearDown(api.close);
      final service = TonService(vault, api);
      final transfer = Transfer.parse(
        recipient,
        '1.000012',
        '00192',
        wallet.address,
        usdt: true,
      );
      final quote = await service.prepare(wallet, transfer);
      expect(quote.order.jetton!.toRawAddress(), contract);
      await service.send(quote, 'test');
      expect(checks, 2);
      expect(posts, 1);
      expect(vault.signatures, 1);
      await expectLater(
        service.send(quote, 'test'),
        throwsA(
          isA<WalletError>().having((e) => e.message, 'message', 'tonPending'),
        ),
      );
      expect(posts, 1);
      expect(vault.signatures, 1);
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
