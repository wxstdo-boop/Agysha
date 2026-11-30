import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Долгое нажатие на иконке Agysha должно предлагать «Аду» и открывать её
/// чат, а не просто запускать приложение.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('на иконке есть статический ярлык «Ада»', () {
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(manifest.contains('android.app.shortcuts'), isTrue);
    expect(manifest.contains('@xml/shortcuts'), isTrue);

    final shortcuts = read('android/app/src/main/res/xml/shortcuts.xml');
    expect(shortcuts.contains('android:shortcutId="ada_chat"'), isTrue);
    expect(shortcuts.contains('@string/shortcut_ada_short'), isTrue);
    // Искра та же, что в шторке, но у ярлыка она лежит на белой
    // подложке-«таблетке»: в меню долгого нажатия значок должен читаться
    // как иконка, а не как голая звёздочка.
    expect(
      shortcuts.contains('android:icon="@drawable/ic_ada_shortcut"'),
      isTrue,
    );
    expect(
      shortcuts.contains('android:name="agysha_open_ada_chat"'),
      isTrue,
      reason: 'ярлык обязан нести ту же метку, что и пузырь Ады',
    );
    expect(
      shortcuts.contains(
        'android:targetClass="com.wetcorp.agysha.MainActivity"',
      ),
      isTrue,
    );
  });

  test('ярлык доходит до открытия чата Ады', () {
    final activity = read(
      'android/app/src/main/kotlin/com/wetcorp/agysha/MainActivity.kt',
    );
    expect(activity.contains('captureOpenAdaChat(intent)'), isTrue);
    expect(activity.contains('"agysha_open_ada_chat"'), isTrue);
    expect(activity.contains('"open_ada_chat"'), isTrue);
  });
}
