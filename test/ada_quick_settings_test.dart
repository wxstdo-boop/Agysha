import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/utils/android_settings.dart';

/// Ада должна быть не только в долгом нажатии на иконке, но и отдельной
/// плиткой в системных быстрых настройках. Проверяем не «слово в исходнике»,
/// а связку: сервис → манифест → та же метка, что у пузыря/ярлыка.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String read(String path) => File(path).readAsStringSync();

  test('в манифесте есть плитка Ады для быстрых настроек', () {
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(manifest.contains('android:name=".AdaTileService"'), isTrue);
    expect(
      manifest.contains('android.service.quicksettings.action.QS_TILE'),
      isTrue,
    );
    expect(
      manifest.contains('android.permission.BIND_QUICK_SETTINGS_TILE'),
      isTrue,
    );
    expect(manifest.contains('@drawable/ic_ada'), isTrue);
    expect(manifest.contains('@string/ada_tile_label'), isTrue);
  });

  test('плитка открывает Аду тем же флагом, что ярлык и пузырь', () {
    final service = read(
      'android/app/src/main/kotlin/com/wetcorp/agysha/AdaTileService.kt',
    );
    expect(service.contains('TileService'), isTrue);
    expect(service.contains('startActivityAndCollapse'), isTrue);
    expect(service.contains('EXTRA_OPEN_ADA_CHAT'), isTrue);
    expect(service.contains('putExtra(EXTRA_OPEN_ADA_CHAT, true)'), isTrue);
    expect(
      service.contains('MainActivity::class.java'),
      isTrue,
      reason: 'плитка должна поднимать основную активность, а не пустую',
    );
    expect(
      service.contains('Build.VERSION_CODES.UPSIDE_DOWN_CAKE'),
      isTrue,
      reason: 'Android 14 требует PendingIntent для startActivityAndCollapse',
    );
  });

  test('значок Ады один на ярлык и плитку — фирменная искра с глазами', () {
    // Требование: в шторке должна стоять та же Ада, что и в меню долгого
    // нажатия, поэтому значок ровно один — [ic_ada].
    final icon = read('android/app/src/main/res/drawable/ic_ada.xml');
    expect(icon.contains('<vector'), isTrue);
    expect(icon.contains('FB5C8C'), isTrue, reason: 'фирменный градиент Ады');
    expect(
      icon.contains('fillType="evenOdd"'),
      isTrue,
      reason:
          'глазки должны быть прозрачными окнами, а не заливкой поверх '
          'заливки: SystemUI красит плитку в один цвет',
    );

    // В шторке — чистая искра под перекраску SystemUI, у ярлыка — та же
    // искра на белой подложке.
    final shortcuts = read('android/app/src/main/res/xml/shortcuts.xml');
    expect(
      shortcuts.contains('android:icon="@drawable/ic_ada_shortcut"'),
      isTrue,
    );
    expect(
      read('android/app/src/main/AndroidManifest.xml')
          .contains('android:icon="@drawable/ic_ada"'),
      isTrue,
    );
    expect(
      File('android/app/src/main/res/drawable/ic_shortcut_ada.xml').existsSync(),
      isFalse,
    );
    expect(
      File('android/app/src/main/res/drawable/ic_tile_ada.xml').existsSync(),
      isFalse,
    );
  });

  test('в настройках есть кнопка добавления плитки', () {
    final settings = read('lib/screens/settings_section_ada.dart');
    expect(settings.contains("'adaQuickTile'"), isTrue);
    expect(settings.contains('requestAdaQuickTile'), isTrue);

    final helper = read('lib/utils/android_settings.dart');
    expect(helper.contains("'requestAdaQuickTile'"), isTrue);
    expect(
      helper.contains('com.wetcorp.agysha/alarm_payload'),
      isTrue,
      reason: 'канал должен совпадать с MainActivity',
    );
  });

  test('кнопка добавления плитки зовёт нативный канал', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('com.wetcorp.agysha/alarm_payload');
    var called = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'requestAdaQuickTile') return null;
          called = true;
          return true;
        });
    try {
      expect(await requestAdaQuickTile(), isTrue);
      expect(called, isTrue);
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('вход по ярлыку/плитке открывает Аду поверх PIN, но не поверх сплэша', () {
    final main = read('lib/main.dart');
    expect(main.contains('bool _pendingAdaOpen'), isTrue);
    expect(main.contains('bool _homeReady'), isTrue);
    expect(
      main.contains('final overLock = aiLockScreenVisible.value;'),
      isTrue,
      reason: 'PIN — явная просьба, чат открывается поверх',
    );
    expect(
      main.contains('if (!force && !overLock && !_homeReady)'),
      isTrue,
      reason: 'сплэш и первый кадр Home по-прежнему ждут',
    );
    expect(main.contains('_flushPendingAda();'), isTrue);
    expect(
      main.contains('_homeReady = false;'),
      isTrue,
      reason: 'переход на сплэш должен снова откладывать вход в Аду',
    );
  });
}
