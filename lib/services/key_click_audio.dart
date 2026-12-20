import 'dart:math' as math;
import 'dart:typed_data';

/// Синтез звука нажатия клавиши Ады (16-бит PCM моно, WAV).
///
/// Глубокий бархатный «тук» — как мягкий молоточек по тёплой деревянной
/// клавише. Один и тот же звук играет на клавиатуре чата и на PIN-клавиатуре
/// ([KeySound.tap]); плеер добавляет живой разброс высоты ±4%.
/// Генерируется на устройстве при первом нажатии: ассета в APK нет, вес
/// сборки не растёт, и звук наш собственный, а не чужой системный.
///
/// Слои:
///  * транзиент — 3 мс шума через мягкий ФНЧ (650 Гц): глухое «тк» без песка;
///  * деревянное тело — 118 и 176 Гц с быстрым тёплым спадом;
///  * сухой стук — 266 Гц совсем тихо, только для разборчивости на динамике;
///  * низкая обмотка — 74 Гц с плавным спадом (~70 мс): глубина после удара.
///
/// Мягкая tanh-сатурация скругляет пики, атака 5 мс без «чпока», хвост
/// плавно уходит в ноль за последние 14 мс.
double _softClip(double x, double limit) =>
    limit * (1 - math.exp(-x.abs() / limit)) * (x < 0 ? -1 : 1);

Uint8List renderKeyClickWav({
  int sampleRate = 44100,
  double seconds = 0.105,
  double gain = 0.95,
}) {
  final count = math.max(1, (seconds * sampleRate).round());
  final samples = Float64List(count);
  final rand = math.Random(0x4B455954);
  final attack = math.max(1, (0.005 * sampleRate).round());
  final f1 = 2 * math.pi * 118 / sampleRate;
  final f2 = 2 * math.pi * 176 / sampleRate;
  final f3 = 2 * math.pi * 266 / sampleRate;
  final f4 = 2 * math.pi * 74 / sampleRate;
  // Срез для шумового транзиента: one-pole низких частот — шум глухой,
  // без «песка» на верхних частотах.
  final aLow = 1 - math.exp(-2 * math.pi * 650 / sampleRate);
  double low = 0;
  for (var i = 0; i < count; i++) {
    final t = i / sampleRate;
    // Огибающие: транзиент ~3 мс, тело ~24 мс, верх ~8 мс,
    // глубокая обмотка ~70 мс.
    final transient = math.exp(-t / 0.0030);
    final body = math.exp(-t / 0.024);
    final top = math.exp(-t / 0.008);
    final wrap = math.exp(-t / 0.070);
    final white = rand.nextDouble() * 2 - 1;
    low += (white - low) * aLow;
    final tick = low * transient * 0.14;
    final tone = math.sin(f1 * i) * body * 0.50 +
        math.sin(f2 * i) * body * 0.24 +
        math.sin(f3 * i) * top * 0.045;
    final deep = math.sin(f4 * i) * wrap * 0.26;
    // Мягкая сатурация: плотнее звучит на телефонном динамике и не хрустит.
    var s = (tick + tone + deep) * 1.18;
    s = _softClip(s, 0.72);
    if (i < attack) {
      // Мягкий вход по половине косинуса: атака без щелчка.
      s *= 0.5 - 0.5 * math.cos(math.pi * i / attack);
    }
    samples[i] = s;
  }
  // Нормировка и мягкий спад последних 14 мс: без него WAV заканчивается
  // ступенькой и на телефоне слышен второй, уже железный щелчок.
  var peak = 0.0001;
  for (final s in samples) {
    final a = s.abs();
    if (a > peak) peak = a;
  }
  final fade = math.max(1, (0.014 * sampleRate).round());
  for (var i = 0; i < count; i++) {
    var s = samples[i] / peak * gain;
    final left = count - 1 - i;
    if (left < fade) s *= left / fade;
    samples[i] = s;
  }

  final data = ByteData(44 + count * 2);
  void ascii(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  final dataBytes = count * 2;
  ascii(0, 'RIFF');
  data.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, 1, Endian.little); // моно
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  data.setUint32(40, dataBytes, Endian.little);
  for (var i = 0; i < count; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    data.setInt16(44 + i * 2, v, Endian.little);
  }
  return data.buffer.asUint8List();
}
