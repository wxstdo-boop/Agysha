import 'dart:math' as math;
import 'dart:typed_data';

/// Синтез звука нажатия клавиши Ады (16-бит PCM моно, WAV).
///
/// Свой звук вместо системного «клика»: мягкий тёплый «пок» — как палец
/// по деревянной шляпке, без песка и без писка. Тёмный и ласковый, а не
/// звонкий щелчок: высоких призвуков почти нет, низ тянется дольше.
/// Генерируется на устройстве при первом нажатии: ассета в APK нет, вес
/// сборки не растёт, и звук наш собственный, а не чужой системный.
///
/// Четыре слоя:
///  * транзиент — 4 мс шума через НИЗКИЙ срез: глухой «тук» шляпки,
///    а не искра на высоких;
///  * тело — две синусоиды 392 и 588 Гц (мягкая квинта, без резкой
///    второй гармоники): «милый» деревянный призвук;
///  * низ — 196 Гц с длинным хвостом: тепло и вес нажатия;
///  * подложка — 98 Гц на самой грани слышимости: глубина, которую
///    замечаешь скорее телом, чем ухом.
///
/// Атака 4 мс (мягкая, без «чпок» на старте) и спад последних 6 мс
/// (без ступеньки и второго, уже железного щелчка на конце).
Uint8List renderKeyClickWav({
  int sampleRate = 44100,
  double seconds = 0.095,
  double gain = 0.92,
}) {
  final count = math.max(1, (seconds * sampleRate).round());
  final samples = Float64List(count);
  final rand = math.Random(0x4B455953);

  final attack = math.max(1, (0.004 * sampleRate).round());
  final f1 = 2 * math.pi * 392 / sampleRate;
  final f2 = 2 * math.pi * 588 / sampleRate;
  final f3 = 2 * math.pi * 196 / sampleRate;
  final f4 = 2 * math.pi * 98 / sampleRate;

  // Срез для шумового транзиента: one-pole низких частот — шум глухой,
  // без «песка» на верхних частотах.
  final aLow = 1 - math.exp(-2 * math.pi * 900 / sampleRate);
  double low = 0;

  for (var i = 0; i < count; i++) {
    final t = i / sampleRate;
    // Огибающие: транзиент ~5 мс, тело ~22 мс, низ ~38 мс, подложка ~55 мс.
    final transient = math.exp(-t / 0.005);
    final body = math.exp(-t / 0.022);
    final tail = math.exp(-t / 0.038);
    final sub = math.exp(-t / 0.055);

    final white = rand.nextDouble() * 2 - 1;
    low += (white - low) * aLow;
    final tick = low * transient * 0.30;

    final tone =
        math.sin(f1 * i) * body * 0.40 + math.sin(f2 * i) * body * 0.16;
    final warm = math.sin(f3 * i) * tail * 0.28;
    final deep = math.sin(f4 * i) * sub * 0.12;

    var s = tick + tone + warm + deep;
    if (i < attack) {
      // Мягкий вход по половине косинуса: атака без щелчка.
      s *= 0.5 - 0.5 * math.cos(math.pi * i / attack);
    }
    samples[i] = s;
  }

  // Нормировка и мягкий спад последних 6 мс: без него WAV заканчивается
  // ступенькой и на телефоне слышен второй, уже железный щелчок.
  var peak = 0.0001;
  for (final s in samples) {
    final a = s.abs();
    if (a > peak) peak = a;
  }
  final fade = math.max(1, (0.006 * sampleRate).round());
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
