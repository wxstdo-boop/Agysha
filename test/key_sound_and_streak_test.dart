import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/key_click_audio.dart';
import 'package:agysha/services/key_sound.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/sounds.dart';
import 'package:agysha/widgets/ada_tap_ripple.dart';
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

    test('звук слышен, но не клиппует, и кончается тишиной', () {
      final bytes = renderKeyClickWav();
      final d = ByteData.sublistView(bytes);
      var peak = 0;
      for (var i = 44; i < bytes.length; i += 2) {
        final v = d.getInt16(i, Endian.little).abs();
        if (v > peak) peak = v;
      }
      // Слышимый «ток», но не в упоре: владелец назвал прежний клик
      // «чересчур громким», поэтому пик держим около половины шкалы.
      expect(peak, greaterThan(12000));
      expect(peak, lessThanOrEqualTo(19000));
      // Последняя выборка почти нулевая — нет железного щелчка на конце.
      final last = d.getInt16(bytes.length - 2, Endian.little).abs();
      expect(last, lessThan(400));
    });

    test('клик не забирает аудиофокус — музыка не останавливается', () {
      final ctx = KeySound.audioContextForTesting;
      expect(
        ctx.android.audioFocus,
        AndroidAudioFocus.none,
        reason: 'с фокусом GAIN Android ставит чужую музыку на паузу',
      );
      expect(
        ctx.iOS.category,
        AVAudioSessionCategory.ambient,
        reason: 'ambient + mixWithOthers: клик поверх плеера',
      );
      // ambient сам по себе смешивается с плеером и слушает «без звука».
      expect(ctx.iOS.options, isEmpty);
    });

    test('звук тёмный и мягкий: энергия сидит в низах', () {
      final bytes = renderKeyClickWav();
      final d = ByteData.sublistView(bytes);
      final n = (d.lengthInBytes - 44) ~/ 2;
      final x = List<double>.generate(
        n,
        (i) => d.getInt16(44 + i * 2, Endian.little) / 32768.0,
      );
      const sr = 44100.0;
      // Центр тяжести спектра до 4 кГц: у тёмного «пока» он заметно ниже
      // 1 кГц, у резкого клика уезжает вверх.
      var num = 0.0;
      var den = 0.0;
      for (var f = 60.0; f <= 4000.0; f += 40.0) {
        var re = 0.0;
        var im = 0.0;
        for (var i = 0; i < n; i++) {
          final a = 2 * 3.141592653589793 * f * i / sr;
          re += x[i] * math.cos(a);
          im -= x[i] * math.sin(a);
        }
        final mag = math.sqrt(re * re + im * im);
        num += f * mag;
        den += mag;
      }
      final centroid = num / den;
      expect(centroid, lessThan(1200), reason: 'центр тяжести $centroid Гц');
    });

    test(
      'клик тихий: пик не выше −5 dBFS, а громкость плеера ниже единицы',
      () {
        final bytes = renderKeyClickWav();
        final d = ByteData.sublistView(bytes);
        final n = (d.lengthInBytes - 44) ~/ 2;
        var peak = 0.0;
        for (var i = 0; i < n; i++) {
          final a = d.getInt16(44 + i * 2, Endian.little).abs() / 32768.0;
          if (a > peak) peak = a;
        }
        final dbfs = 20 * math.log(peak) / math.ln10;
        expect(
          dbfs,
          lessThan(-5.0),
          reason: 'слишком громко: $dbfs dBFS (владелец: «чересчур громкий»)',
        );
        expect(
          KeySound.clickVolume,
          lessThan(0.7),
          reason: 'полная громкость плеера бьёт по ушам',
        );
      },
    );

    test('клик подчиняется общим звукам, старый флаг Ады не мешает', () async {
      SharedPreferences.setMockInitialValues({'ada_key_sound': false});
      await initPrefs();
      final previous = Sounds.enabled;
      addTearDown(() => Sounds.enabled = previous);

      Sounds.enabled = true;
      expect(KeySound.enabled, isTrue);
      await globalPrefs.setBool('ada_key_sound', true);
      Sounds.enabled = false;
      expect(KeySound.enabled, isFalse);
    });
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

    testWidgets('капсула только показывает число — тапа и раскрытия нет', (
      tester,
    ) async {
      addTearDown(() => AiGuideService.adaStreak.value = 0);
      await pumpPill(tester, 7);
      final pill = find.byType(HotStreakPill);
      expect(pill, findsOneWidget);
      expect(find.byKey(const ValueKey('hot_streak_7')), findsOneWidget);
      expect(find.text('дней подряд'), findsNothing);

      // Пункт «эффекты нажатия на стрик» убран целиком: внутри капсулы
      // нет ни одного обработчика касания, поэтому тап ничего не меняет.
      expect(
        find.descendant(of: pill, matching: find.byType(GestureDetector)),
        findsNothing,
      );
      expect(
        find.descendant(of: pill, matching: find.byType(InkWell)),
        findsNothing,
      );

      await tester.tap(pill);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(find.text('дней подряд'), findsNothing);
      expect(find.byKey(const ValueKey('hot_streak_7')), findsOneWidget);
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

  testWidgets('буквы клавиатуры крупные, а клавиши не сжаты', (tester) async {
    tester.view.physicalSize = const Size(900, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: InlineKeyboard(
              onChar: (_) {},
              onBackspace: () {},
              onSpace: () {},
              keyHeight: 60,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final glyph = tester.widget<Text>(find.text('а'));
    expect(glyph.style?.fontSize, 26, reason: 'буква должна быть крупной');

    // Владелец: «скукожил клавиши и уменьшил». Шляпка не ниже 56 px,
    // а палец должен попадать в неё целиком.
    final cap = tester.getRect(
      find
          .ancestor(of: find.text('а'), matching: find.byType(PressScale))
          .first,
    );
    expect(cap.height, greaterThanOrEqualTo(56));
    expect(cap.width, greaterThanOrEqualTo(36));
  });

  testWidgets(
    'крупный системный шрифт не раздувает клавиши и не сдвигает ряд',
    (tester) async {
      // У владельца включён увеличенный системный шрифт. Раньше он умножал и
      // глиф клавиатуры: при 1.3 буква занимала всю шляпку, ряд читался
      // «сжатым» и съехавшим, а подпись вылезала из-под фона клавиши.
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<Rect> glyphRect(double scale) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: MaterialApp(
              home: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: InlineKeyboard(
                    onChar: (_) {},
                    onBackspace: () {},
                    onSpace: () {},
                    keyHeight: 60,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        return tester.getRect(find.text('й').first);
      }

      final normal = await glyphRect(1.0);
      final large = await glyphRect(1.3);
      expect(
        large.width,
        lessThanOrEqualTo(normal.width + 0.5),
        reason: 'системный масштаб не должен раздувать букву: ряд «съезжает»',
      );
      expect(
        large.height,
        lessThanOrEqualTo(normal.height + 0.5),
        reason: 'буква не должна вылезать из шляпки',
      );

      // Шляпка шире буквы: остаётся фон по краям, а не буква в упор.
      final cap = tester.getRect(
        find
            .ancestor(of: find.text('й'), matching: find.byType(PressScale))
            .first,
      );
      expect(cap.width - large.width, greaterThanOrEqualTo(4));
    },
  );

  testWidgets('касание даёт скруглённый блик с глубиной и не ест тапы', (
    tester,
  ) async {
    var taps = 0;
    final boundary = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: boundary,
            child: AdaTapRipple(
              child: ColoredBox(
                color: const Color(0xFF303030),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: TextButton(
                    onPressed: () => taps++,
                    child: const Text('кнопка'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('кнопка'));
    await tester.pumpAndSettle();
    expect(taps, 1, reason: 'общий эффект не должен есть касания кнопки');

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

    final before = await shot();
    await tester.tapAt(const Offset(200, 400));
    await tester.pump();
    expect(await shot(), before, reason: 'нет вспышки в первом кадре');
    await tester.pump(const Duration(milliseconds: 50));
    final peak = await shot();
    ({int delta, int area}) measure(Uint8List frame) {
      var area = 0;
      var delta = 0;
      for (var i = 0; i < before.length; i += 4) {
        final dr = frame[i] - before[i];
        final dg = frame[i + 1] - before[i + 1];
        if (dr > 1 && dr > dg) area++;
        if (dr > delta) delta = dr;
      }
      return (delta: delta, area: area);
    }

    final strongest = measure(peak);
    expect(strongest.delta, inInclusiveRange(13, 25));
    expect(strongest.area, inInclusiveRange(250, 750));
    final width = tester.getSize(find.byType(AdaTapRipple)).width.toInt();
    int redAt(int x, int y) {
      final i = (y * width + x) * 4;
      return peak[i] - before[i];
    }

    // Блик внутри капли, не плоская сплошная заливка и не яркая кромка.
    expect(redAt(196, 395), greaterThan(redAt(204, 405)));
    expect(redAt(204, 405), greaterThan(redAt(212, 410)));
    expect(redAt(220, 420), 0);
    await tester.pump(const Duration(milliseconds: 160));
    final tail = measure(await shot());
    expect(tail.delta, lessThan(strongest.delta ~/ 2));
    await tester.pumpAndSettle(const Duration(milliseconds: 370));
    expect(tester.hasRunningAnimations, isFalse);
    expect(await shot(), before, reason: 'оттенок должен полностью исчезнуть');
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
