import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/motion_prefs.dart';
import 'notification_service.dart';
import 'ada_voice_service.dart';

/// Режим очереди «своей музыки» профиля.
///
///  * [QueueMode.repeat] — текущий трек крутится по кругу (дефолт);
///  * [QueueMode.order] — по завершении идёт следующий трек подборки по
///    порядку (конец списка зацикливается на начало);
///  * [QueueMode.shuffle] — следующий выбирается случайно.
enum QueueMode { repeat, order, shuffle }

/// Проигрыватель «своей музыки» профиля — ОДИН на приложение.
///
/// Работает поверх `just_audio` + `just_audio_background`: уход с экрана
/// профиля трек не обрывает, а в шторке висит медиауведомление с названием,
/// паузой и переключением треков. Сворачивание и погасший экран игру не
/// прерывают — трек продолжает звучать в фоне, как в обычном плеере.
/// Останавливает музыку только удаление трека и полное закрытие приложения
/// (`AppLifecycleState.detached`, см. `didChangeAppLifecycleState`), чтобы
/// ни звук, ни медиауведомление не оставались после выхода. Действия из
/// уведомления меняют состояние самого плеера, а сервис лишь зеркалит его в
/// [playing]/[path] — поэтому шторка и экран профиля всегда показывают одно
/// и то же.
///
/// Старт и пауза — с плавным нарастанием/затуханием громкости: трек
/// «вплывает», а не бьёт по ушам с первого такта, и так же мягко уходит.
class MusicService extends ChangeNotifier {
  MusicService._({
    AudioPlayer? player,
    Stream<AudioInterruptionEvent>? focusEventsForTesting,
    Stream<void>? noisyEventsForTesting,
  }) {
    final android = !kIsWeb && Platform.isAndroid;
    _player =
        player ??
        AudioPlayer(
          // Android interruptions and track fades must not independently write
          // volume or play/pause. The player still requests audio focus normally.
          handleInterruptions: !android,
          audioPipeline: AudioPipeline(androidAudioEffects: [_loudness]),
        );
    _player.playerStateStream.listen((state) {
      // «Повтор одного» теперь держит сам плеер (LoopMode.one): раньше в
      // этом режиме loop был выключен, а трек заводился вручную по событию
      // `completed` — событие приходило не всегда, и вместо повтора играл
      // следующий трек подборки, хотя на кнопке горел «повтор одного».
      final playing =
          state.playing && state.processingState != ProcessingState.completed;
      // Пока источник только загружается, плеер успевает прислать
      // `playing: false` (loading/idle) — это НЕ пауза. Если принять его за
      // паузу, оптимистично показанный «пауза»-значок откатывается, человек
      // жмёт второй раз и только тогда слышит трек. Ждём завершения `play()`
      // (фейд-ин), а не первого `playing: true`: иначе повторный тап в окне
      // запуска снова превращался бы в паузу.
      if (_starting && !playing) return;
      if (playing != _playing) {
        _playing = playing;
        notifyListeners();
      }
      // Возобновили из шторки после нашей паузы — уровень остался в нуле,
      // поэтому возвращаем громкость фейдом, иначе трек играл бы молча.
      // Во время `_starting` фейд-ин уже ведёт `play()`: второй `_ramp`
      // отменял его таймер, и `play()` навсегда ждал незавершённый фьючерс —
      // после этого пауза не срабатывала вовсе.
      if (playing && !_starting && !_adaAudio.value && _level <= 0.01) {
        unawaited(_ramp(0, 1, over: _fadeIn));
      }
    });
    _player.currentIndexStream.listen((index) {
      // Deleting an earlier item renumbers the playing source. Never
      // resolve a fresh index against a stale copy of the playlist.
      if (_editingQueue || index == null || index != _player.currentIndex) {
        return;
      }
      final sources = _player.audioSources;
      if (index < 0 || index >= sources.length) return;
      final next = _sourcePath(sources[index]);
      if (next == null) return;
      if (next != _path) {
        _path = next;
        notifyListeners();
      }
    });
    _player.errorStream.listen((_) {
      _playGen++;
      _focusResume = null;
      _starting = false;
      _playing = false;
      notifyListeners();
    });
    // Плеер гасили не мы: в шторке нажали «стоп», система смахнула
    // уведомление или сервис прибил Android. Плеер уходит в idle, а
    // «своя музыка» должна отпустить трек — иначе экран профиля ещё
    // показывал бы играющий трек, которого уже нет.
    _player.processingStateStream.listen((state) {
      // `idle` бывает и в момент, когда мы сами только заводим источник
      // (плеер ещё не поднялся) — тогда трек уже выбран и его не трогаем.
      if (state != ProcessingState.idle ||
          _path == null ||
          _playing ||
          _starting) {
        return;
      }
      _focusResume = null;
      _path = null;
      _playlist = const [];
      _sourceSig = '';
      _pendingQueueRefresh = false;
      notifyListeners();
    });
    if (focusEventsForTesting != null && noisyEventsForTesting != null) {
      focusEventsForTesting.listen(_onAudioInterruption);
      noisyEventsForTesting.listen((_) => _interruptPlayback(resume: false));
    } else if (android) {
      unawaited(_bindAndroidFocus());
    }
    _adaAudio.addListener(_onAdaAudio);
    unawaited(_applyLoudnessBoost());
  }

  static final MusicService _instance = MusicService._();
  factory MusicService() => _instance;

  @visibleForTesting
  factory MusicService.withPlaybackForTesting({
    required AudioPlayer player,
    required Stream<AudioInterruptionEvent> focusEvents,
    required Stream<void> noisyEvents,
  }) => MusicService._(
    player: player,
    focusEventsForTesting: focusEvents,
    noisyEventsForTesting: noisyEvents,
  );

  /// Длительность фейда громкости при старте.
  static const Duration _fadeIn = Duration(milliseconds: 700);

  /// Затухание короче: пауза не должна «висеть» под пальцем.
  static const Duration _fadeOut = Duration(milliseconds: 420);

  /// Прибавка к сигналу, дБ: заметно плотнее на слух, но без клиппинга
  /// на большинстве треков.
  static const double _boostGainDb = 6.0;

  /// Подъём громкости на Android: `LoudnessEnhancer` даёт плотный звук даже
  /// на тихом материале, не трогая системную громкость.
  final AndroidLoudnessEnhancer _loudness = AndroidLoudnessEnhancer();

  late final AudioPlayer _player;
  bool _systemDucked = false;
  ({String path, int generation, Future<void> pause})? _focusResume;

  bool _playing = false;

  /// Идёт запуск/возобновление: источник ещё грузится, и промежуточный
  /// `playing: false` от плеера нельзя показывать как паузу.
  bool _starting = false;

  /// Поколение запуска: пауза/стоп во время загрузки источника отменяют
  /// запоздавший `play()`, иначе трек зазвучал бы уже после нажатия «пауза».
  int _playGen = 0;

  String? _path;

  /// Режим очереди: как вести себя после завершения текущего трека.
  QueueMode _mode = QueueMode.repeat;

  /// Очередь путей (порядок подборки). Пуста — играет только текущий трек.
  List<String> _queue = const [];

  /// Подписи треков для медиауведомления (путь → название).
  Map<String, String> _titles = const {};

  /// Пути, реально загруженные в плеер сейчас (совпадают с индексами).
  List<String> _playlist = const [];

  /// Отпечаток загруженных источников (пути + подписи). Меняется — значит
  /// теги в плеере устарели, и уведомление нужно пересобрать.
  String _sourceSig = '';

  /// Идёт пересборка очереди ради новых подписей.
  bool _reloading = false;
  bool _editingQueue = false;

  /// Очередь изменилась, пока музыка играла: пересобирать источник на ходу
  /// нельзя (слышимая дырка), поэтому работа ждёт паузы или остановки.
  bool _pendingQueueRefresh = false;

  Timer? _fadeTimer;

  /// Ожидание текущего фейда. Новый фейд обязан завершить старое `false`,
  /// иначе `await _ramp(...)` в `play()` навсегда остаётся висеть и
  /// `_starting` не сбрасывается — пауза после этого не работает.
  Completer<bool>? _fadeDone;

  /// Поколение фейдов: старый таймер, увидев чужое поколение, тихо выходит,
  /// иначе два фейда дрались бы за громкость.
  int _rampGen = 0;

  /// Текущий уровень (0…1). Держим сами: `player.volume` может отставать на
  /// кадр, и пауза начинала бы фейд не с фактического уровня.
  double _level = 1;
  late final _focusMix = MusicFocusMix(
    onGainChanged: () =>
        unawaited(_writeMusicVolume().catchError((Object _) {})),
  );

  // Only mix our own player; ringtone/alarm and system stream volume are
  // untouched. Compose this with track fades so neither state cancels the other.
  Future<void> _writeMusicVolume() => _player.setVolume(_focusMix.mix(_level));

  void _syncMusicDuck() {
    _focusMix.setDucked(_systemDucked);
  }

  Future<void> _bindAndroidFocus() async {
    try {
      final audio = await AudioSession.instance;
      audio.interruptionEventStream.listen(_onAudioInterruption);
      audio.becomingNoisyEventStream.listen(
        (_) => _interruptPlayback(resume: false),
      );
    } catch (_) {
      // The audio engine still owns activation on devices without the bridge.
    }
  }

  final _adaAudio = AdaVoiceService.instance.callAudioEngaged;
  bool _focusLost = false;
  bool _callFading = false;

  @override
  void dispose() {
    _adaAudio.removeListener(_onAdaAudio);
    super.dispose();
  }

  void _onAdaAudio() {
    if (_adaAudio.value) {
      if (_playing || _starting) {
        AdaVoiceService.instance.waitForMusicPause(_pauseForAda());
      }
    } else if (_callFading) {
      _callFading = false;
      if (_playing || _starting) {
        unawaited(_ramp(_level, 1, over: _fadeIn, audioTransition: true));
      }
    } else if (!_focusLost) {
      unawaited(_resumeAfterFocus());
    }
  }

  Future<void> _pauseForAda() async {
    final generation = _playGen;
    _callFading = true;
    final faded = await _ramp(
      _level,
      0,
      over: const Duration(milliseconds: 580),
      audioTransition: true,
    );
    if (generation != _playGen || !_callFading) return;
    _callFading = false;
    if (faded && _adaAudio.value) {
      _interruptPlayback(resume: true);
      await _focusResume?.pause;
    }
  }

  void _onAudioInterruption(AudioInterruptionEvent event) {
    if (!event.begin) _focusLost = false;
    if (event.begin && event.type == AudioInterruptionType.pause) {
      _focusLost = true;
    }
    switch (event.type) {
      case AudioInterruptionType.duck:
        // Never call setVolume independently from the track mixer;
        // track fades and OS ducking share a single volume control.
        _systemDucked = event.begin;
        _syncMusicDuck();
        // On Android both kinds of end event are AUDIOFOCUS_GAIN. A
        // transient pause may have changed into a duck before focus returned.
        if (!event.begin) unawaited(_resumeAfterFocus());
      case AudioInterruptionType.pause:
        if (event.begin) {
          _systemDucked = false;
          _syncMusicDuck();
          _interruptPlayback(resume: true);
        } else {
          unawaited(_resumeAfterFocus());
        }
      case AudioInterruptionType.unknown:
        if (event.begin) _interruptPlayback(resume: false);
    }
  }

  void _interruptPlayback({required bool resume}) {
    _callFading = false;
    if (!resume) {
      _focusResume = null;
      _systemDucked = false;
      _syncMusicDuck();
    }
    final path = _path;
    if (path == null || (!_playing && !_starting)) return;

    _cancelMusicFade();
    _starting = false;
    _playing = false;
    final generation = ++_playGen;
    final pause = _player.pause().catchError((Object _) {});
    _focusResume = resume
        ? (path: path, generation: generation, pause: pause)
        : null;
    notifyListeners();
  }

  Future<void> _resumeAfterFocus() async {
    if (_adaAudio.value || _focusLost) return;
    final interrupted = _focusResume;
    if (interrupted == null) return;
    await interrupted.pause;
    await AdaVoiceService.instance.callRouteReady;
    if (_focusResume != interrupted || _adaAudio.value || _focusLost) return;
    _focusResume = null;
    if (_path != interrupted.path ||
        interrupted.generation != _playGen ||
        _player.audioSource == null ||
        _player.processingState == ProcessingState.completed) {
      return;
    }
    _starting = true;
    final generation = ++_playGen;
    try {
      _level = 0;
      await _writeMusicVolume();
      if (generation != _playGen) return;
      unawaited(_player.play().catchError((Object _) {}));
      await _ramp(_level, 1, over: _fadeIn, audioTransition: true);
    } catch (_) {
      // A platform volume/playback error must not strand the resume ticket.
    } finally {
      if (generation == _playGen) {
        _starting = false;
        final playing = _player.playing;
        if (_playing != playing) {
          _playing = playing;
          notifyListeners();
        }
      }
    }
  }

  /// Играет ли музыка прямо сейчас.
  bool get playing => _playing;

  /// Путь к играющему треку (совпадает с `ProfileService.musicPath`).
  String? get path => _path;

  /// Активный режим очереди.
  QueueMode get mode => _mode;

  /// Включить подъём громкости там, где он есть (Android).
  Future<void> _applyLoudnessBoost() async {
    if (!Platform.isAndroid) return;
    try {
      await _loudness.setEnabled(true);
      await _loudness.setTargetGain(_boostGainDb);
    } catch (_) {
      // Прошивка без эффекта громкости — музыка играет штатно.
    }
  }

  /// Установить очередь (порядок подборки) и подписи для уведомления.
  void setQueue(List<String> paths, {Map<String, String>? titles}) {
    final nextPaths = List<String>.unmodifiable(paths);
    final nextTitles = titles == null
        ? _titles
        : Map<String, String>.unmodifiable(titles);
    final changed =
        !listEquals(nextPaths, _queue) || !mapEquals(nextTitles, _titles);
    _queue = nextPaths;
    _titles = nextTitles;
    // Название и обложка в шторке живут в тегах загруженного источника:
    // пока очередь не пересобрана, уведомление показывает старое имя или
    // имя файла. Пересобираем только когда подборка правда изменилась —
    // иначе каждая перестройка профиля дёргала бы плеер.
    if (!changed || _playlist.isEmpty || _editingQueue) return;
    _syncQueue(nextPaths, nextTitles);
  }

  void _syncQueue(List<String> nextPaths, Map<String, String> nextTitles) {
    // Изменился только набор треков (удалили один) — правим плейлист на
    // месте. Полная пересборка источника на время роняет плеер в idle:
    // музыка обрывалась, даже если удаляли трек, который не играет.
    if (_canMutateQueue(nextPaths, nextTitles)) {
      unawaited(_applyQueueDiff(nextPaths, nextTitles));
      return;
    }
    // Пересборка источника на ходу даёт слышимую дырку (ExoPlayer
    // пересоздаёт очередь) — именно это читалось как «при поиске трека
    // играющий заедает». Пока музыка звучит, откладываем: очередь
    // обновится в паузе, в конце трека или при следующем запуске.
    if (_playing || _focusResume != null) {
      _pendingQueueRefresh = true;
      return;
    }
    unawaited(_refreshQueueTags());
  }

  /// Можно ли обойтись удалением/вставкой элементов вместо пересборки
  /// источника: играющий трек остался, а подписи у него не менялись.
  bool _canMutateQueue(List<String> paths, Map<String, String> titles) {
    final current = _path;
    if (current == null || !paths.contains(current)) return false;
    final children = _player.audioSources;
    if (children.isEmpty) return false;
    for (final child in children) {
      final tag = child is IndexedAudioSource ? child.tag : null;
      if (tag is! MediaItem) return false;
      final p = tag.id;
      if (!paths.contains(p)) continue; // его сейчас уберём
      if ((titles[p] ?? _bareName(p)) != tag.title) {
        return false; // переименовали — пересборка
      }
    }
    return true;
  }

  /// Путь трека из тега источника (`MediaItem` от just_audio_background).
  static String? _sourcePath(AudioSource source) {
    final tag = source is IndexedAudioSource ? source.tag : null;
    return tag is MediaItem ? tag.id : null;
  }

  /// Точечная правка играющего плейлиста: убрать исчезнувшие треки и
  /// вставить новые, не трогая текущий. Звук при этом не прерывается.
  Future<void> _applyQueueDiff(
    List<String> nextPaths,
    Map<String, String> nextTitles,
  ) async {
    final children = _player.audioSources;
    if (children.isEmpty) return;
    _editingQueue = true;
    final previousIndex = _player.currentIndex;
    final generation = _playGen;
    try {
      // С конца, иначе индексы съезжают под руками.
      for (var i = children.length - 1; i >= 0; i--) {
        final p = _sourcePath(children[i]);
        if (p != null && !nextPaths.contains(p)) {
          if (generation != _playGen) return;
          await _player.removeAudioSourceAt(i);
        }
      }
      // Новые треки в ЖИВОЙ плейлист не вставляем, пока музыка играет:
      // ExoPlayer на вставке пересобирает очередь и на мгновение замолкает —
      // это и читалось как «при поиске трека играющий заедает». Удаления
      // выше уже применены (звук они не трогают), а новый трек встанет в
      // очередь на следующем запуске или после паузы.
      if (generation != _playGen) return;
      final actual = _player.audioSources
          .map(_sourcePath)
          .whereType<String>()
          .toList();
      _playlist = List.unmodifiable(actual);
      _sourceSig = _signature(actual);
      _pendingQueueRefresh = !listEquals(actual, nextPaths);
      if (!_pendingQueueRefresh || _playing || _focusResume != null) return;
      final art = await notificationArtUri();
      if (generation != _playGen || _playing || _focusResume != null) return;
      final present = <String>{
        for (final child in _player.audioSources) ?_sourcePath(child),
      };
      for (var i = 0; i < nextPaths.length; i++) {
        final p = nextPaths[i];
        if (present.contains(p)) continue;
        if (generation != _playGen) return;
        await _player.insertAudioSource(
          i,
          AudioSource.file(
            p,
            tag: MediaItem(
              id: p,
              title: nextTitles[p] ?? _bareName(p),
              artUri: art,
            ),
          ),
        );
        present.add(p);
      }
      _playlist = List.unmodifiable(
        _player.audioSources.map(_sourcePath).whereType<String>(),
      );
      _sourceSig = _signature(_playlist);
      _pendingQueueRefresh = !listEquals(_playlist, nextPaths);
    } catch (_) {
      _sourceSig = '';
      _pendingQueueRefresh = true;
    } finally {
      _editingQueue = false;
      if (_playlist.isNotEmpty && generation == _playGen) {
        final index = _player.currentIndex;
        // The native index update can arrive *after* removeAudioSourceAt.
        // An unchanged number may already map to the next song.
        if (index != null &&
            index != previousIndex &&
            index >= 0 &&
            index < _playlist.length &&
            _path != _playlist[index]) {
          _path = _playlist[index];
          notifyListeners();
        }
        if (!identical(nextPaths, _queue)) _syncQueue(_queue, _titles);
      }
    }
  }

  /// Обновить теги играющей очереди, не теряя позицию и громкость.
  Future<void> _refreshQueueTags() async {
    if (_reloading) return;
    // На ходу источник не пересобираем: пока звук идёт, работа ждёт.
    if (_playing || _focusResume != null) {
      _pendingQueueRefresh = true;
      return;
    }
    final current = _path;
    if (current == null || _playlist.isEmpty) return;
    final paths = _queue.contains(current) ? _queue : <String>[current];
    if (_signature(paths) == _sourceSig) return;
    _reloading = true;
    try {
      final position = _player.position;
      await _ensureSource(current);
      if (position > Duration.zero) await _player.seek(position);
      if (_playing) unawaited(_player.play());
    } catch (_) {
      // Очередь обновится на следующем запуске трека.
    } finally {
      _reloading = false;
    }
  }

  /// Отпечаток «путь + подпись»: по нему видно, нужно ли пересобирать
  /// источник ради новых названий.
  String _signature(List<String> paths) =>
      paths.map((p) => '$p\u0001${_titles[p] ?? ''}').join('\u0002');

  /// Файла трека нет на диске (или он пустой). Нужен вызывающему, чтобы
  /// отличить «файл пропал» от «тап отменил воспроизведение»: [toggle] и
  /// [play] возвращают `false` в обоих случаях.
  bool isMissing(String path) {
    final file = File(path);
    return !file.existsSync() || file.lengthSync() == 0;
  }

  /// Запустить (или продолжить) трек по пути. Возвращает `false`, если файла
  /// нет или воспроизведение не удалось — вызывающий показывает ошибку.
  Future<bool> play(String path) async {
    if (isMissing(path)) return false;
    _focusResume = null;
    final gen = ++_playGen;
    // Состояние и иконка меняются СРАЗУ, фейд идёт следом — тап по «плей»
    // отзывается мгновенно, а не через полсекунды.
    _playing = true;
    _starting = true;
    _path = path;
    notifyListeners();
    // Без разрешения на уведомления (Android 13+) система молча не
    // показывает уведомление foreground-сервиса — то есть трек играет, а
    // шторка пустая. Спрашиваем, но НЕ ждём ответа: раньше старт трека
    // висел, пока человек не закроет системный диалог, и «всё появлялось
    // не сразу».
    if (Platform.isAndroid) {
      unawaited(
        NotificationService().ensureNotificationPermission().catchError((
          Object _,
        ) {
          return false;
        }),
      );
    }
    try {
      await _ensureSource(path);
      if (gen != _playGen || !_playing) return false;
      // Режим очереди применяем ПЕРЕД стартом: если он менялся, пока
      // источник ещё не был загружен, `_applyLoopMode` тогда молчал, и
      // плеер оставался в чужом режиме — на кнопке «повтор одного», а
      // играло очередями.
      await _applyLoopMode();
      if (gen != _playGen || !_playing) return false;
      _level = 0;
      await _writeMusicVolume();
      if (gen != _playGen || !_playing) return false;
      unawaited(_player.play());
      await _ramp(0, 1, over: _fadeIn);
      return gen == _playGen && _playing;
    } catch (_) {
      if (gen == _playGen) {
        _playing = false;
        notifyListeners();
      }
      return false;
    } finally {
      if (gen == _playGen) _starting = false;
    }
  }

  /// Переключить воспроизведение для трека по пути.
  Future<bool> toggle(String path) async {
    // Тап во время запуска — это осознанная «пауза»: отменяем запоздавший
    // play и гасим звук. Иначе первый тап после старта пропадал вхолостую и
    // человеку приходилось жать ещё раз.
    if (_starting && _path == path) {
      await pause();
      return true;
    }
    if (_playing && _path == path) {
      await pause();
      return true;
    }
    // Тот же трек, но на паузе — продолжаем с места, без перезагрузки.
    if (!_playing && _path == path && _player.audioSource != null) {
      _focusResume = null;
      final gen = ++_playGen;
      _playing = true;
      _starting = true;
      notifyListeners();
      try {
        _level = 0;
        await _writeMusicVolume();
        if (gen != _playGen || !_playing) return false;
        unawaited(_player.play());
        await _ramp(0, 1, over: _fadeIn);
        return gen == _playGen && _playing;
      } catch (_) {
        if (gen == _playGen) {
          _playing = false;
          notifyListeners();
        }
        return false;
      } finally {
        if (gen == _playGen) _starting = false;
      }
    }
    return play(path);
  }

  /// Пауза без потери позиции: громкость мягко уходит в ноль, и только потом
  /// плеер встаёт на паузу. Повторный [toggle] продолжит с того же места.
  Future<void> pause() async {
    _callFading = false;
    _focusResume = null;
    // Отменяем запоздавший запуск: если источник ещё грузился, `play()`
    // увидит чужое поколение и не начнёт трек после паузы.
    _playGen++;
    _starting = false;
    _playing = false;
    notifyListeners();
    final faded = await _ramp(_level, 0, over: _fadeOut);
    // За время фейда могли снова нажать «плей» — тогда паузу не делаем.
    if (!faded || _playing) return;
    try {
      await _player.pause();
    } catch (_) {}
    // Пока играло, очередь могла поменяться — теперь её можно спокойно
    // пересобрать: пауза не «дёрнется», а следующее включение возьмёт
    // актуальный состав и названия.
    if (_pendingQueueRefresh) {
      _pendingQueueRefresh = false;
      unawaited(_refreshQueueTags());
    }
  }

  /// Полная остановка: удалили трек, вышли из приложения или нажали «стоп»
  /// в шторке.
  ///
  /// `player.stop()` не просто ставит звук на паузу — он выводит
  /// foreground-сервис из работы, и система убирает медиауведомление.
  /// Пауза уведомление НАРОЧНО оставляет (из шторки можно вернуться к
  /// треку), а остановка должна стереть его вместе с плеером: иначе в
  /// шторке висит трек, которого уже нет ни в подборке, ни на диске.
  ///
  /// [fade] = false — остановка «наверняка»: ни фейд, ни повторный «плей»
  /// её не отменяют. Так гасим музыку при удалении трека и при выходе:
  /// раньше затухание мог перебить тап по «плей» или гибель процесса, и
  /// уведомление оставалось висеть уже без трека.
  Future<void> stop({bool fade = true}) async {
    _callFading = false;
    _focusResume = null;
    _playGen++;
    _starting = false;
    _playing = false;
    _path = null;
    // Очередь отпускаем сразу: после остановки индекс в уведомлении не
    // должен показывать «3 из 12» по старой подборке.
    _playlist = const [];
    _sourceSig = '';
    _pendingQueueRefresh = false;
    notifyListeners();
    if (fade) {
      final faded = await _ramp(_level, 0, over: _fadeOut);
      if (!faded || _playing) return;
    }
    _level = 1;
    try {
      await _player.stop();
      await _writeMusicVolume();
    } catch (_) {}
    if (_pendingQueueRefresh) {
      _pendingQueueRefresh = false;
      unawaited(_refreshQueueTags());
    }
  }

  /// Сменить режим очереди. Тот же режим не переключаем: повторный тап
  /// заново тасовал бы «случайную» очередь.
  void setQueueMode(QueueMode m) {
    if (m == _mode) return;
    _mode = m;
    unawaited(_applyLoopMode());
    notifyListeners();
  }

  /// Режим, следующий по кругу при повторном тапе по кнопке:
  /// повтор → по порядку → вперемешку → повтор.
  Future<void> cycleQueueMode() async {
    final next = switch (_mode) {
      QueueMode.repeat => QueueMode.order,
      QueueMode.order => QueueMode.shuffle,
      QueueMode.shuffle => QueueMode.repeat,
    };
    setQueueMode(next);
    await _applyLoopMode();
  }

  /// Соседний трек в очереди.
  ///
  /// Считаем сами, а не берём `player.nextIndex`: под `LoopMode.one` он
  /// возвращает ТОТ ЖЕ индекс, и кнопка «дальше» в шторке просто начинала
  /// трек заново. При перемешивании идём по уже готовому порядку плеера.
  int _step(int offset) {
    final len = _playlist.length;
    if (len == 0) return 0;
    final current = _player.currentIndex ?? _playlist.indexOf(_path ?? '');
    if (current < 0) return 0;
    if (_player.shuffleModeEnabled) {
      final order = _player.effectiveIndices;
      final pos = order.indexOf(current);
      if (pos < 0 || order.isEmpty) return current;
      return order[(pos + offset) % order.length];
    }
    return (current + offset) % len;
  }

  /// Следующий трек — кнопка «дальше» в шторке и в профиле.
  Future<void> next() async {
    if (_playlist.isEmpty) return;
    await _jumpTo(_step(1));
  }

  /// Предыдущий трек — для кнопки «назад» в медиауведомлении.
  Future<void> previous() async {
    if (_playlist.isEmpty) return;
    // Как в обычных плеерах: из середины трека «назад» сначала возвращает
    // его начало, и только повторное нажатие уходит на предыдущий.
    if (_player.position > const Duration(seconds: 3)) {
      await _jumpTo(_player.currentIndex ?? _step(-1));
      return;
    }
    await _jumpTo(_step(-1));
  }

  /// Перейти к треку [index] с начала, не теряя фейда громкости.
  Future<void> _jumpTo(int index) async {
    _focusResume = null;
    try {
      await _player.seek(Duration.zero, index: index);
      _level = 0;
      await _writeMusicVolume();
      unawaited(_player.play());
      await _ramp(0, 1, over: _fadeIn);
    } catch (_) {
      // Трек мог исчезнуть с диска — плеер сам сообщит об ошибке.
    }
  }

  /// Загрузить в плеер очередь так, чтобы она начиналась с [current].
  /// Если очередь уже загружена и содержит трек — не перезагружаем источник,
  /// иначе система «дёргала» бы уведомление на каждый тап.
  Future<void> _ensureSource(String current) async {
    final paths = _queue.contains(current) ? _queue : <String>[current];
    final sig = _signature(paths);
    if (sig == _sourceSig && _player.audioSource != null) {
      await _applyLoopMode();
      final index = _playlist.indexOf(current);
      if (_player.currentIndex != index ||
          _player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero, index: index);
      }
      return;
    }
    // Обложку готовим один раз и кладём файлом: в медиауведомлении тогда
    // фирменная Агюша вместо серой заглушки Android.
    final art = await notificationArtUri();
    final sources = <AudioSource>[
      for (final p in paths)
        AudioSource.file(
          p,
          tag: MediaItem(
            id: p,
            // Очередь может ещё не знать подпись (трек добавлен только что):
            // тогда в уведомлении остаётся имя файла, а не пустая строка.
            title: _titles[p] ?? _bareName(p),
            artUri: art,
          ),
        ),
    ];
    _playlist = List<String>.unmodifiable(paths);
    _sourceSig = sig;
    await _applyLoopMode();
    await _player.setAudioSources(
      sources,
      initialIndex: paths.indexOf(current).clamp(0, paths.length - 1),
      initialPosition: Duration.zero,
    );
  }

  /// Обложка для медиауведомления: `assets/music_velvet.webp` (1024×1024,
  /// матовая иконка приложения — в шторке она не мылится), выложенная во
  /// внутреннюю папку приложения. `just_audio_background` умеет принимать
  /// и `file://`, и `content://`, но не `asset://`, поэтому ассет копируем.
  static Uri? _artUri;

  @visibleForTesting
  static Future<Uri?> notificationArtUri() async {
    final cached = _artUri;
    if (cached != null) return cached;
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/notification_art_v13.webp');
      if (!await file.exists() || await file.length() == 0) {
        final data = await rootBundle.load('assets/music_velvet.webp');
        await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      }
      _artUri = Uri.file(file.path);
    } catch (_) {
      // Не вышло — уведомление покажет иконку приложения, музыка играет.
    }
    return _artUri;
  }

  static String _bareName(String path) {
    final slash = path.lastIndexOf('/');
    final name = slash >= 0 ? path.substring(slash + 1) : path;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  /// Подобрать зацикливание/перемешивание под текущую очередь.
  ///
  /// «Повтор одного» — настоящий `LoopMode.one`: плеер крутит трек сам,
  /// без нашего ручного перезапуска. Кнопка «дальше» в уведомлении при
  /// этом живая, потому что переключение треков идёт по индексу
  /// ([next]), а не через `seekToNext()`.
  Future<void> _applyLoopMode() async {
    try {
      switch (_mode) {
        case QueueMode.repeat:
          await _player.setShuffleModeEnabled(false);
          await _player.setLoopMode(LoopMode.one);
        case QueueMode.order:
          await _player.setShuffleModeEnabled(false);
          await _player.setLoopMode(LoopMode.all);
        case QueueMode.shuffle:
          await _player.setShuffleModeEnabled(true);
          await _player.setLoopMode(LoopMode.all);
      }
    } catch (_) {
      // Источник мог быть ещё не загружен — режим применится при загрузке.
    }
  }

  /// Плавно ведёт громкость [from] → [to] и сообщает, доиграл ли фейд до
  /// конца: `false` значит, что его перебил более новый фейд (например,
  /// человек снова нажал «плей», пока шло затухание). Решение «ставить ли
  /// паузу / глушить плеер» принимается ТОЛЬКО по этому ответу — раньше
  /// вызывающий сверял поколение, снятое ДО вызова, и после любого фейда
  /// оно гарантированно отличалось, из-за чего пауза не доходила до плеера:
  /// звук гас, а трек продолжал играть, и уведомление оставалось «играющим».
  void _cancelMusicFade() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    final previous = _fadeDone;
    if (previous != null && !previous.isCompleted) previous.complete(false);
    _fadeDone = null;
    _rampGen++;
  }

  Future<bool> _ramp(
    double from,
    double to, {
    required Duration over,
    bool audioTransition = false,
  }) async {
    // A cancelled fade must finish its Future, including on focus loss.
    _cancelMusicFade();
    final gen = _rampGen;
    final start = from.clamp(0.0, 1.0);
    final target = to.clamp(0.0, 1.0);
    if ((!audioTransition && MotionPrefs.shouldReduceMotion) ||
        over.inMilliseconds <= 0) {
      _level = target;
      try {
        await _writeMusicVolume();
      } catch (_) {}
      return true;
    }
    final steps = (over.inMilliseconds / 16).round().clamp(1, 60);
    final stepMs = (over.inMilliseconds / steps).round().clamp(1, 1000);
    var i = 0;
    final done = Completer<bool>();
    _fadeDone = done;
    _fadeTimer = Timer.periodic(Duration(milliseconds: stepMs), (t) async {
      if (gen != _rampGen) {
        t.cancel();
        if (!done.isCompleted) done.complete(false);
        if (identical(_fadeDone, done)) _fadeDone = null;
        return;
      }
      i++;
      final progress = (i / steps).clamp(0.0, 1.0);
      final v =
          start + (target - start) * progress * progress * (3 - 2 * progress);
      _level = v;
      try {
        await _writeMusicVolume();
      } catch (_) {}
      // Пока шёл `await`, мог начаться новый фейд. Не перетираем его
      // целевой уровень и не сообщаем «доиграл».
      if (gen != _rampGen) {
        t.cancel();
        if (!done.isCompleted) done.complete(false);
        if (identical(_fadeDone, done)) _fadeDone = null;
        return;
      }
      if (i >= steps) {
        t.cancel();
        _level = target;
        if (!done.isCompleted) done.complete(true);
        if (identical(_fadeDone, done)) _fadeDone = null;
      }
    });
    return done.future;
  }
}

/// Independent gain for Android audio focus changes. It never
/// pauses playback, changes the track, or resets the user's fade position.
@visibleForTesting
class MusicFocusMix {
  MusicFocusMix({required this.onGainChanged});

  final VoidCallback onGainChanged;
  static const _duckedGain = 0.18;
  static const _steps = 8;
  static const _step = Duration(milliseconds: 24);
  double _gain = 1;
  bool _ducked = false;
  Timer? _timer;

  double mix(double trackGain) => trackGain * _gain;

  void setDucked(bool ducked, {bool immediate = false}) {
    if (ducked == _ducked) return;
    _ducked = ducked;
    _timer?.cancel();
    _timer = null;
    final target = ducked ? _duckedGain : 1.0;
    if (immediate || MotionPrefs.shouldReduceMotion) {
      _gain = target;
      onGainChanged();
      return;
    }
    final start = _gain;
    _timer = Timer.periodic(_step, (timer) {
      final t = timer.tick / _steps;
      final curve = t * t * (3 - 2 * t);
      _gain = start + (target - start) * curve;
      if (timer.tick == _steps) {
        timer.cancel();
        _timer = null;
        _gain = target;
      }
      onGainChanged();
    });
  }
}
