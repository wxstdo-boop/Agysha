import 'dart:io';
import 'dart:ui' as ui;
import 'package:agysha/widgets/tilt_surface.dart';
import 'package:flutter/rendering.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/alarm.dart';
import 'package:agysha/screens/alarms_screen.dart';
import 'package:agysha/screens/stats_screen.dart';
import 'package:agysha/screens/profile_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/timer_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory data;
  const path = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    data = await Directory.systemTemp.createTemp('agysha_stable_label_');
    messenger.setMockMethodCallHandler(path, (call) async {
      return call.method == 'getApplicationDocumentsDirectory'
          ? data.path
          : null;
    });
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    await AlarmService().resetAll();
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(path, null);
    await data.delete(recursive: true);
  });

  Future<void> start(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(320, 720) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> checkLabel(
    WidgetTester tester,
    Finder label, {
    Finder? otherLabel,
    Future<void> Function()? onHold,
  }) async {
    final surfaces = find.ancestor(
      of: label,
      matching: find.byKey(const ValueKey('press_scale_transform')),
    );
    final surface = tester.renderObject<RenderBox>(surfaces.first);
    final labels = [label, ?otherLabel];
    for (final item in labels) {
      expect(
        find.ancestor(of: item, matching: find.byType(TiltLabel)),
        findsOneWidget,
      );
    }
    final boxes = labels.map(tester.renderObject<RenderBox>).toList();
    final sizes = boxes.map((box) => box.size).toList();
    (Offset, Offset) basis(RenderBox box) {
      final anchor = box.localToGlobal(Offset.zero);
      return (
        box.localToGlobal(const Offset(30, 0)) - anchor,
        box.localToGlobal(const Offset(0, 30)) - anchor,
      );
    }

    final rest = boxes.map(basis).toList();
    final restCenter = boxes.first.localToGlobal(
      boxes.first.size.center(Offset.zero),
    );
    final gesture = await tester.startGesture(
      surface.localToGlobal(
        Offset(surface.size.width * .78, surface.size.height * .64),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Both glyph axes follow the same projected face on every frame.
    void checkFrame() {
      final transform = tester.widget<Transform>(surfaces.first);
      expect(transform.filterQuality, isNull);
      for (var i = 0; i < boxes.length; i++) {
        expect(tester.renderObject<RenderBox>(labels[i]), same(boxes[i]));
        expect(boxes[i].size, sizes[i]);
        final (x, y) = basis(boxes[i]);
        final (x0, y0) = rest[i];
        final pose = transform.transform;
        Offset projected(Offset v) => Offset(
          pose.entry(0, 0) * v.dx + pose.entry(0, 1) * v.dy,
          pose.entry(1, 0) * v.dx + pose.entry(1, 1) * v.dy,
        );
        expect((x - projected(x0)).distance, lessThan(1e-6));
        expect((y - projected(y0)).distance, lessThan(1e-6));
      }
    }

    checkFrame();
    await tester.pump(const Duration(milliseconds: 180));
    checkFrame();
    final surfacePose = tester.widget<Transform>(surfaces.first).transform;
    expect(surfacePose.entry(0, 2).abs(), greaterThan(.001));
    // RenderTransform applies its matrix to its child, not its own bounds.
    final chromeX = Offset(
      30 * surfacePose.entry(0, 0),
      30 * surfacePose.entry(1, 0),
    );
    expect(chromeX.distance, lessThan(29.7));
    final heldCenter = boxes.first.localToGlobal(
      boxes.first.size.center(Offset.zero),
    );
    expect((heldCenter - restCenter).distance, greaterThan(.05));
    await onHold?.call();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 100));
    checkFrame();
    await tester.pumpAndSettle();
    checkFrame();
    expect(
      (boxes.first.localToGlobal(boxes.first.size.center(Offset.zero)) -
              restCenter)
          .distance,
      lessThan(1e-6),
    );
    expect(tester.takeException(), isNull);
  }

  testWidgets('Назад и Сохранить в профиле сжимаются и отпускаются', (
    tester,
  ) async {
    await start(tester, const ProfileScreen());
    final saveInk = find.ancestor(
      of: find.text('Сохранить'),
      matching: find.byType(TiltLabel),
    );
    expect(saveInk, paints..drawImageRect());
    for (final item in [
      find.byIcon(Icons.arrow_back_rounded),
      find.text('Сохранить'),
    ]) {
      final face = find
          .ancestor(
            of: item,
            matching: find.byKey(const ValueKey('press_scale_transform')),
          )
          .first;
      Matrix4 pose() => tester.widget<Transform>(face).transform;
      final rect = tester.getRect(face);
      final pointer = await tester.startGesture(
        rect.centerRight - const Offset(10, 0),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(saveInk, paints..drawImageRect());
      expect(pose().entry(0, 0), lessThan(.97));
      expect(pose().entry(0, 2).abs(), greaterThan(.02));
      await pointer.cancel();
      await tester.pumpAndSettle();
      expect(pose().isIdentity(), isTrue);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Общий прогресс: размер текста стабилен при наклоне', (
    tester,
  ) async {
    await start(tester, const RealityCheckStatsScreen());
    await checkLabel(
      tester,
      find.text('Общий прогресс'),
      otherLabel: find.text('0%'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Время и звонок будильника остаются видимы при вложенном нажатии',
    (tester) async {
      await tester.runAsync(() async {
        await AlarmService().load();
        await AlarmService().add(
          Alarm(id: 'nested', time: const TimeOfDay(hour: 6, minute: 25)),
        );
        await TimerService().load();
      });
      final key = GlobalKey();
      await start(
        tester,
        RepaintBoundary(key: key, child: const AlarmsScreen()),
      );
      final card = find.byKey(const ValueKey('item_alarm_nested'));
      final bell = find.descendant(
        of: card,
        matching: find.byIcon(Icons.notifications_active_outlined),
      );
      final time = find.descendant(of: card, matching: find.text('06:25'));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      Future<void> checkPixels() async {
        final countdown = find.descendant(
          of: find.byKey(const ValueKey('next_alarm_hero_pill')),
          matching: find.byType(Text),
        );
        final areas = [
          for (final item in [countdown, time, bell]) tester.getRect(item),
        ];
        final pixels = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int contrast(Rect area) {
            var lo = 255, hi = 0;
            for (var y = (area.top * 2).ceil(); y < area.bottom * 2; y++) {
              for (var x = (area.left * 2).ceil(); x < area.right * 2; x++) {
                final offset = (image.width * y + x) * 4;
                final ink =
                    (data.getUint8(offset) +
                        data.getUint8(offset + 1) +
                        data.getUint8(offset + 2)) ~/
                    3;
                if (ink < lo) lo = ink;
                if (ink > hi) hi = ink;
              }
            }
            return hi - lo;
          }

          final values = areas.map(contrast).toList();
          image.dispose();
          return values;
        });
        expect(pixels, everyElement(greaterThan(35)));
        expect(pixels!.first, greaterThan(110));
      }

      await checkPixels();
      final finger = await tester.startGesture(tester.getCenter(bell));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await checkPixels();
      final faces = find.ancestor(of: bell, matching: find.byType(TiltSurface));
      final layers = tester
          .renderObjectList<RenderTiltSurface>(faces)
          .where((r) => r.debugLayer is ImageFilterLayer);
      expect(faces, findsAtLeastNWidgets(2));
      expect(layers, isEmpty);
      await tester.pump(const Duration(milliseconds: 160));
      await checkPixels();
      await finger.cancel();
      await tester.pump(const Duration(milliseconds: 90));
      await checkPixels();
      await tester.pumpAndSettle();
      await checkPixels();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Плашка будильника сохраняет пиксели текста при удержании', (
    tester,
  ) async {
    final hour = DateTime.now().hour == 7 ? 8 : 7;
    await tester.runAsync(() async {
      await AlarmService().load();
      await AlarmService().add(
        Alarm(
          id: 'test_alarm',
          time: TimeOfDay(hour: hour, minute: 5),
        ),
      );
      await TimerService().load();
    });
    await start(tester, const AlarmsScreen());
    final hero = find.byKey(const ValueKey('next_alarm_hero_pill'));
    final label = find.descendant(of: hero, matching: find.byType(Text));
    expect(label, findsOneWidget);
    expect(
      find.descendant(of: hero, matching: find.byType(FittedBox)),
      findsNothing,
    );
    expect(tester.widget<Text>(label).data, contains('0$hour:05'));
    final repaint = find.ancestor(
      of: label,
      matching: find.byType(RepaintBoundary),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(repaint.first);
    final rect = tester.getRect(label);
    final crop = boundary.globalToLocal(rect.topLeft) & rect.size;
    Future<List<int>?> captureLabel() => tester.runAsync(() async {
      const ratio = 3.0;
      final image = await boundary.toImage(pixelRatio: ratio);
      try {
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final left = (crop.left * ratio).ceil() * 4;
        final right = (crop.right * ratio).floor() * 4;
        final top = (crop.top * ratio).ceil();
        final bottom = (crop.bottom * ratio).floor();
        return [
          for (var y = top; y < bottom; y++)
            ...data.buffer.asUint8List(
              data.offsetInBytes + y * image.width * 4 + left,
              right - left,
            ),
        ];
      } finally {
        image.dispose();
      }
    });
    final before = await captureLabel();
    expect(before, isNotEmpty);
    await checkLabel(
      tester,
      label,
      onHold: () async {
        await tester.pump(const Duration(milliseconds: 220));
        final held = await captureLabel();
        expect(held, isNot(orderedEquals(before!)));
        for (final milliseconds in [40, 80, 160]) {
          await tester.pump(Duration(milliseconds: milliseconds));
          expect(await captureLabel(), orderedEquals(held!));
        }
      },
    );
    expect(await captureLabel(), orderedEquals(before!));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
