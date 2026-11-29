import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/key_click_audio.dart';
import 'package:agysha/services/key_sound.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/hot_streak_pill.dart';
import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:agysha/widgets/press_scale.dart';

void main() {
  group('звук нажатия клавиши', () {
    test('WAV валиден: заголовок, 16-бит PCM моно, без обрыва', () {
      final bytes = renderKeyClickWav();
      expect(bytes.length, greaterThan(44));
      final d = ByteData.sublistView(bytes);
      String tag(int at) => String.fromCharCodes(bytes.sublist(at, at + 4));
      expect(tag(0), 'RIFF');
      expect(tag(8), 'WAVE');
      expect(tag(12), 'fmt ');
      expect(tag(36), 'data');
      expect(d.getUint16(20, Endian.little), 1, reason: 'PCM');
      expect(d.getUint16(22, Endian.little), 1, reason: 'моно');
      expect(d.getUint32(24, Endian.little), 44100);
      expect(d.getUint16(34, Endian.little), 16);
      final dataBytes = d.getUint32(40, Endian.little);
      expect(dataBytes, bytes.length - 44);
      expect(d.getUint32(4, Endian.little), 36 + dataBytes);
    });

    test('звук громкий, но не клиппует, и кончается тишиной', () {
      final bytes = renderKeyClickWav();
      final d = ByteData.sublistView(bytes);
      var peak = 0;
      for (var i = 44; i < bytes.length; i += 2) {
        final v = d.getInt16(i, Endian.little).abs();
        if (v > peak) peak = v;
      }
      // Слышимый «ток»: пик близок к полной шкале, но не в упоре.
      expect(peak, greaterThan(25000));
      expect(peak, lessThanOrEqualTo(32767));
      // Последняя выборка почти нулевая — нет железного щелчка на конце.
      final last = d.getInt16(bytes.length - 2, Endian.little).abs();
      expect(last, lessThan(400));
    });

    test(
      'настройка по умолчанию включена и переключатель сохраняется',
      () async {
        SharedPreferences.setMockInitialValues({});
        await initPrefs();
        KeySound.enabled = true;
        addTearDown(() => KeySound.enabled = true);

        expect(await KeySound.readEnabled(), isTrue);

        await KeySound.setEnabled(false);
        expect(KeySound.enabled, isFalse);
        expect(globalPrefs.getBool('ada_key_sound'), isFalse);
        expect(await KeySound.readEnabled(), isFalse);

        await KeySound.setEnabled(true);
        expect(await KeySound.readEnabled(), isTrue);
      },
    );
  });

  group('капсула стрика', () {
    Future<void> pumpPill(WidgetTester tester, int streak) async {
      AiGuideService.adaStreak.value = streak;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Center(child: const HotStreakPill())),
        ),
      );
      await tester.pump();
    }

    testWidgets('тап раскрывает расшифровку, повторный — сворачивает', (
      tester,
    ) async {
      addTearDown(() => AiGuideService.adaStreak.value = 0);
      await pumpPill(tester, 7);

      final pill = find.byType(HotStreakPill);
      expect(pill, findsOneWidget);
      expect(find.byKey(const ValueKey('hot_streak_7')), findsOneWidget);

      final explanation = find.textContaining(RegExp('дней подряд|streak'));
      expect(explanation, findsNothing);

      await tester.tap(pill);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(
        explanation,
        findsWidgets,
        reason: 'тап по капсуле должен раскрыть расшифровку',
      );

      await tester.tap(pill);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(
        explanation,
        findsNothing,
        reason: 'повторный тап сворачивает расшифровку',
      );
    });

    testWidgets('при нулевом стрике капсулы нет', (tester) async {
      addTearDown(() => AiGuideService.adaStreak.value = 0);
      await pumpPill(tester, 0);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('hot_streak_0')), findsNothing);
      expect(find.byType(Icon), findsNothing);
    });
  });

  testWidgets('нажатие клавиши плавно подсвечивает её фон', (tester) async {
    tester.view.physicalSize = const Size(900, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final chars = <String>[];
    final boundary = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: RepaintBoundary(
              key: boundary,
              child: InlineKeyboard(
                onChar: chars.add,
                onBackspace: () {},
                onSpace: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final keyA = find.text('а');
    expect(keyA, findsOneWidget, reason: 'клавиша «а» должна быть на панели');
    final cap = find
        .ancestor(of: keyA, matching: find.byType(PressScale))
        .first;
    // У буквы должна быть своя подсветка нажатия, а не только вдавливание.
    expect(tester.widget<PressScale>(cap).pressOverlay, isNotNull);

    final boardRect = tester.getRect(find.byKey(boundary));
    final keyRect = tester.getRect(cap).shift(-boardRect.topLeft);
    final keyCenter = tester.getCenter(keyA);

    Future<Uint8List> shot() async {
      final ro =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      late Uint8List out;
      await tester.runAsync(() async {
        final img = await ro.toImage();
        final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        out = data!.buffer.asUint8List();
        img.dispose();
      });
      return out;
    }

    int changedIn(Rect r, Uint8List a, Uint8List b, int width) {
      var n = 0;
      for (var y = r.top.round(); y < r.bottom.round(); y++) {
        for (var x = r.left.round(); x < r.right.round(); x++) {
          final i = (y * width + x) * 4;
          final d =
              (a[i] - b[i]).abs() +
              (a[i + 1] - b[i + 1]).abs() +
              (a[i + 2] - b[i + 2]).abs();
          if (d > 8) n++;
        }
      }
      return n;
    }

    final before = await shot();
    final g = await tester.startGesture(keyCenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final pressed = await shot();
    await g.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final released = await shot();

    final area = (keyRect.width * keyRect.height).round();
    expect(
      changedIn(keyRect, before, pressed, 900),
      greaterThan(area ~/ 3),
      reason: 'шляпка нажатой клавиши должна заметно измениться',
    );
    expect(
      changedIn(keyRect, before, released, 900),
      lessThan(area ~/ 8),
      reason: 'после отпускания клавиша возвращается к прежнему виду',
    );
    expect(chars, contains('а'));
  });

  group('подсветка нажатия', () {
    testWidgets('проявляется постепенно и гаснет в покое', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final overlay = pressTintOverlay(
        const BorderRadius.all(Radius.circular(16)),
        color: const Color(0xFF102030),
        strength: 0.16,
      );

      double alphaAt(double progress) {
        final widget = overlay(ctx, progress);
        if (widget is SizedBox) return 0;
        final deco = (widget as IgnorePointer).child! as DecoratedBox;
        return ((deco.decoration as BoxDecoration).color!).a;
      }

      expect(alphaAt(0), 0);
      final low = alphaAt(0.35);
      final mid = alphaAt(0.7);
      final full = alphaAt(1);
      expect(low, greaterThan(0));
      expect(low, lessThan(mid));
      expect(mid, lessThan(full));
      expect(full, closeTo(0.16, 0.001));
    });
  });
}
