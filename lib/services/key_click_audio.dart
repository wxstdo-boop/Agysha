import 'dart:math' as math;
import 'dart:typed_data';

/// Синтез звука нажатия клавиши Ады (16-бит PCM моно, WAV).
///
/// Глубокий мягкий «тук» — как палец по тёплой деревянной клавише, с
/// бархатной обёрткой и без резкого писка. Один и тот же звук играет на
/// клавиатуре чата и на PIN-клавиатуре ([KeySound.tap]); небольшой разброс
/// высоты (±4%) добавляет плеер.
/// Генерируется на устройстве при первом нажатии: ассета в APK нет, вес
/// сборки не растёт, и звук наш собственный, а не чужой системный.
///
/// Четыре слоя:
///  * транзиент — 2.5 мс шума через низкий срез (900 Гц): глухое «тк»;
///  * тело — 174 и 261 Гц с быстрым спадом: низкий «кадр» нажатия;
///  * верх — 392 Гц тихо: чуть-чуть ясности, не звон;
///  * обёртка — 130 Гц с медленным спадом (~55 мс): глубина, которая
///    остаётся после того, как тело уже стихло.
///
/// Резких верхних частот нет: это тёплый низкий «пок», а не щелчок.
/// Атака 4 мс (без «чпок» на старте) и спад последних 10 мс (без
/// ступеньки и железного щелчка на конце).
Uint8List renderKeyClickWav({
  int sampleRate = 44100,
  double seconds = 0.085,
  double gain = 0.55,
}) {
  final count = math.max(1, (seconds * sampleRate).round());
  final samples = Float64List(count);
  final rand = math.Random(0x4B455954);
  final attack = math.max(1, (0.004 * sampleRate).round());
  final f1 = 2 * math.pi * 174 / sampleRate;
  final f2 = 2 * math.pi * 261 / sampleRate;
  final f3 = 2 * math.pi * 392 / sampleRate;
  final f4 = 2 * math.pi * 130 / sampleRate;
  // Срез для шумового транзиента: one-pole низких частот — шум глухой,
  // без «песка» на верхних частотах.
  final aLow = 1 - math.exp(-2 * math.pi * 900 / sampleRate);
  double low = 0;
  for (var i = 0; i < count; i++) {
    final t = i / sampleRate;
    // Огибающие: транзиент ~2.5 мс, тело ~18 мс, верх ~11 мс,
    // глубокая обёртка ~52 мс.
    final transient = math.exp(-t / 0.0025);
    final body = math.exp(-t / 0.018);
    final top = math.exp(-t / 0.011);
    final wrap = math.exp(-t / 0.052);
    final white = rand.nextDouble() * 2 - 1;
    low += (white - low) * aLow;
    final tick = low * transient * 0.12;
    final tone = math.sin(f1 * i) * body * 0.46 +
        math.sin(f2 * i) * body * 0.22 +
        math.sin(f3 * i) * top * 0.06;
    final deep = math.sin(f4 * i) * wrap * 0.20;
    var s = tick + tone + deep;
    if (i < attack) {
      // Мягкий вход по половине косинуса: атака без щелчка.
      s *= 0.5 - 0.5 * math.cos(math.pi * i / attack);
    }
    samples[i] = s;
  }
  // Нормировка и мягкий спад последних 10 мс: без него WAV заканчивается
  // ступенькой и на телефоне слышен второй, уже железный щелчок.
  var peak = 0.0001;
  for (final s in samples) {
    final a = s.abs();
    if (a > peak) peak = a;
  }
  final fade = math.max(1, (0.010 * sampleRate).round());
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
