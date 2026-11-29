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
    // Один значок на плитку и ярлык: в шторке и в меню долгого нажатия
    // должна стоять одна и та же искра.
    expect(block.contains('android:icon="@drawable/ic_ada"'), isTrue);
    expect(
      read('android/app/src/main/res/xml/shortcuts.xml'),
      contains('android:icon="@drawable/ic_ada"'),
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
}
