import 'package:agysha/widgets/wallet_version_switch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Requests V5 without changing the externally selected account', (tester) async {
    int? requested;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: WalletVersionSwitch(
      version: 4,
      onChanged: (value) => requested = value,
    ))));
    await tester.tap(find.byType(WalletVersionSwitch));
    await tester.pumpAndSettle();
    expect(requested, 5);
    expect(tester.widget<WalletVersionSwitch>(find.byType(WalletVersionSwitch)).version, 4);
  });

  testWidgets('Disabled while a wallet transition is pending', (tester) async {
    int? requested;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: WalletVersionSwitch(
      version: 5,
      enabled: false,
      onChanged: (value) => requested = value,
    ))));
    await tester.tap(find.byType(WalletVersionSwitch));
    await tester.pumpAndSettle();
    expect(requested, isNull);
  });
}
