import 'package:agysha/models/profile_gift.dart';
import 'package:agysha/widgets/gift_card_3d.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

const _gift = ProfileGift(
  id: 'test_tilt_crystal',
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

    final early = tester.renderObject(title).getTransformTo(null);
    expect(early.entry(0, 2).abs(), lessThan(0.08));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final m = tester
        .widget<Transform>(find.byKey(const ValueKey('gift_tilt_transform')))
        .transform;
    expect(m.entry(3, 2), 0);
    final angle = m.entry(0, 2).abs();
    // Владелец: прежние ~0.5 рад «слишком сильные», карточка заваливалась за
    // край плашки. Наклон должен читаться, но оставаться в пределах 0.30 рад
    // на полном отклонении — и набираться плавно, кадрами.
    expect(angle, greaterThan(0.10), reason: 'поворот по Y, рад');
    expect(angle, lessThan(0.30), reason: 'наклон не выворачивает карточку');
    for (final content in [
      title,
      find.text('ЛЕГЕНДАРНЫЙ'),
      find.text('#0007'),
      find.text('+время'),
      find.byType(ArtifactEmblem),
    ]) {
      final visual = tester.renderObject(content).getTransformTo(null);
      expect(visual.entry(1, 0).abs(), greaterThan(0.012));
      expect(visual.storage.take(12), orderedEquals(m.storage.take(12)));
    }

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester.renderObject(title).getTransformTo(null).storage,
      orderedEquals(titleBefore.storage),
    );
  });
}
