import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/main.dart' show kBootBackdropDark, kBootBackdropLight;

/// Системный экран холодного запуска рисует Android. Фон этого экрана и
/// подставная одноцветная иконка должны совпадать с первым кадром Flutter.
///
/// Раньше цвета разъезжались: прошивка рисовала персиковый (#FFF0F5), окно
/// было белым, Flutter — свой градиент. Пользователь видел три цвета подряд
/// и читал это как «мигает аватарка при запуске».
///
/// Этот тест держит совпадение: Dart-константы первого кадра обязаны
/// совпадать с Android-ресурсами один в один. Разъедутся — тест упадёт здесь,
/// а не на телефоне.
void main() {
  /// Read a `<color name="...">#RRGGBB</color>` value out of a resource file.
  String? colorValue(String path, String name) {
    final file = File(path);
    if (!file.existsSync()) return null;
    final match = RegExp(
      '<color name="$name">\\s*(#[0-9A-Fa-f]{6,8})\\s*</color>',
    ).firstMatch(file.readAsStringSync());
    return match?.group(1)?.toUpperCase();
  }

  String hex(Color c) =>
      '#${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

  test('первый кадр совпадает цветом с фоном системного сплэша', () {
    const path = 'android/app/src/main/res/values/colors.xml';
    final brand = colorValue(path, 'brand_background');
    expect(brand, isNotNull, reason: '$path должен объявлять brand_background');

    // #RRGGBB и #AARRGGBB сравнятся как один цвет:
    // Color(0xFFFFF8F6) печатается восемью знаками с FF впереди.
    expect(
      hex(kBootBackdropLight),
      brand!.length == 7 ? '#FF${brand.substring(1)}' : brand,
      reason: 'светлый первый кадр должен быть ровно цвета системного сплэша',
    );
  });

  test('тёмная тема: первый кадр совпадает с фоном окна', () {
    const path = 'android/app/src/main/res/values/colors.xml';
    final window = colorValue(path, 'window_background');
    expect(window, isNotNull);

    expect(
      hex(kBootBackdropDark),
      window!.length == 7 ? '#FF${window.substring(1)}' : window,
      reason: 'на тёмной прошивке системный сплэш тёмный — кадр тоже',
    );
  });

  test('системный сплэш не подставляет лончер-иконку', () {
    // Use real, opaque artwork matching the backdrop rather than giving
    // launchers a fully transparent asset they may decide to replace.
    final splash = File('android/app/src/main/res/drawable/splash_blank.xml');
    expect(splash.existsSync(), isTrue);
    final xml = splash.readAsStringSync();
    expect(xml.contains('<vector'), isTrue, reason: 'нужен vector, не shape');
    expect(
      xml.contains('android:width='),
      isTrue,
      reason: 'нужен явный размер',
    );
    expect(xml.contains('android:height='), isTrue);
    expect(
      RegExp('<path').hasMatch(xml),
      isTrue,
      reason: 'система требует хотя бы один path в векторной иконке',
    );

    expect(xml, contains('android:fillColor="@color/launch_splash_surface"'));
    const res = 'android/app/src/main/res';
    for (final (folder, color) in [
      ('values', 'brand_background'),
      ('values-night', 'window_background'),
    ]) {
      expect(
        File('$res/$folder/colors.xml').readAsStringSync(),
        contains('<color name="launch_splash_surface">@color/$color</color>'),
      );
    }

    // Both themes must use the same resource for every native layer.
    for (final path in [
      'android/app/src/main/res/values-v31/styles.xml',
      'android/app/src/main/res/values-night-v31/styles.xml',
    ]) {
      final style = File(path).readAsStringSync();
      expect(
        style.contains(
          'windowSplashScreenAnimatedIcon">@drawable/splash_blank<',
        ),
        isTrue,
        reason: '$path должен гасить иконку системного сплэша',
      );
      for (final attribute in [
        'windowBackground',
        'windowSplashScreenBackground',
        'windowSplashScreenIconBackgroundColor',
      ]) {
        expect(style, contains('$attribute">@color/launch_splash_surface<'));
      }
      expect(style, contains('forceDarkAllowed">false<'));
    }
  });

  test('фон окна Android не белый и не серый', () {
    // Белый `launch_background` и серый `?android:colorBackground` давали
    // вспышку между системным сплэшем и первым кадром.
    for (final path in [
      'android/app/src/main/res/drawable/launch_background.xml',
      'android/app/src/main/res/drawable-v21/launch_background.xml',
    ]) {
      // Смотрим ТОЛЬКО на сам drawable в `<item>`, а не на текст пояснений
      // в комментариях: там эти имена упоминаются как «раньше было так»,
      // и проверка по всему файлу ловила бы собственную документацию.
      final xml = File(path).readAsStringSync();
      final items = RegExp(
        r'<item[^>]*android:drawable="([^"]+)"',
      ).allMatches(xml).map((m) => m.group(1)!).toList();

      expect(items, isNotEmpty, reason: '$path: слой с фоном не найден');
      for (final drawable in items) {
        expect(
          drawable,
          isNot(contains('white')),
          reason: '$path: белое окно даёт вспышку перед сплэшем',
        );
        expect(
          drawable,
          isNot(contains('colorBackground')),
          reason: '$path: на MIUI/Realme `colorBackground` серый',
        );
        expect(
          drawable,
          '@color/brand_background',
          reason: '$path: окно должно быть ровно цвета системного сплэша',
        );
      }
    }
  });

  test('фон окна следует за темой и не меняется от клавиатуры', () {
    const base = 'android/app/src/main';
    final light = File('$base/res/values/styles.xml').readAsStringSync();
    final normal = light.split('<style name="NormalTheme"').last;
    expect(normal, contains('windowBackground">@color/brand_background<'));

    final activity = File(
      '$base/kotlin/com/wetcorp/agysha/MainActivity.kt',
    ).readAsStringSync();
    // The activity must not change window colors on first paint. A local
    // renderer listener may briefly gate drawing after surface loss.
    expect(activity, isNot(matches(RegExp(
      r'^    override fun onFlutterUiDisplayed\(\)',
      multiLine: true,
    ))));
    final reveal = activity.split('private fun revealWhenRendered()').last
        .split('private var walletProtected').first;
    expect(reveal, isNot(contains('setBackgroundDrawable')));
    expect(reveal, contains('if (renderer.isDisplayingFlutterUi) return'));
    expect(reveal, isNot(contains('view.alpha =')));
    expect(reveal, contains('android.os.SystemClock.uptimeMillis() >= deadline'));
    expect(reveal, contains('observer.addOnPreDrawListener(gate)'));
    expect(reveal, contains('observer.removeOnPreDrawListener(gate)'));
    expect(reveal, contains('renderer.removeIsDisplayingFlutterUiListener(listener)'));
    expect(reveal, contains('speechMain.postDelayed(timeout, 100L)'));
    expect(activity, isNot(contains('darkKeyboardUnderlay')));
    expect(activity, contains('SURFACE_LIFECYCLE_FOLLOWS_ATTACHMENT'));
    expect(activity, contains('window.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(color))'));
    expect(activity, contains('lastFlutterSurface?.let'));
    expect(activity, contains('lastFlutterSurface = color'));
    // Match the visible Scaffold even when a custom theme overrides surface.
    expect(File('lib/main.dart').readAsStringSync(),
        allOf(contains('override ?? theme.scaffoldBackgroundColor'), contains('_syncWindowSurface(surface)')));
  });

  test('системное окно и Flutter не борются за цвет верхней панели', () {
    const res = 'android/app/src/main/res';
    for (final (folder, light) in [
      ('values', true),
      ('values-v31', true),
      ('values-night', false),
      ('values-night-v31', false),
    ]) {
      final styles = File('$res/$folder/styles.xml').readAsStringSync();
      for (final style in styles.split('<style ').skip(1)) {
        expect(
          style,
          contains('statusBarColor">@color/launch_splash_surface<'),
        );
        expect(style, contains('windowLightStatusBar">$light<'));
      }
    }
    final startup = File('lib/app_startup.dart').readAsStringSync();
    expect(startup, isNot(contains('SystemChrome.setSystemUIOverlayStyle')));
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, isNot(contains('SystemChrome.setSystemUIOverlayStyle')));
  });

  test('первый Flutter кадр не рисует вторую статичную аватарку', () {
    final startup = File('lib/app_startup.dart').readAsStringSync();
    final backdrop = startup
        .split('class _BootBackdrop extends StatelessWidget')
        .last
        .split('class BootErrorView')
        .first;
    expect(backdrop, contains('final surface = dark ? _dark : _light'));
    expect(backdrop, contains('surfaceSystemBars(brightness, surface)'));
    expect(backdrop, contains('ColoredBox(color: surface)'));
    expect(backdrop, isNot(contains('Image.asset')));
    expect(backdrop, isNot(contains('CircularProgressIndicator')));
    expect(startup, isNot(contains('_DelayedBootIndicator')));
  });

  test('Android launcher label uses Agysha in every locale', () {
    const res = 'android/app/src/main/res';
    final names = Directory(res)
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (file) => file.path.contains('/values') && file.path.endsWith('.xml'),
        )
        .expand(
          (file) => RegExp(
            r'<string name="app_name">([^<]+)</string>',
          ).allMatches(file.readAsStringSync()),
        )
        .map((match) => match[1]);
    expect(names, isNotEmpty);
    expect(names, everyElement('Agysha'));
  });
}
