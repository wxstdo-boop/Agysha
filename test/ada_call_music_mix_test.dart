import 'package:agysha/services/music_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('call ducks only the music gain and restores it without a jump', (
    tester,
  ) async {
    final points = <double>[];
    late final AdaCallMusicMix mix;
    mix = AdaCallMusicMix(onGainChanged: () => points.add(mix.mix(1)));

    expect(mix.mix(1), 1);
    mix.setDucked(true);
    await tester.pump(const Duration(milliseconds: 96));
    final midpoint = mix.mix(1);
    expect(midpoint, inExclusiveRange(0.18, 1));
    expect(mix.mix(0), 0);
    expect(mix.mix(0.5), closeTo(midpoint * 0.5, 0.001));

    mix.setDucked(false);
    expect(mix.mix(1), midpoint);
    await tester.pump(const Duration(milliseconds: 192));
    expect(mix.mix(1), 1);

    mix.setDucked(true);
    await tester.pump(const Duration(milliseconds: 192));
    expect(mix.mix(1), closeTo(0.18, 0.001));
    expect(mix.mix(0.4), closeTo(0.072, 0.001));
    expect(points, isNotEmpty);
  });
}
