import 'package:agysha/utils/ambient_loop.dart';
import 'package:agysha/widgets/audio_spectrum_ring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'avatar playback feedback survives frozen decor and idles on pause',
    (tester) async {
      setDecorFrozen(true);
      addTearDown(() => setDecorFrozen(false));
      const ringKey = ValueKey('ring');
      Widget host({required bool playing, bool visible = true}) => MaterialApp(
        home: Center(
          child: TickerMode(
            enabled: visible,
            child: AudioSpectrumRing(
              key: ringKey,
              radius: 48,
              playing: playing,
              child: const SizedBox.square(dimension: 96),
            ),
          ),
        ),
      );
      await tester.pumpWidget(host(playing: true));
      final painter = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byKey(ringKey),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!;
      var ticks = 0;
      void countTick() => ticks++;
      painter.addListener(countTick);
      await tester.pump(const Duration(milliseconds: 300));
      expect(ticks, greaterThan(0));

      await tester.pumpWidget(host(playing: false));
      final startOfFade = ticks;
      await tester.pump(const Duration(milliseconds: 300));
      expect(ticks, greaterThan(startOfFade));
      await tester.pump(const Duration(milliseconds: 750));
      final idle = ticks;
      await tester.pump(const Duration(milliseconds: 300));
      expect(ticks, idle);

      await tester.pumpWidget(host(playing: true, visible: false));
      final hidden = ticks;
      await tester.pump(const Duration(milliseconds: 300));
      expect(ticks, hidden);
      await tester.pumpWidget(host(playing: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(ticks, greaterThan(hidden));
      painter.removeListener(countTick);
    },
  );
}
