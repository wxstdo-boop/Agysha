import 'dart:async';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:agysha/screens/wallet_screen.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/profile_service.dart';
import 'package:agysha/models/profile_gift.dart';
import 'package:agysha/widgets/wallet_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Ошибка обновления не добавляет строку к истории', () {
    String? message(int? received, {bool pending = false}) =>
        WalletHistoryTransition.status(
          hasOwner: true,
          received: received,
          failed: true,
          pending: pending,
          more: false,
        );
    expect(message(5), isNull);
    expect(message(null, pending: true), isNull);
    expect(message(null), 'История временно недоступна');
    expect(message(0), 'Переводов TON и USDT пока нет');
  });

  testWidgets('На ребре обе стороны освобождают чёрный фон', (tester) async {
    final canvas = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: canvas,
            child: const ColoredBox(
              color: Colors.black,
              child: WalletFlipCard(
                front: SizedBox(
                  width: 320,
                  height: 190,
                  child: ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<int> brightness(int x) async {
      final boundary =
          canvas.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final data = (await image.toByteData())!;
          return data.getUint8(4 * (95 * image.width + x));
        } finally {
          image.dispose();
        }
      }))!;
    }

    expect(await brightness(80), greaterThan(245));
    await tester.tap(find.byType(WalletFlipCard));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 175));
    final print = find.ancestor(
      of: find.text('AGYЛЁК🦊'),
      matching: find.descendant(
        of: find.byType(WalletFlipCard),
        matching: find.byType(SnapshotWidget),
      ),
    );
    final ink = tester.element(print);
    final hiddenPrint = find.ancestor(
      of: print,
      matching: find.byWidgetPredicate(
        (w) =>
            w is ClipRect &&
            w.clipper?.getClip(const Size(320, 190)) == Rect.zero,
      ),
    );
    expect(hiddenPrint, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 470));
    expect(await brightness(80), 0);
    expect(await brightness(240), 0);
    expect(await brightness(160), greaterThan(0));
    await tester.pumpAndSettle();
    expect(await brightness(80), greaterThan(0));
    expect(tester.element(print), same(ink));
    expect(hiddenPrint, findsNothing);
  });

  testWidgets(
    'Цель на обороте запоминает сторону и две строки только для этого кошелька',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
      Widget screen(String owner) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: WalletFlipCard(
              owner: owner,
              front: const SizedBox(width: 320, height: 190),
            ),
          ),
        ),
      );
      await tester.pumpWidget(screen('one'));
      await tester.tap(find.byType(WalletFlipCard));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AGYЛЁК🦊'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).maxLength, 25);
      await tester.enterText(
        find.byType(TextField),
        '1234567890123456789012345',
      );
      await tester.tap(find.byType(TextButton).last);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(screen('one'));
      expect(find.text('1234567890123\n456789012345'), findsOneWidget);
      await tester.tap(find.text('1234567890123\n456789012345'));
      await tester.pumpAndSettle();
      const family = '👩🏽‍🚀';
      const goal = '123456789012$family🇷🇺1234567890🫶';
      await tester.enterText(find.byType(TextField), goal);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, goal);
      await tester.tap(find.byType(TextButton).last);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(screen('one'));
      final title = tester.widget<Text>(find.text('123456789012$family\n🇷🇺1234567890🫶'));
      final spans = (title.textSpan! as TextSpan).children!.whereType<TextSpan>();
      expect(spans.singleWhere((s) => s.text == family).style?.fontFamily,
          'Noto Color Emoji');
      await tester.pumpWidget(screen('two'));
      expect(find.text('1234567890123\n456789012345'), findsNothing);
      await tester.pump(const Duration(milliseconds: 350));
      final pose = tester.widget<Transform>(
        find.byKey(const ValueKey('wallet_flip')),
      );
      expect(pose.transform.entry(0, 0), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(find.text('AGYЛЁК🦊'), findsNothing);
    },
  );

  testWidgets('Наклон, обе стороны переворота и гирлянда на ребре', (
    tester,
  ) async {
    final motion = StreamController<dynamic>.broadcast(sync: true);
    addTearDown(motion.close);
    var toggles = 0;
    Widget screen(bool reduce) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Center(
          child: WalletFlipCard(
            motion: motion.stream,
            onShake: reduce ? null : () => toggles++,
            garland: const AlwaysStoppedAnimation(.2),
            front: const SizedBox(width: 310, height: 175),
          ),
        ),
      ),
    );
    Matrix4 pose(String key) =>
        tester.widget<Transform>(find.byKey(ValueKey(key))).transform;
    await tester.pumpWidget(screen(false));
    expect(motion.hasListener, isTrue);
    motion.add([.5, -.35]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final intermediate = pose('wallet_motion').entry(0, 2).abs();
    expect(intermediate, greaterThan(.03));
    await tester.pumpAndSettle();
    expect(pose('wallet_motion').entry(0, 2).abs(), greaterThan(intermediate));
    expect(pose('wallet_motion').entry(1, 2).abs(), greaterThan(.23));
    final tilt = pose('wallet_motion').entry(0, 2);
    expect(toggles, 0);
    motion.add('shake');
    expect(toggles, 1);
    final context = tester.element(find.byType(WalletFlipCard));
    unawaited(
      showDialog<void>(context: context, builder: (_) => const AlertDialog()),
    );
    await tester.pumpAndSettle();
    motion.add([0, 0]);
    motion.add('shake');
    expect(toggles, 1);
    await tester.pumpAndSettle();
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(pose('wallet_motion').entry(0, 2), tilt);
    motion.add([0, 0]);
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(WalletFlipCard));
    for (final side in [-1, 1]) {
      await tester.tapAt(center + Offset(90.0 * side, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(pose('wallet_flip').entry(2, 0), 0);
      final pose3d = pose('wallet_flip');
      expect(pose3d.entry(3, 0).abs(), greaterThan(.00030));
      expect(pose3d.entry(1, 1), inExclusiveRange(.93, 1));
      for (final key in ['wallet_flip', 'wallet_motion']) {
        expect(
          tester.widget<Transform>(find.byKey(ValueKey(key))).filterQuality,
          isNull,
        );
      }
      expect(pose('wallet_flip').entry(0, 2) * side, greaterThan(.1));
      await tester.pump(const Duration(milliseconds: 345));
      expect(find.byKey(const ValueKey('wallet_lights')), findsOneWidget);
      await tester.pumpAndSettle();
    }
    expect(find.text('AGYЛЁК🦊'), findsNothing);
    await tester.pumpWidget(screen(true));
    await tester.pump();
    expect(motion.hasListener, isFalse);
  });

  testWidgets('Загрузка плавно сменяется пустой историей', (tester) async {
    Widget page(String message) => MaterialApp(
      home: Center(
        child: WalletHistoryTransition(
          message: message,
          populated: false,
          child: SizedBox(width: 350, height: 40, child: Text(message)),
        ),
      ),
    );
    await tester.pumpWidget(page('Загружаем операции…'));
    const loading = 'Загружаем операции…';
    const unavailable = 'История временно недоступна';
    await tester.pumpWidget(page(loading));
    for (final (old, next) in [
      (loading, unavailable),
      (unavailable, loading),
    ]) {
      await tester.pumpWidget(page(next));
      await tester.pump(const Duration(milliseconds: 160));
      final fade = find
          .ancestor(of: find.text(old), matching: find.byType(FadeTransition))
          .first;
      expect(
        tester.widget<FadeTransition>(fade).opacity.value,
        inExclusiveRange(0, 1),
      );
      expect(tester.getSize(find.byType(WalletHistoryTransition)).height, 40);
      await tester.pumpAndSettle();
      expect(find.text(old), findsNothing);
      expect(find.text(next), findsOneWidget);
    }
    await tester.pumpWidget(page('Переводов TON и USDT пока нет'));
    await tester.pump(const Duration(milliseconds: 125));
    expect(find.text('Загружаем операции…'), findsOneWidget);
    expect(tester.getSize(find.byType(WalletHistoryTransition)).height, 40);
    await tester.pumpAndSettle();
    expect(find.text('Загружаем операции…'), findsNothing);
    expect(find.text('Переводов TON и USDT пока нет'), findsOneWidget);
  });

  testWidgets('Смена адреса во время переворота сохраняет угол карты', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    Widget card(String address) => MaterialApp(
      home: Center(
        child: WalletFlipCard(
          owner: address,
          front: const SizedBox(width: 320, height: 180),
        ),
      ),
    );
    double pose() => tester
        .widget<Transform>(find.byKey(const ValueKey('wallet_flip')))
        .transform
        .entry(0, 0);
    await tester.pumpWidget(card('a'));
    await tester.tap(find.byType(WalletFlipCard));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 460));
    final angle = pose();
    expect(angle, inExclusiveRange(0, 1));
    await tester.pumpWidget(card('b'));
    expect(pose(), closeTo(angle, .001));
    await tester.pumpAndSettle();
    expect(pose(), closeTo(1, .001));
    expect(find.text('AGYЛЁК🦊'), findsNothing);
  });

  testWidgets('Высота истории меняется непрерывно до конца появления', (
    tester,
  ) async {
    Widget page(bool populated) => MaterialApp(
      home: Center(
        child: WalletHistoryTransition(
          populated: populated,
          child: SizedBox(width: 300, height: populated ? 410 : 24),
        ),
      ),
    );
    await tester.pumpWidget(page(false));
    await tester.pumpWidget(page(true));
    double previous = 24;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      final height = tester
          .getSize(find.byType(WalletHistoryTransition))
          .height;
      final phase = ((i + 1) * 40 / 760).clamp(0.0, 1.0);
      expect(height, greaterThanOrEqualTo(previous));
      expect(
        height,
        closeTo(24 + 386 * Curves.easeInOutSine.transform(phase), .01),
      );
      previous = height;
    }
    expect(previous, 410);

    const waiting = 'Загружаем операции…';
    await tester.pumpWidget(const MaterialApp(
      home: Center(
        child: WalletHistoryTransition(
          account: 'new',
          reservedHeight: 410,
          populated: false,
          message: waiting,
          child: Text(waiting),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(waiting), findsOneWidget);
    expect(tester.getSize(find.byType(WalletHistoryTransition)).height, 410);
    await tester.pumpWidget(page(false));
    await tester.pump(const Duration(milliseconds: 380));
    expect(tester.getSize(find.byType(WalletHistoryTransition)).height,
        closeTo(410 - 386 * Curves.easeInOutSine.transform(.5), .01));
    await tester.pumpAndSettle();
    expect(find.text(waiting), findsNothing);
  });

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
      expect(find.textContaining('сделка'), findsNWidgets(4));
      await tester.pump(const Duration(milliseconds: 340));
      expect(find.text('$i сделка'), findsNWidgets(2));
      expect(fill(), i / 3);
      expect(find.byKey(ValueKey('deal_celebration_$i')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('deal_reset_celebration')),
        findsNothing,
      );
    }
    final burst = find.byKey(const ValueKey('deal_reset_celebration'));
    await tester.tap(strip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(burst, findsOneWidget);
    await tester.pumpAndSettle();
    expect(burst, findsNothing);
    expect(find.textContaining('сделка'), findsNWidgets(3));
    for (final label in tester.widgetList<AnimatedOpacity>(
      find.descendant(of: strip, matching: find.byType(AnimatedOpacity)),
    )) {
      expect(label.opacity, 0);
    }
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
    final printed = find.byKey(const ValueKey('wallet_printed_back'));
    expect(printed, findsOneWidget);
    expect(
      find.descendant(of: printed, matching: find.byType(SnapshotWidget)),
      findsNothing,
    );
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
