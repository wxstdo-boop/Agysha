import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:agysha/services/ada_voice_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:agysha/utils/motion_prefs.dart';
import 'package:agysha/services/music_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

void main() {
  testWidgets(
    'Android duck changes only the music gain and restores it without a jump',
    (tester) async {
      final points = <double>[];
      late final MusicFocusMix mix;
      mix = MusicFocusMix(onGainChanged: () => points.add(mix.mix(1)));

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
    },
  );
  testWidgets('call and Android audio focus preserve the profile playhead', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('agysha-music');
    addTearDown(() => directory.deleteSync(recursive: true));
    final sound = File('${directory.path}/song.mp3')..writeAsBytesSync([1]);
    final player = _TrackPlayer();
    final ownCall = AdaVoiceService.instance.callAudioEngaged;
    final events = StreamController<AudioInterruptionEvent>.broadcast();
    final noisy = StreamController<void>.broadcast();
    addTearDown(events.close);
    addTearDown(noisy.close);
    addTearDown(() => ownCall.value = false);
    final previousMotion = MotionPrefs.enabled.value;
    MotionPrefs.enabled.value = true;
    addTearDown(() => MotionPrefs.enabled.value = previousMotion);
    final music = MusicService.withPlaybackForTesting(
      player: player,
      focusEvents: events.stream,
      noisyEvents: noisy.stream,
    );
    addTearDown(music.dispose);
    final other = File('${directory.path}/first.mp3')..writeAsBytesSync([1]);
    final last = File('${directory.path}/last.mp3')..writeAsBytesSync([1]);
    music.setQueue([other.path, sound.path, last.path]);
    final selected = <String?>[];
    void recordSelection() => selected.add(music.path);
    music.addListener(recordSelection);
    // Cover-art discovery may do real file IO on a desktop test runner.
    expect(await tester.runAsync(() => music.play(sound.path)), isTrue);
    await tester.pump();
    music.removeListener(recordSelection);
    expect(selected, isNotEmpty);
    expect(selected, everyElement(sound.path));
    player.playhead = const Duration(seconds: 19);
    expect(music.path, sound.path);
    expect(player.currentVolume, 1);

    expect(player.currentIndex, 1);
    music.setQueue([sound.path, last.path]);
    await tester.pump();
    expect(music.path, sound.path);
    await tester.pump(const Duration(milliseconds: 25));
    expect(player.currentIndex, 0);
    music.setQueue([sound.path]);
    await tester.pump();
    expect(music.path, sound.path);
    expect(music.playing, isTrue);
    expect(player.position, const Duration(seconds: 19));

    // The fade starts at the current gain. A simultaneous OS duck/gain
    // must not double that gain or reload the track.
    MotionPrefs.enabled.value = false;
    ownCall.value = true;
    await tester.pump();
    expect(player.currentVolume, 1);
    events
      ..add(AudioInterruptionEvent(true, AudioInterruptionType.duck))
      ..add(AudioInterruptionEvent(false, AudioInterruptionType.duck));
    await tester.pump();
    expect(player.currentVolume, 1);
    expect(player.pauses, 0);
    expect(player.plays, 1);

    // Android may upgrade a duck to a transient loss without sending
    // duck-end, then issue only pause-end when focus returns.
    events
      ..add(AudioInterruptionEvent(true, AudioInterruptionType.duck))
      ..add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await tester.pump();
    expect(player.playing, isFalse);
    expect(music.path, sound.path);
    expect(player.position, const Duration(seconds: 19));
    expect(player.pauses, 1);
    expect(player.plays, 1);

    // Retain the actual pause during focus loss, even if Ada is closed.
    ownCall.value = false;
    await tester.pump();
    expect(player.currentVolume, 1);
    expect(player.plays, 1);

    events.add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await tester.pump();
    expect(player.playing, isTrue);
    expect(player.plays, 2);
    expect(player.loads, 1);
    expect(player.seeks, 0);
    expect(player.position, const Duration(seconds: 19));

    MotionPrefs.enabled.value = true;
    // Explicit pause wins even if Android grants focus afterwards.
    events.add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await tester.pump();
    await music.pause();
    events.add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await tester.pump();
    expect(player.plays, 2);

    expect(await music.toggle(sound.path), isTrue);
    events
      ..add(AudioInterruptionEvent(true, AudioInterruptionType.pause))
      ..add(AudioInterruptionEvent(true, AudioInterruptionType.unknown))
      ..add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await tester.pump();
    expect(player.playing, isFalse);
    expect(player.plays, 3);

    expect(await music.toggle(sound.path), isTrue);
    noisy.add(null);
    await tester.pump();
    events.add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await tester.pump();
    expect(player.playing, isFalse);
    expect(player.plays, 4);
    expect(await music.toggle(sound.path), isTrue);
    MotionPrefs.enabled.value = false;
    final voice = AdaVoiceService.instance;
    const channel = MethodChannel('com.wetcorp.agysha/speech');
    final messenger = tester.binding.defaultBinaryMessenger;
    final routes = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setCallAudioRouteActive') {
        routes.add(call.arguments['active'] as bool);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var ready = false;
    unawaited(voice.setCallAudioEngaged(true).then((_) => ready = true));
    await tester.pump(const Duration(milliseconds: 260));
    expect(ready, isFalse);
    expect(routes, isEmpty);
    expect(player.currentVolume, inExclusiveRange(.25, .75));
    await tester.pump(const Duration(milliseconds: 340));
    expect(player.currentVolume, 0);
    expect(player.playing, isFalse);
    await tester.pump();
    expect(ready, isTrue);
    expect(routes, [true]);
    await voice.setCallAudioEngaged(false);
    await tester.pump();
    expect(player.playing, isTrue);
    expect(player.currentVolume, 0);
    await tester.pump(const Duration(milliseconds: 350));
    expect(player.currentVolume, inExclusiveRange(.25, .75));
    await tester.pump(const Duration(milliseconds: 450));
    expect(player.currentVolume, 1);

    // Closing before the route switch reverses from the current gain.
    final before = player.pauses;
    final entering = voice.setCallAudioEngaged(true);
    await tester.pump(const Duration(milliseconds: 240));
    final halfway = player.currentVolume;
    expect(halfway, inExclusiveRange(.2, .85));
    await voice.setCallAudioEngaged(false);
    await entering;
    expect(player.currentVolume, halfway);
    await tester.pump(const Duration(milliseconds: 750));
    expect(player.currentVolume, 1);
    expect(player.pauses, before);
    expect(routes.where((active) => active), hasLength(1));

    expect(player.loads, 1);
    expect(player.seeks, 0);
    expect(player.position, const Duration(seconds: 19));
  });
}

class _TrackPlayer implements AudioPlayer {
  final _state = StreamController<PlayerState>.broadcast(sync: true);
  final _index = StreamController<int?>.broadcast(sync: true);
  int plays = 0;
  int loads = 0;
  int seeks = 0;
  int pauses = 0;
  double currentVolume = 1;
  Duration playhead = Duration.zero;

  @override
  bool playing = false;
  @override
  int? currentIndex;
  @override
  ProcessingState processingState = ProcessingState.idle;
  @override
  List<AudioSource> audioSources = [];
  @override
  AudioSource? get audioSource => audioSources.firstOrNull;
  @override
  Duration get position => playhead;
  @override
  Stream<PlayerState> get playerStateStream => _state.stream;
  @override
  Stream<int?> get currentIndexStream => _index.stream;
  @override
  Stream<PlayerException> get errorStream => const Stream.empty();
  @override
  Stream<ProcessingState> get processingStateStream => const Stream.empty();

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    loads++;
    this.audioSources = audioSources;
    if (initialIndex == 1) {
      currentIndex = 0;
      _index.add(0);
      await Future<void>.delayed(Duration.zero);
    }
    currentIndex = initialIndex;
    playhead = initialPosition ?? Duration.zero;
    processingState = ProcessingState.ready;
    _index.add(currentIndex);
    return const Duration(minutes: 2);
  }

  @override
  Future<void> removeAudioSourceAt(int index) async {
    audioSources.removeAt(index);
    if (currentIndex! > index) {
      Timer(const Duration(milliseconds: 20), () {
        currentIndex = currentIndex! - 1;
        _index.add(currentIndex);
      });
    }
  }

  @override
  Future<void> setLoopMode(LoopMode mode) async {}

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {}

  @override
  Future<void> setVolume(double volume) async {
    currentVolume = volume;
  }

  @override
  Future<void> play() async {
    plays++;
    playing = true;
    _state.add(PlayerState(true, processingState));
  }

  @override
  Future<void> pause() async {
    pauses++;
    playing = false;
    _state.add(PlayerState(false, processingState));
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    seeks++;
    if (position != null) playhead = position;
    if (index != null) currentIndex = index;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
