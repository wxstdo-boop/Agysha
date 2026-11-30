import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Плитка «Ада» в шторке быстрых настроек: объявлена, подписана и открывает
/// чат тем же путём, что ярлык долгого нажатия и пузырь.
void main() {
  String read(String path) => File(path).readAsStringSync();

  final manifest = read('android/app/src/main/AndroidManifest.xml');
  final tile = read('android/app/src/main/kotlin/com/wetcorp/agysha/AdaTileService.kt');
  final activity = read(
    'android/app/src/main/kotlin/com/wetcorp/agysha/MainActivity.kt',
  );

  test('плитка объявлена как TileService с правом на шторку', () {
    final start = manifest.indexOf('android:name=".AdaTileService"');
    expect(start, isNot(-1), reason: 'сервис плитки не объявлен в манифесте');

    // Смотрим только объявление сервиса, а не весь манифест.
    final end = manifest.indexOf('</service>', start);
    expect(end, isNot(-1));
    final block = manifest.substring(start, end);

    expect(block.contains('android:exported="true"'), isTrue);
    expect(
      block.contains('android:permission="android.permission.BIND_QUICK_SETTINGS_TILE"'),
      isTrue,
    );
    expect(
      block.contains('android.service.quicksettings.action.QS_TILE'),
      isTrue,
    );
    // Искра одна и та же, но у ярлыка она на белой подложке: плитку
    // SystemUI перекрашивает в монохром, поэтому там только вектор.
    expect(block.contains('android:icon="@drawable/ic_ada"'), isTrue);
    expect(
      read('android/app/src/main/res/xml/shortcuts.xml'),
      contains('android:icon="@drawable/ic_ada_shortcut"'),
    );
    expect(File('android/app/src/main/res/drawable/ic_shortcut_ada.xml').existsSync(), isFalse);
    expect(File('android/app/src/main/res/drawable/ic_tile_ada.xml').existsSync(), isFalse);
    expect(block.contains('android:label="@string/ada_tile_label"'), isTrue);
  });

  test('иконка и подпись плитки существуют', () {
    expect(File('android/app/src/main/res/drawable/ic_ada.xml').existsSync(), isTrue);
    expect(
      read('android/app/src/main/res/values/strings.xml'),
      contains('<string name="ada_tile_label">Ада</string>'),
    );
  });

  test('тап по плитке открывает чат тем же extra, что и ярлык', () {
    // Extra объявлен один раз в манифесте приложения — сверяем с ним.
    final shortcut = read('android/app/src/main/res/xml/shortcuts.xml');
    const extra = 'agysha_open_ada_chat';
    expect(shortcut.contains('android:name="$extra"'), isTrue);

    expect(tile.contains('"$extra"'), isTrue);
    expect(tile.contains('putExtra(EXTRA_OPEN_ADA_CHAT, true)'), isTrue);
    expect(tile.contains('captureOpenAdaChat'), isTrue,
        reason: 'в комментарии должен быть назван общий путь обработки');

    // Android требует PendingIntent начиная с API 34, а ниже — старый вариант.
    expect(tile.contains('Build.VERSION_CODES.UPSIDE_DOWN_CAKE'), isTrue);
    expect(tile.contains('PendingIntent.FLAG_IMMUTABLE'), isTrue);
    expect(tile.contains('startActivityAndCollapse'), isTrue);

    expect(activity.contains('"agysha_open_ada_chat"'), isTrue);
  });

  test('Kotlin не ссылается на удалённые значки', () {
    // Вектор один — [ic_ada]. Если оставить R.drawable.ic_tile_ada,
    // Gradle падает на compileReleaseKotlin и релиз не собирается.
    final kt = Directory('android/app/src/main/kotlin')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.kt'));
    for (final file in kt) {
      final body = file.readAsStringSync();
      expect(
        body.contains('R.drawable.ic_tile_ada') ||
            body.contains('R.drawable.ic_shortcut_ada'),
        isFalse,
        reason: '${file.path} держит ссылку на удалённый drawable',
      );
    }
    final service = File(
      'android/app/src/main/kotlin/com/wetcorp/agysha/AdaTileService.kt',
    ).readAsStringSync();
    expect(service.contains('R.drawable.ic_ada'), isTrue);
  });

  test('значок ярлыка — искра на белой подложке во всех плотностях', () {
    // Подложка растровая: ей нужны мягкая тень и глянец, чего вектор без
    // фильтров не умеет. Пять плотностей — чтобы на любом экране не мыло.
    for (final d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      final f = File(
        'android/app/src/main/res/drawable-$d/ic_ada_shortcut.png',
      );
      expect(f.existsSync(), isTrue, reason: 'нет значка для $d');
      final bytes = f.readAsBytesSync();
      expect(
        bytes.sublist(0, 8),
        [137, 80, 78, 71, 13, 10, 26, 10],
        reason: 'ic_ada_shortcut.png должен быть настоящим PNG',
      );
      expect(bytes.length, greaterThan(2000), reason: 'слишком пустой $d');
    }

    // Плитка остаётся чистым вектором: SystemUI красит её в один цвет.
    final vector =
        read('android/app/src/main/res/drawable/ic_ada.xml');
    expect(vector.contains('ic_ada_shortcut'), isFalse);
    expect(vector.contains('fillColor="#FFFFFF"'), isFalse);
  });
}
