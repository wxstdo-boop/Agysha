import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/profile_gift.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/new_year_event_service.dart';
import 'package:agysha/services/profile_service.dart';
import 'package:agysha/widgets/audio_spectrum_ring.dart';
import 'package:agysha/widgets/gift_card_3d.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/screens/profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmpDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    tmpDir = await Directory.systemTemp.createTemp('agysha_gift_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tmpDir.path,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.wetcorp.agysha/haptics'),
          (call) async => null,
        );
    await ProfileService().load();
  });

  tearDown(() async {
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  group('Profile Gifts, Audio Spectrum & Zen Clicker', () {
    test('ProfileService manages prestigeTitle and zenKarma', () async {
      final service = ProfileService();
      expect(service.prestigeTitle, ProfileService.defaultPrestigeTitle);
      expect(service.zenKarma, 0);

      await service.incrementZenKarma(5);
      expect(service.zenKarma, 5);

      await service.setPrestigeTitle('Night City Legend');
      expect(service.prestigeTitle, 'Night City Legend');
    });

    test('existing titles removed from the picker remain saved', () async {
      final service = ProfileService();
      const legacy = 'Cyberpunk 2077 Legend';
      await service.setPrestigeTitle(legacy);
      await service.load();
      expect(service.prestigeTitle, legacy);
    });

    test(
      'ProfileService loads initial showcase and toggles favorite',
      () async {
        final service = ProfileService();
        expect(service.gifts.isNotEmpty, isTrue);

        final firstGift = service.gifts.first;
        final initialFav = firstGift.isFavorite;

        await service.toggleGiftFavorite(firstGift.id);
        expect(service.gifts.first.isFavorite, !initialFav);
      },
    );

    testWidgets('GiftCard3D renders rarity, serial and title', (tester) async {
      final testGift = ProfileGift(
        id: 'test_artifact',
        title: 'Тестовый артефакт',
        description: 'Описание тестового артефакта',
        icon: Icons.star_rounded,
        rarity: GiftRarity.legendary,
        serialNumber: 42,
        unlockedAt: 123456789,
        buffText: '+10% к бодрости',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: GiftCard3D(gift: testGift)),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Тестовый артефакт'), findsOneWidget);
      expect(find.text('#0042'), findsOneWidget);
      expect(find.text('ЛЕГЕНДАРНЫЙ'), findsOneWidget);
      expect(find.text('+10% к бодрости'), findsOneWidget);
    });

    testWidgets('AudioSpectrumRing renders around child without errors', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: AudioSpectrumRing(
                radius: 48,
                playing: false,
                child: Container(width: 96, height: 96, color: Colors.blue),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(AudioSpectrumRing), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'ProfileScreen renders header with spectrum, prestige title and gifts shelf',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          const LocaleProvider(
            locale: Locale('ru'),
            child: MaterialApp(home: ProfileScreen()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(AudioSpectrumRing), findsOneWidget);
        expect(find.textContaining('Дзен:'), findsNothing);
        expect(find.text(ProfileService.defaultPrestigeTitle), findsOneWidget);
        final heading = find.text('Коллекция артефактов');
        final panel = find
            .ancestor(of: heading, matching: find.byType(PressScale))
            .first;
        final face = find
            .descendant(
              of: panel,
              matching: find.byKey(const ValueKey('press_scale_transform')),
            )
            .first;
        double inkWidth() =>
            (tester.getTopRight(heading) - tester.getTopLeft(heading)).distance;
        final idleWidth = inkWidth();
        final bounds = tester.getRect(panel);
        final hold = await tester.startGesture(
          Offset(bounds.left + bounds.width * .78, bounds.top + 22),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        final mid = tester.widget<Transform>(face).transform.entry(0, 2).abs();
        expect(mid, inExclusiveRange(0, .03));
        await tester.pump(const Duration(milliseconds: 340));
        final pose = tester.widget<Transform>(face).transform;
        expect(pose.entry(0, 0), lessThan(.99));
        expect(pose.entry(0, 2).abs(), greaterThan(.03));
        expect(inkWidth(), closeTo(idleWidth * Offset(pose.entry(0,0),pose.entry(1,0)).distance, 1e-6));
        await hold.cancel();
        await tester.pumpAndSettle();
        expect(tester.widget<Transform>(face).transform.entry(0, 2), 0);
        expect(inkWidth(), closeTo(idleWidth, 1e-6));
        expect(find.byType(GiftCard3D), findsWidgets);
        await tester.tap(find.text(ProfileService.defaultPrestigeTitle));
        await tester.pumpAndSettle();
        final list = find.byKey(const ValueKey('profile_prestige_list'));
        final marks = tester
            .widgetList<Text>(
              find.descendant(
                of: list,
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Text &&
                      w.key is ValueKey<String> &&
                      (w.key as ValueKey<String>).value.startsWith(
                        'title_mark_',
                      ),
                ),
              ),
            )
            .map((w) => w.data)
            .toSet();
        expect(marks, hasLength(18));
        final last = find.byKey(
          const ValueKey('prestige_chrome_Последний самурай'),
        );
        expect(
          tester.getBottomLeft(list).dy,
          closeTo(tester.getBottomLeft(last).dy, 2),
        );
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(find.text('⚔️'), findsOneWidget);
        expect(await NewYearEventService().grantPrize(), isTrue);
        await tester.pumpAndSettle();
        final events = find.byKey(const ValueKey('new_year_completed'));
        await tester.scrollUntilVisible(
          events,
          450,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.textContaining('Событие завершено'), findsNothing);
        expect(
          tester.widget<Semantics>(events).properties.label,
          'Событие завершено',
        );
        expect(
          find.descendant(
            of: events,
            matching: find.byIcon(Icons.park_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: events,
            matching: find.byIcon(Icons.check_rounded),
          ),
          findsOneWidget,
        );
        final pill = find.descendant(
          of: events,
          matching: find.byKey(const ValueKey('new_year_completed_pill')),
        );
        final fill =
            tester.widget<DecoratedBox>(pill).decoration as BoxDecoration;
        expect(fill.color!.g, greaterThan(fill.color!.r));
        expect(fill.color!.a, inExclusiveRange(0, 1));
        final eventTitle = find.text('Новогодний ивент');
        expect(eventTitle, findsOneWidget);
        expect(
          tester.getCenter(events).dy,
          closeTo(tester.getCenter(eventTitle).dy, 1),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('profile music card tilts without squeezing its heading', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const LocaleProvider(
          locale: Locale('ru'),
          child: MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      final heading = find.text('Твоя музыка');
      final card = find
          .ancestor(of: heading, matching: find.byType(PressScale))
          .first;
      final face = find
          .descendant(
            of: card,
            matching: find.byKey(const ValueKey('press_scale_transform')),
          )
          .first;
      Matrix4 chrome() => tester.widget<Transform>(face).transform;
      double inkWidth() =>
          (tester.getTopRight(heading) - tester.getTopLeft(heading)).distance;
      final idleWidth = inkWidth();
      final bounds = tester.getRect(card);
      final gesture = await tester.startGesture(
        Offset(bounds.left + bounds.width * .8, bounds.top + 16),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final start = chrome();
      expect(start.entry(0, 2).abs(), lessThan(0.01));
      await tester.pump(const Duration(milliseconds: 180));
      final mid = chrome().entry(0, 2).abs();
      expect(mid, greaterThan(start.entry(0, 2).abs()));
      await tester.pump(const Duration(milliseconds: 348));
      final tilt = chrome();
      expect(mid, lessThan(tilt.entry(0, 2).abs()));
      expect(tilt.entry(1, 0).abs(), inExclusiveRange(0.008, 0.04));
      expect(tilt.entry(0, 2).abs(), inExclusiveRange(0.055, 0.17));
      expect(tilt.entry(0, 0), lessThan(0.99));
      expect(tilt.entry(3, 0), 0);
      expect(tilt.entry(3, 1), 0);
      expect(inkWidth(), closeTo(idleWidth * Offset(tilt.entry(0,0),tilt.entry(1,0)).distance, 1e-6));
      final fade = find
          .ancestor(of: heading, matching: find.byType(Opacity))
          .first;
      expect(tester.widget<Opacity>(fade).opacity, closeTo(0.96, 0.002));
      expect(tester.widget<PressScale>(card).pressOverlay, isNull);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('prestige picker scrolls to the new titles on a phone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 590);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const LocaleProvider(
          locale: Locale('ru'),
          child: MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      final profileTitle = tester.element(
        find.text(ProfileService.defaultPrestigeTitle),
      );
      expect(TickerMode.valuesOf(profileTitle).enabled, isTrue);
      await tester.tap(find.text(ProfileService.defaultPrestigeTitle));
      await tester.pump();
      final sheetTitle = find.text('Престижный титул профиля');
      await tester.pump(const Duration(milliseconds: 120));
      final openingY = tester.getTopLeft(sheetTitle).dy;
      expect(TickerMode.valuesOf(profileTitle).enabled, isFalse);
      expect(TickerMode.valuesOf(tester.element(sheetTitle)).enabled, isTrue);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(sheetTitle).dy, lessThan(openingY));

      final list = find.byKey(const ValueKey('profile_prestige_list'));
      final scroll = find.descendant(
        of: list,
        matching: find.byType(Scrollable),
      );
      final title = find.text('Последний самурай');
      expect(list, findsOneWidget);
      expect(find.text('Cyberpunk 2077 Legend'), findsNothing);
      final firstChip = find.byKey(
        const ValueKey(
          'prestige_chrome_${ProfileService.defaultPrestigeTitle}',
        ),
      );
      Rect chip(String title) =>
          tester.getRect(find.byKey(ValueKey('prestige_chrome_$title')));
      final first = tester.getRect(firstChip);
      final third = chip('Стальной кулак');
      expect(chip('Ронин').top, first.top);
      expect(third.top, first.top);
      expect(third.right, closeTo(tester.getRect(list).right, .01));
      expect(chip('Снайпер').top, greaterThan(first.bottom));
      final decoration =
          tester.widget<DecoratedBox>(firstChip).decoration as BoxDecoration;
      expect(decoration.borderRadius, isA<BorderRadius>());
      expect(decoration.boxShadow, isNotEmpty);
      expect(
        tester.getSize(firstChip).width,
        lessThan(tester.getSize(list).width),
      );
      final chipText = find.descendant(
        of: list,
        matching: find.text(ProfileService.defaultPrestigeTitle),
      );
      final textSize = tester.getSize(chipText);
      final touch = await tester.startGesture(
        tester.getCenter(firstChip) + const Offset(20, 6),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      final label = tester.renderObject(chipText).getTransformTo(null);
      final surface = tester.renderObject(firstChip).getTransformTo(null);
      expect(label.entry(0, 2).abs(), greaterThan(0.02));
      expect(label.entry(3, 0), 0);
      expect(label.entry(3, 1), 0);
      expect(surface.entry(0, 0), lessThan(.97));
      expect(label.entry(0, 2), closeTo(surface.entry(0, 2), 1e-6));
      expect(label.storage.take(12), orderedEquals(surface.storage.take(12)));
      expect(tester.getSize(chipText), textSize);
      await touch.cancel();
      await tester.pumpAndSettle();
      expect(tester.renderObject(chipText).getTransformTo(null).entry(1, 0), 0);
      expect(title, findsNothing); // Off-screen rows are not built eagerly.
      await tester.scrollUntilVisible(title, 175, scrollable: scroll);
      await tester.pumpAndSettle();
      expect(title.hitTestable(), findsOneWidget);
      await tester.tapAt(tester.getCenter(title));
      await tester.pump();
      final closingY = tester.getTopLeft(sheetTitle).dy;
      await tester.pump(const Duration(milliseconds: 130));
      expect(tester.getTopLeft(sheetTitle).dy, greaterThan(closingY));
      expect(
        ProfileService().prestigeTitle,
        ProfileService.defaultPrestigeTitle,
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(list, findsNothing);
      expect(ProfileService().prestigeTitle, 'Последний самурай');
      await tester.pump();
      await tester.pumpAndSettle();
      final pill = find.byKey(const ValueKey('prestige_pill'));
      final wide = tester.getSize(pill);
      unawaited(ProfileService().setPrestigeTitle('Ронин'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 195));
      final middle = tester.getSize(pill);
      await tester.pumpAndSettle();
      final narrow = tester.getSize(pill);
      expect(middle.width, inExclusiveRange(narrow.width, wide.width));
      expect(middle.height, wide.height);
      expect(narrow.height, wide.height);
      expect(
        TickerMode.valuesOf(
          tester.element(find.byType(ListView).first),
        ).enabled,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
