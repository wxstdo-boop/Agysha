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
/// Три слоя, и все — короткие:
///  * транзиент — 3 мс шума через низкий срез: еле слышный «тк» шляпки;
///  * тело — 528 и 792 Гц с быстрым спадом: чистая «капля», не гул;
///  * тепло — 264 Гц, тихо и коротко: мягкость без бубна.
///
/// Нижних 98/196 Гц больше нет: именно они давали тот самый гулкий «бум»,
/// который на телефонном динамике звучал грязно и слишком громко. Общая
/// громкость снижена (пик −6 dBFS вместо −0.7): клик слышно, но он не
/// перекрывает музыку и не бьёт по ушам.
///
/// Атака 5 мс (мягкая, без «чпок» на старте) и спад последних 8 мс
/// (без ступеньки и второго, уже железного щелчка на конце).
Uint8List renderKeyClickWav({
  int sampleRate = 44100,
  double seconds = 0.060,
  double gain = 0.50,
}) {
  final count = math.max(1, (seconds * sampleRate).round());
  final samples = Float64List(count);
  final rand = math.Random(0x4B455953);

  final attack = math.max(1, (0.005 * sampleRate).round());
  final f1 = 2 * math.pi * 528 / sampleRate;
  final f2 = 2 * math.pi * 792 / sampleRate;
  final f3 = 2 * math.pi * 264 / sampleRate;

  // Срез для шумового транзиента: one-pole низких частот — шум глухой,
  // без «песка» на верхних частотах.
  final aLow = 1 - math.exp(-2 * math.pi * 1200 / sampleRate);
  double low = 0;

  for (var i = 0; i < count; i++) {
    final t = i / sampleRate;
    // Огибающие: транзиент ~3 мс, тело ~14 мс, тепло ~26 мс.
    final transient = math.exp(-t / 0.003);
    final body = math.exp(-t / 0.014);
    final tail = math.exp(-t / 0.026);

    final white = rand.nextDouble() * 2 - 1;
    low += (white - low) * aLow;
    final tick = low * transient * 0.16;

    final tone =
        math.sin(f1 * i) * body * 0.38 + math.sin(f2 * i) * body * 0.10;
    final warm = math.sin(f3 * i) * tail * 0.16;

    var s = tick + tone + warm;
    if (i < attack) {
      // Мягкий вход по половине косинуса: атака без щелчка.
      s *= 0.5 - 0.5 * math.cos(math.pi * i / attack);
    }
    samples[i] = s;
  }

  // Нормировка и мягкий спад последних 8 мс: без него WAV заканчивается
  // ступенькой и на телефоне слышен второй, уже железный щелчок.
  var peak = 0.0001;
  for (final s in samples) {
    final a = s.abs();
    if (a > peak) peak = a;
  }
  final fade = math.max(1, (0.008 * sampleRate).round());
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
