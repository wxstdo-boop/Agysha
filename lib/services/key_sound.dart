import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:path_provider/path_provider.dart';

import 'dnd.dart';
import 'key_click_audio.dart';
import 'prefs.dart';

/// Звук нажатия клавиш Ады.
///
/// Свой «ток» вместо системного клика (см. [renderKeyClickWav]): громкий,
/// но короткий, узнаваемый и одинаковый на всех телефонах. Файл пишется в
/// кэш при первом нажатии и больше не пересобирается.
///
/// Пулу из нескольких проигрывателей с [PlayerMode.lowLatency] хватает
/// SoundPool-кэша Android: быстрый набор не «глотает» звуки и не тянет
/// загрузку файла на каждую букву. Проигрыватели берутся по кругу, поэтому
/// хвост одного клика не обрывает следующий.
///
/// Звук клавиш НЕ забирает аудиофокус ([AndroidAudioFocus.none]): музыка,
/// подкаст или видео продолжают играть, а клик просто звучит поверх них.
/// По умолчанию audioplayers просит AUDIOFOCUS_GAIN с типом music — именно
/// из-за этого музыка на телефоне замолкала при первом же нажатии.
class KeySound {
  KeySound._();

  /// Включён ли звук клавиш. По умолчанию ДА: владелец просил слышимый
  /// отклик клавиатуры; выключатель — в настройках Ады.
  static bool enabled = true;

  static const String _prefsKey = 'ada_key_sound';
  static const int _poolSize = 4;

  static bool _ready = false;
  static bool _warming = false;
  static String? _path;
  static int _turn = 0;
  static final List<AudioPlayer> _pool = <AudioPlayer>[];

  /// Громкость клика у плеера. Не 1.0: даже тихий по сэмплу клик на
  /// телефонном динамике с полной громкостью бил по ушам.
  static const double clickVolume = 0.55;

  /// Режим аудиофокуса клика. `none` — единственный, при котором Android
  /// не ставит чужую музыку/подкаст на паузу и не приглушает её.
  static const AndroidAudioFocus audioFocusForTesting = AndroidAudioFocus.none;

  static final AudioContext _context = AudioContext(
    android: AudioContextAndroid(
      // Ноль фокуса: чужая музыка не останавливается и не приглушается.
      audioFocus: audioFocusForTesting,
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.assistanceSonification,
      stayAwake: false,
      audioMode: AndroidAudioMode.normal,
    ),
    iOS: AudioContextIOS(
      // ambient уже смешивается с чужим звуком (плеер не встаёт) и уважает
      // переключатель «без звука». mixWithOthers тут нельзя: платформа
      // разрешает его только для playAndRecord/playback/multiRoute.
      category: AVAudioSessionCategory.ambient,
    ),
  );
  static final math.Random _rand = math.Random();

  /// Только для тестов: контекст, с которым играет клик.
  @visibleForTesting
  static AudioContext get audioContextForTesting => _context;

  /// Подтянуть настройку и прогреть пул до первого нажатия (клавиатура
  /// вызывает это при открытии) — тогда первый тап звучит без задержки.
  static Future<void> warmUp() async {
    if (kIsWeb) return;
    if (!enabled) await _readPref();
    if (!enabled) return;
    await _prepare();
  }

  /// Прочитать настройку из prefs (по умолчанию — включено).
  static Future<bool> readEnabled() async {
    await _readPref();
    return enabled;
  }

  static Future<void> _readPref() async {
    try {
      final v = globalPrefs.getBool(_prefsKey);
      if (v != null) enabled = v;
    } catch (_) {
      // prefs ещё не подняты — звук по умолчанию включён.
    }
  }

  static Future<void> _prepare() async {
    if (_ready || _warming) return;
    _warming = true;
    try {
      final dir = await getTemporaryDirectory();
      // Имя с версией: у старого семпла другой тембр, и без смены имени
      // телефон играл бы из кэша прежний гулкий и громкий клик.
      final file = File('${dir.path}/ada_key_click_v3.wav');
      final bytes = renderKeyClickWav();
      if (!file.existsSync() || file.lengthSync() != bytes.length) {
        await file.writeAsBytes(bytes, flush: true);
      }
      _path = file.path;
      for (var i = 0; i < _poolSize; i++) {
        final p = AudioPlayer();
        await p.setPlayerMode(PlayerMode.lowLatency);
        await p.setReleaseMode(ReleaseMode.stop);
        await p.setAudioContext(_context);
        // Прогрев: SoundPool загружает семпл в память и кэширует по пути.
        await p.setSourceDeviceFile(file.path);
        _pool.add(p);
      }
      _ready = true;
    } catch (_) {
      // Нет плагина (тесты), нет аудиоустройства — молча живём без звука.
      _pool.clear();
    } finally {
      _warming = false;
    }
  }

  /// Короткий «ток». Вызывается на каждое нажатие клавиши.
  static Future<void> tap() async {
    if (kIsWeb || !enabled) return;
    // «Не беспокоить» гасит именно звук клавиш: вибрацию оставляем, она
    // не мешает окружающим. Проверка с коротким кэшем, чтобы не дёргать
    // платформенный канал на каждую букву.
    if (await Dnd.isEnabled) return;
    if (!_ready) {
      await _prepare();
      if (!_ready || _path == null) return;
    }
    final players = _pool;
    if (players.isEmpty) return;
    final p = players[_turn++ % players.length];
    try {
      // Небольшой разброс высоты (±4%): подряд идущие буквы звучат живыми,
      // а не одной зацикленной пулей.
      await p.setPlaybackRate(0.96 + _rand.nextDouble() * 0.08);
      await p.stop();
      await p.play(DeviceFileSource(_path!), volume: clickVolume);
    } catch (_) {
      // Устройство занято другим звуком — пропускаем один клик.
    }
  }

  /// Смена настройки из экрана настроек.
  static Future<void> setEnabled(bool value) async {
    enabled = value;
    try {
      await globalPrefs.setBool(_prefsKey, value);
    } catch (_) {
      // Без prefs настройка живёт до перезапуска.
    }
    if (value) unawaited(_prepare());
  }
}
