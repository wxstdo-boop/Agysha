import 'dart:math' as math;
import 'dart:typed_data';

/// Синтез звука нажатия клавиши Ады (16-бит PCM моно, WAV).
///
/// Свой звук вместо системного «клика»: короткий сочный «ток» — щелчок
/// шляпки плюс мягкий деревянный призвук, без писка и без «песка».
/// Генерируется на устройстве при первом нажатии: ассета в APK нет, вес
/// сборки не растёт, и звук наш собственный, а не чужой системный.
///
/// Три слоя:
///  * транзиент — 3 мс шума через верхний срез: сама «шляпка» клика;
///  * тело — две быстро гаснущие синусоиды (1180 и 2360 Гц): щелчок
///    читается как клавиша, а не как капля;
///  * низ — 620 Гц с более длинным хвостом: тепло и «вес» нажатия.
///
/// Атака 1,5 мс и короткий спад в конце убирают щелчок-артефакт на старте
/// и обрыв на последней выборке.
Uint8List renderKeyClickWav({
  int sampleRate = 44100,
  double seconds = 0.065,
  double gain = 0.92,
}) {
  final count = math.max(1, (seconds * sampleRate).round());
  final samples = Float64List(count);
  final rand = math.Random(0x4B455953);

  final attack = math.max(1, (0.0015 * sampleRate).round());
  final f1 = 2 * math.pi * 1180 / sampleRate;
  final f2 = 2 * math.pi * 2360 / sampleRate;
  final f3 = 2 * math.pi * 620 / sampleRate;

  // Срез для шумового транзиента: one-pole высоких частот.
  final aLow = 1 - math.exp(-2 * math.pi * 2600 / sampleRate);
  double low = 0;

  for (var i = 0; i < count; i++) {
    final t = i / sampleRate;
    // Огибающие: транзиент ~3 мс, тело ~16 мс, низ ~26 мс.
    final transient = math.exp(-t / 0.003);
    final body = math.exp(-t / 0.016);
    final tail = math.exp(-t / 0.026);

    final white = rand.nextDouble() * 2 - 1;
    low += (white - low) * aLow;
    final tick = (white - low) * transient * 0.55;

    final tone =
        math.sin(f1 * i) * body * 0.45 + math.sin(f2 * i) * body * 0.20;
    final warm = math.sin(f3 * i) * tail * 0.30;

    var s = tick + tone + warm;
    if (i < attack) s *= i / attack;
    samples[i] = s;
  }

  // Нормировка и мягкий спад последних 3 мс: без него WAV заканчивается
  // ступенькой и на телефоне слышен второй, уже железный щелчок.
  var peak = 0.0001;
  for (final s in samples) {
    final a = s.abs();
    if (a > peak) peak = a;
  }
  final fade = math.max(1, (0.003 * sampleRate).round());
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
