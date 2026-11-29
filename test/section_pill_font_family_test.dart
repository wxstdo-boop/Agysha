import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/section_pill.dart';

/// Кегль подписей таблетки подбирается ПОД ТОТ ШРИФТ, которым подписи
/// рисуются.
///
/// Регресс: замер шёл «голым» `TextStyle` без семейства, то есть системным
/// шрифтом. У эксклюзивных тем (IT-шник — Pixelify Sans, Cyber, Новый год)
/// подпись рисуется своим, более широким шрифтом, а кегль подбирался под
/// системный: подпись не влезала в ячейку, и `FittedBox` поджимал её целиком —
/// самая длинная подпись выглядела мельче соседних («разделы скукоживаются»).
void main() {
  const labels = ['Будильники', 'Привычки', 'Задачи'];
  const width = 371.0; // 411 dp минус набивка таблетки.

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Своё семейство с настоящими метриками: в тестах шрифт по умолчанию
    // квадратный (1 em на глиф), и разницу «широкий/узкий шрифт» без
    // загруженного файла не увидеть.
    const dejavu = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
    if (!File(dejavu).existsSync()) return;
    final bytes = File(dejavu).readAsBytesSync();
    final loader = FontLoader('ProbeWide')
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  });

  test('кегль считается по шрифту из темы', () {
    final plain = sectionPillFittedSize(
      labels: labels,
      count: labels.length,
      width: width,
      baseStyle: const TextStyle(),
      scaler: TextScaler.noScaling,
    );
    final themed = sectionPillFittedSize(
      labels: labels,
      count: labels.length,
      width: width,
      baseStyle: const TextStyle(fontFamily: 'ProbeWide'),
      scaler: TextScaler.noScaling,
    );
    if (!File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf').existsSync()) {
      return; // Шрифта нет — проверить нечего.
    }
    expect(
      themed,
      greaterThan(plain),
      reason: 'узкий шрифт темы должен получить кегль крупнее квадратного',
    );
  });

  test('системный масштаб шрифта учитывается', () {
    // Широкая ячейка: на 371 dp кегль уже упирается в нижнюю границу 11 и
    // разницы между масштабами не видно.
    const wide = 600.0;
    final normal = sectionPillFittedSize(
      labels: labels,
      count: labels.length,
      width: wide,
      baseStyle: const TextStyle(),
      scaler: TextScaler.noScaling,
    );
    final large = sectionPillFittedSize(
      labels: labels,
      count: labels.length,
      width: wide,
      baseStyle: const TextStyle(),
      scaler: const TextScaler.linear(1.3),
    );
    expect(
      large,
      lessThan(normal),
      reason: 'крупный системный шрифт обязан уменьшить кегль подписей',
    );
  });

  test('кегль одинаков для всех подписей и не ниже 11', () {
    final size = sectionPillFittedSize(
      labels: const ['Будильники', 'Привычки', 'Задачи', 'Проверки'],
      count: 4,
      width: width,
      baseStyle: const TextStyle(),
      scaler: TextScaler.noScaling,
    );
    expect(size, greaterThanOrEqualTo(11.0));
    expect(size, lessThanOrEqualTo(15.0));
  });
}
