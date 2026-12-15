import 'package:agysha/models/profile_gift.dart';
import 'package:agysha/widgets/gift_card_3d.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

const _gift = ProfileGift(
  id: 'chrono_crystal',
  title: 'Chrono Crystal',
  description: 'Кристалл времени',
  icon: Icons.diamond,
  rarity: GiftRarity.legendary,
  serialNumber: 7,
  unlockedAt: 1700000000,
  buffText: '+время',
);

void main() {
  testWidgets('граница растра стоит СНАРУЖИ поворота', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: GiftCard3D(gift: _gift)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final transform = find.byKey(const ValueKey('gift_tilt_transform'));
    expect(transform, findsOneWidget);
    // Внутри поворота готового растра быть не должно: иначе матрица
    // сэмплирует текстуру и текст под наклоном идёт полосами.
    expect(
      find.descendant(of: transform, matching: find.byType(RepaintBoundary)),
      findsNothing,
    );
    // Но карточка всё равно изолирована от соседей в списке: граница
    // [PressScale] лежит выше Transform.
    expect(
      find.ancestor(of: transform, matching: find.byType(RepaintBoundary)),
      findsWidgets,
    );
  });

  testWidgets('наклон заметный, но не выворачивает карточку', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: GiftCard3D(gift: _gift)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final title = find.text('Chrono Crystal');
    final titleBefore = tester.renderObject(title).getTransformTo(null);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(GiftCard3D)),
    );
    for (var i = 0; i < 3; i++) {
      await gesture.moveBy(const Offset(14, 7));
      await tester.pump(const Duration(milliseconds: 16));
    }

    final m = tester
        .widget<Transform>(find.byKey(const ValueKey('gift_tilt_transform')))
        .transform;
    expect(m.entry(3, 2), isNonZero);
    final angle = m.entry(0, 2).abs();
    // Владелец: прежние ~0.5 рад «слишком сильные», карточка заваливалась за
    // край плашки. Наклон должен читаться, но оставаться в пределах 0.30 рад
    // на полном отклонении — и набираться плавно, кадрами.
    expect(angle, greaterThan(0.10), reason: 'поворот по Y, рад');
    expect(angle, lessThan(0.30), reason: 'наклон не выворачивает карточку');
    final titleAfter = tester.renderObject(title).getTransformTo(null).storage;
    for (var i = 0; i < titleAfter.length; i++) {
      if (i != 12 && i != 13) expect(titleAfter[i], titleBefore.storage[i]);
    }
    final shift = Offset(
      titleAfter[12] - titleBefore.storage[12],
      titleAfter[13] - titleBefore.storage[13],
    );
    expect(shift, isNot(Offset.zero));
    final dpr = tester.view.devicePixelRatio;
    for (final v in [shift.dx, shift.dy]) {
      expect(v * dpr, closeTo((v * dpr).round(), 1e-6));
    }

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester.renderObject(title).getTransformTo(null).storage,
      orderedEquals(titleBefore.storage),
    );
  });
}
