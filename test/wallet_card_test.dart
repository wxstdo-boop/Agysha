import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/profile_service.dart';
import 'package:agysha/models/profile_gift.dart';
import 'package:agysha/widgets/wallet_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Три ручные отметки, повторный вход, другой адрес и полночь', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    var now = DateTime(2026, 12, 31, 23, 59, 50);
    Widget screen(String owner) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: WalletFlipCard(
              front: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    height: 110,
                    child: Center(child: Text('Баланс')),
                  ),
                  DailyDeals(owner: owner, clock: () => now),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final strip = find.byKey(const ValueKey('deals_strip'));
    double fill() => tester
        .widget<AnimatedFractionallySizedBox>(
          find.descendant(
            of: strip,
            matching: find.byType(AnimatedFractionallySizedBox),
          ),
        )
        .widthFactor!;
    await tester.pumpWidget(screen('first'));
    expect(fill(), 0);
    for (var i = 1; i <= 3; i++) {
      await tester.tapAt(tester.getTopLeft(strip) + Offset(i * 84.0, 24));
      await tester.pump();
      for (var n = 0; n < 5; n++) {
        await tester.tap(strip);
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.textContaining('сделка'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 340));
      expect(find.text('$i сделка'), findsOneWidget);
      expect(fill(), i / 3);
    }
    await tester.pumpAndSettle();
    await tester.tap(strip);
    await tester.pumpAndSettle();
    expect(find.textContaining('сделка'), findsNothing);
    expect(find.text('AGYЛЁК🦊'), findsNothing);
    expect(fill(), 0);
    for (var i = 0; i < 3; i++) {
      await tester.tap(strip);
      await tester.pump(const Duration(milliseconds: 450));
    }
    await tester.pumpAndSettle();
    expect(fill(), 1);
    final profile = ProfileService();
    for (var i = 0; i < 5; i++) {
      await profile.addGift(
        ProfileGift(
          id: 'g$i',
          title: 'Gift',
          description: '',
          icon: Icons.star,
          rarity: GiftRarity.epic,
          serialNumber: i,
          unlockedAt: 0,
          buffText: '',
          isFavorite: true,
        ),
      );
    }
    await tester.tap(find.text('Баланс'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tapAt(tester.getCenter(find.text('Баланс')));
    await tester.pumpAndSettle();
    expect(find.text('AGYЛЁК🦊'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      expect(find.byKey(ValueKey('wallet_artifact_g$i')), findsOneWidget);
    }
    await profile.toggleGiftFavorite('g2');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wallet_artifact_g2')), findsNothing);
    await tester.tap(find.text('AGYЛЁК🦊'));
    await tester.pumpAndSettle();
    expect(find.text('AGYЛЁК🦊'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(screen('second'));
    expect(fill(), 0);
    await tester.pumpWidget(screen('first'));
    expect(fill(), 1);
    now = DateTime(2027);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(fill(), 0);
    await tester.pumpWidget(const SizedBox());
  });
}
