import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:agysha/services/prefs.dart';
import 'package:agysha/utils/ambient_loop.dart';
import 'package:agysha/utils/motion_prefs.dart';
import 'package:agysha/widgets/audio_spectrum_ring.dart';
import 'package:agysha/widgets/gift_card_3d.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/profile_gift_orbit.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _scene = ValueKey('profile_gift_orbit_scene');
const _paint = ValueKey('profile_gift_orbit_paint');
const _gift = ValueKey('orbit_bubble_nft');
const _face = ValueKey('profile_gift_orbit_subject');
const _token = ValueKey('token_center');
const _name = ValueKey('orbit_test_name');
const _avatar = ValueKey('orbit_test_avatar');

Widget _page({
  bool visible = true,
  VoidCallback? onAvatar,
  VoidCallback? onGift,
  VoidCallback? onName,
  ScrollController? scroll,
}) {
  final header = SizedBox(
    width: 280,
    child: RepaintBoundary(
      key: _paint,
      child: ProfileGiftOrbit(
        avatarCenterY: 71,
        scroll: scroll,
        background: const ColoredBox(color: Color(0xff000000)),
        gifts: [
          if (visible)
            ProfileOrbitGift(
              id: 'nft',
              child: GestureDetector(
                onTap: onGift,
                behavior: HitTestBehavior.opaque,
                child: const ColoredBox(
                  key: _token,
                  color: Color(0xff00ff00),
                ),
              ),
            ),
        ],
        content: Stack(
          children: [
            const SizedBox(height: 190, width: double.infinity),
            Positioned(
              top: 23,
              left: 92,
              child: ProfileScrollFloat(
                scroll: scroll,
                child: GestureDetector(
                  key: _avatar,
                  onTap: onAvatar,
                  child: const SizedBox(
                    width: 96,
                    height: 96,
                    child: ClipOval(
                      child: ColoredBox(color: Color(0xffff0000)),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 110,
              // Match the real header: avatar center to name is 79 dp.
              top: 150,
              child: GestureDetector(
                key: _name,
                behavior: HitTestBehavior.opaque,
                onTap: onName,
                child: const SizedBox(width: 60, height: 36),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return MaterialApp(
    home: Scaffold(
      body: scroll == null
          ? Center(child: header)
          : SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [header, const SizedBox(height: 1000)],
              ),
            ),
    ),
  );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
  });

  tearDown(() {
    MotionPrefs.enabled.value = false;
    setDecorFrozen(false);
  });

  testWidgets('avatar drops down while the NFT keeps its upward tip and only the NFT loops', (
    tester,
  ) async {
    final scroll = ScrollController();
    const avatar = ValueKey('avatar-drop');
    const gift = ValueKey('nft-drop');
    const photo = ValueKey('drop-photo');
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: [
              ProfileDrop(
                key: avatar,
                scroll: scroll,
                color: Colors.blue,
                photoRadius: 48,
                downwardOnPositiveScroll: true,
                child: const SizedBox.square(key: photo, dimension: 96),
              ),
              ProfileDrop(
                key: gift,
                scroll: scroll,
                color: Colors.blue,
                child: const SizedBox.square(dimension: 96),
              ),
              const SizedBox(height: 1100),
            ],
          ),
        ),
      ),
    );
    final avatarClip = find.descendant(
      of: find.byKey(avatar),
      matching: find.byType(ClipPath),
    );
    final giftClip = find.descendant(
      of: find.byKey(gift),
      matching: find.byType(ClipPath),
    );
    Path outline(Finder clip) =>
        tester.widget<ClipPath>(clip).clipper!.getClip(const Size.square(96));
    scroll.jumpTo(74);
    await tester.pump();
    expect(outline(avatarClip).contains(const Offset(48, 108)), isTrue);
    expect(outline(avatarClip).contains(const Offset(48, -12)), isFalse);
    expect(tester.widget<ClipPath>(giftClip).clipBehavior, Clip.none);
    expect(outline(giftClip).contains(const Offset(48, -12)), isTrue);
    expect(outline(giftClip).contains(const Offset(48, 108)), isFalse);
    expect(outline(giftClip).contains(const Offset(80, -12)), isFalse);
    expect(tester.getSize(find.byKey(photo)), const Size.square(96));
    final firstDepth = outline(avatarClip).getBounds().bottom;
    scroll.jumpTo(148);
    await tester.pump();
    expect(outline(avatarClip).getBounds().bottom, greaterThan(firstDepth));
    expect(tester.widget<ClipPath>(giftClip).clipBehavior, Clip.none);
    scroll.jumpTo(0);
    await tester.pump();
    expect(tester.widget<ClipPath>(avatarClip).clipBehavior, Clip.none);
    await tester.pumpWidget(const SizedBox.shrink());
    scroll.dispose();
  });

  testWidgets('A favorite can return mid-exit without losing its orbit', (tester) async {
    await tester.pumpWidget(_page());
    final first = tester.element(find.byKey(_token));
    await tester.pumpWidget(_page(visible:false));
    await tester.pump(const Duration(milliseconds:170));
    expect(tester.element(find.byKey(_token)),same(first));
    await tester.pumpWidget(_page());
    await tester.pump(const Duration(milliseconds:550));
    expect(tester.element(find.byKey(_token)),same(first));
    await tester.pumpWidget(_page(visible:false));
    await tester.pump(const Duration(milliseconds:450));
    await tester.pump();
    expect(find.byKey(_token),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('one finite flight eases in/out and keeps its settled phase', (
    tester,
  ) async {
    await tester.pumpWidget(_page());
    final token = find.byKey(_token);
    final start = tester.getCenter(token);
    final element = tester.element(token);
    final scene = find.byKey(_scene);
    final originalStack = tester.widget<Stack>(scene);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 250));
    expect((tester.getCenter(token) - start).distance, lessThan(2));
    await tester.pump(const Duration(seconds: 4));
    expect((tester.getCenter(token) - start).distance, greaterThan(20));
    // We actually moved a token, but the stack widget was not reconstructed.
    expect(tester.widget<Stack>(scene), same(originalStack));
    await tester.pump(const Duration(milliseconds: 5750));
    // Crossing behind the avatar changes paint order, not the token element.
    expect(tester.widget<Stack>(scene), isNot(same(originalStack)));
    expect(tester.element(token), same(element));
    await tester.pump(const Duration(seconds: 8));
    final braking = tester.getCenter(token);
    await tester.pump(const Duration(milliseconds: 400));
    expect((tester.getCenter(token) - braking).distance, lessThan(.5));
    await tester.pump(const Duration(seconds: 1));
    final settled = tester.getCenter(token);
    expect(globalPrefs.getString(ProfileGiftOrbit.phasePref), isNotNull);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.getCenter(token), settled);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_page());
    expect((tester.getCenter(token) - settled).distance, lessThan(.001));

    // Scrolling is a shared translation independent of orbital phase.
    await tester.pumpWidget(const SizedBox.shrink());
    final scroll = ScrollController();
    await tester.pumpWidget(_page(scroll: scroll));
    await tester.pump();
    final avatar = find.byKey(_avatar);
    final name = find.byKey(_name);
    final tokenBefore = tester.getCenter(token);
    final avatarBefore = tester.getCenter(avatar);
    final nameBefore = tester.getCenter(name);
    scroll.jumpTo(72);
    await tester.pump();
    final avatarDelta = tester.getCenter(avatar).dy - avatarBefore.dy;
    final tokenDelta = tester.getCenter(token).dy - tokenBefore.dy;
    expect(avatarDelta, greaterThan(-72));
    expect(avatarDelta, lessThan(-54));
    expect(tokenDelta, closeTo(avatarDelta, .01));
    expect(tester.getCenter(name).dy - nameBefore.dy, closeTo(-72, .01));
    scroll.jumpTo(0);
    await tester.pump();
    expect(tester.getCenter(avatar), avatarBefore);
    expect(tester.getCenter(token), tokenBefore);
    await tester.pumpWidget(const SizedBox.shrink());
    scroll.dispose();
  });

  testWidgets('NFTs respect covered routes and restart with ambient decor frozen', (
    tester,
  ) async {
    await tester.pumpWidget(_page());
    final token = find.byKey(_token, skipOffstage: false);
    final start = tester.getCenter(token);
    await tester.pump(); // Set the epoch of the first flight.
    await tester.pump(const Duration(seconds: 20));
    final settled = tester.getCenter(token);
    expect((settled - start).distance, greaterThan(20));
    expect(tester.binding.transientCallbackCount, 0);

    // Freeze the actual shared background clock during the quiet rest.
    setDecorFrozen(true);
    final navigator = Navigator.of(tester.element(token));
    final covered = navigator.push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(tester.getCenter(token), settled);
    expect(tester.binding.transientCallbackCount, 0);
    navigator.pop();
    await tester.pump();
    await covered;
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(tester.getCenter(token), settled);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump(); // First transient frame of the second flight.
    expect((tester.getCenter(token) - settled).distance, lessThan(.001));
    await tester.pump(const Duration(milliseconds: 250));
    expect((tester.getCenter(token) - settled).distance, lessThan(2));
    await tester.pump(const Duration(seconds: 4));
    expect((tester.getCenter(token) - settled).distance, greaterThan(20));
    expect(decorFrozen, isTrue);
    await tester.pump(const Duration(seconds: 16));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 8));
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('music and NFT share frames without repainting the profile card', (
    tester,
  ) async {
    var cardPaints = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: _paint,
            child: CustomPaint(
              painter: _CountCardPaints(() => cardPaints++),
              child: SizedBox(
                width: 280,
                child: ProfileGiftOrbit(
                  avatarCenterY: 71,
                  background: const ColoredBox(color: Color(0xff000000)),
                  gifts: const [
                    ProfileOrbitGift(
                      id: 'nft',
                      child: ColoredBox(key: _token, color: Color(0xff00ff00)),
                    ),
                  ],
                  content: const SizedBox(
                    height: 190,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(top: 23),
                        child: AudioSpectrumRing(
                          radius: 48,
                          playing: true,
                          child: SizedBox.square(dimension: 96),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final painter = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(AudioSpectrumRing),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    var ringTicks = 0;
    void countTick() => ringTicks++;
    painter.addListener(countTick);
    addTearDown(() => painter.removeListener(countTick));

    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    final paintsBefore = cardPaints;
    final before = tester.getCenter(find.byKey(_token));
    final ringTicksBefore = ringTicks;
    await tester.pump(const Duration(seconds: 2));
    final after = tester.getCenter(find.byKey(_token));
    expect((after - before).distance, greaterThan(10));
    expect(ringTicks, greaterThan(ringTicksBefore));
    expect(cardPaints, paintsBefore);

    // Check composited pixels as well as localToGlobal: the retained layer
    // must actually submit the new pose, not just move the hit target.
    final paint = tester.renderObject<RenderRepaintBoundary>(find.byKey(_paint));
    final local = paint.globalToLocal(after);
    final green = await tester.runAsync(() async {
      final image = await paint.toImage();
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final color = bytes.getUint8(
        4 * (local.dy.round() * image.width + local.dx.round()) + 1,
      );
      image.dispose();
      return color;
    });
    expect(green, greaterThan(100));
  });

  testWidgets('several painted emblems reuse native-resolution sprites with music', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    const ids = ['one', 'two', 'three'];
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 280,
            child: ProfileGiftOrbit(
              avatarCenterY: 71,
              background: const ColoredBox(color: Color(0xff000000)),
              content: const SizedBox(
                height: 190,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: EdgeInsets.only(top: 23),
                    child: AudioSpectrumRing(
                      radius: 48,
                      playing: true,
                      child: SizedBox.square(dimension: 96),
                    ),
                  ),
                ),
              ),
              gifts: [
                for (final id in ids)
                  ProfileOrbitGift(
                    id: id,
                    child: PressScale(
                      maxTiltAngle: .46,
                      planarSprite: true,
                      artworkPerspective: true,
                      child: GestureDetector(
                        key: ValueKey(id),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => taps++,
                        child: ProfileOrbitArtwork(
                          child: ArtifactEmblem(
                            giftId: id,
                            icon: Icons.star,
                            color: const Color(0xffe6ba71),
                            isFavorite: false,
                            size: 30,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byType(ArtifactEmblem), findsNWidgets(3));
    // Scene rasterization uses the native render thread. Yield to it, then
    // pump the test zone to deliver the Future and swap in each image.
    for (var i = 0; i < 250 && find.byType(RawImage).evaluate().length < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(
        const Duration(milliseconds: 20),
      ));
      await tester.pump();
    }
    final raw = find.byType(RawImage);
    expect(raw, findsNWidgets(3));
    expect(find.byType(ArtifactEmblem), findsNothing);
    final sprites = {
      for (final id in ids)
        id: tester
            .widget<RawImage>(
              find.descendant(of: find.byKey(ValueKey(id)), matching: raw),
            )
            .image!,
    };
    expect(sprites.values.map((image) => image.width), everyElement(inInclusiveRange(194, 195)));
    expect(sprites.values.map((image) => image.height), everyElement(inInclusiveRange(194, 195)));
    final target = find.byKey(const ValueKey('one'));
    final held = await tester.startGesture(
      tester.getCenter(target) + const Offset(5, -6),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    final matrix = tester.widget<Transform>(find.ancestor(
      of: target, matching: find.byKey(const ValueKey('press_scale_transform')),
    )).transform;
    expect(matrix.entry(3, 1).abs(), greaterThan(0));
    expect(matrix.entry(2, 1), 0);
    expect(matrix.entry(2, 0), 0);
    await held.up();
    expect(taps, 1);

    final before = tester.widget<Stack>(find.byKey(_scene));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(tester.widget<Stack>(find.byKey(_scene)), isNot(same(before)));
    expect(find.byType(AudioSpectrumRing), findsOneWidget);
    expect(find.byType(PressScale), findsNWidgets(3));
    for (final id in ids) {
      expect(
        tester
            .widget<RawImage>(
              find.descendant(of: find.byKey(ValueKey(id)), matching: raw),
            )
            .image,
        same(sprites[id]),
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('the avatar physically hides a rear NFT; a visible front gift receives taps over the name', (
    tester,
  ) async {
    MotionPrefs.enabled.value = true;
    await globalPrefs.setString(
      ProfileGiftOrbit.phasePref,
      jsonEncode([.75, {'nft': 0}]),
    );
    var avatarTaps = 0;
    var giftTaps = 0;
    var nameTaps = 0;
    final page = _page(
      onAvatar: () => avatarTaps++,
      onGift: () => giftTaps++,
      onName: () => nameTaps++,
    );
    await tester.pumpWidget(page);
    Stack scene() => tester.widget<Stack>(find.byKey(_scene));
    int index(Key key) => scene().children.indexWhere((child) => child.key == key);
    expect(index(_gift), lessThan(index(_face)));
    final paint = tester.renderObject<RenderRepaintBoundary>(find.byKey(_paint));
    final center = tester.getCenter(find.byKey(_token));
    final local = paint.globalToLocal(center);
    final pixel = await tester.runAsync(() async {
      final image = await paint.toImage();
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final color = bytes.getUint32(
        4 * (local.dy.round() * image.width + local.dx.round()),
        Endian.big,
      );
      image.dispose();
      return color;
    });
    expect(pixel, 0xff0000ff, reason: 'avatar red, not the rear gift green');
    await tester.tapAt(center);
    expect(avatarTaps, 1);
    expect(giftTaps, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await globalPrefs.setString(
      ProfileGiftOrbit.phasePref,
      jsonEncode([.25, {'nft': 0}]),
    );
    await tester.pumpWidget(page);
    expect(index(_gift), greaterThan(index(_face)));
    final frontCenter = tester.getCenter(find.byKey(_token));
    expect(tester.getRect(find.byKey(_name)).contains(frontCenter), isTrue);
    await tester.tapAt(frontCenter);
    expect(nameTaps, 0);
    expect(giftTaps, 1);
  });

  testWidgets('holding slows a tappable gift, reduced motion stops it', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(_page(onGift: () => taps++));
    final token = find.byKey(_token);
    final start = tester.getCenter(token);
    final gesture = await tester.startGesture(start);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final held = tester.getCenter(token);
    expect((held - start).distance, inExclusiveRange(.1, 8));
    await tester.pump(const Duration(seconds: 1));
    expect((tester.getCenter(token) - held).distance, inExclusiveRange(.1, 8));
    await gesture.up();
    expect(taps, 1);
    // Flutter establishes the ticker epoch on its first transient frame.
    // Pump that frame before advancing fake time.
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    final frozen = tester.getCenter(token);
    expect((frozen - start).distance, greaterThan(2));

    MotionPrefs.enabled.value = true;
    await tester.pump(const Duration(seconds: 10));
    expect(tester.getCenter(token), frozen);
    expect(tester.binding.transientCallbackCount, 0);

    MotionPrefs.enabled.value = false;
    await tester.pump(); // Runs the post-frame playback reconciliation.
    await tester.pump(); // First transient frame: resumed ticker time is 0.
    expect((tester.getCenter(token) - frozen).distance, lessThan(.001));
    await tester.pump(const Duration(seconds: 3));
    expect((tester.getCenter(token) - frozen).distance, greaterThan(2));
  });
}

class _CountCardPaints extends CustomPainter {
  _CountCardPaints(this.onPaint);
  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(covariant _CountCardPaints oldDelegate) => false;
}
