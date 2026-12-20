import 'package:agysha/widgets/press_scale.dart';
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
          body: Center(
            child: PressScale(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: GiftCard3D(gift: _gift),
              ),
            ),
          ),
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
    final surface = find.byKey(const ValueKey('press_scale_transform'));
    Transform outer() => tester.widget<Transform>(surface);
    final card = await tester.startGesture(tester.getCenter(transform));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(outer().transform.isIdentity(), isTrue);
    expect(tester.widget<Transform>(transform).filterQuality, isNull);
    await card.cancel();
    await tester.pumpAndSettle();
    final edge = await tester.startGesture(
      tester.getTopLeft(surface) + const Offset(16, 16),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(outer().transform.entry(0, 0), lessThan(1));
    expect(outer().transform.entry(0, 2).abs(), greaterThan(.01));
    expect(tester.widget<Transform>(transform).transform.isIdentity(), isTrue);
    await edge.up();
    await tester.pumpAndSettle();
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
    final center = tester.getCenter(find.byType(GiftCard3D));
    final hold = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    final relief = find.byKey(const ValueKey('gift_raised_mark'));
    expect(
      tester.widget<Transform>(relief).transform.entry(1, 2).abs(),
      greaterThan(.12),
    );
    await hold.cancel();
    await tester.pumpAndSettle();
    expect(tester.widget<Transform>(relief).transform.isIdentity(), isTrue);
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
    final mark = find.byKey(const ValueKey('gift_raised_mark'));
    final raised = tester.widget<Transform>(mark).transform;
    expect(raised.entry(0, 2).abs(), greaterThan(.15));
    expect(raised.entry(0, 2).sign, m.entry(0, 2).sign);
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
      expect(visual.entry(0, 2), closeTo(m.entry(0, 2), 1e-6));
      if (content == title) {
        expect(
          Offset(visual.entry(0, 1), visual.entry(1, 1)).distance,
          closeTo(1, 1e-6),
        );
      }
    }

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester.renderObject(title).getTransformTo(null).storage,
      orderedEquals(titleBefore.storage),
    );
  });
}
