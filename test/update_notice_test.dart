import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/app_version.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/update_notice.dart';
import 'package:agysha/services/update_service.dart';
import 'package:agysha/utils/snackbar.dart';

/// Плашка «вышла новая версия»: один показ на версию и кнопка установки.
void main() {
  const info = UpdateInfo(
    versionCode: 45430,
    versionName: '1.6.354',
    downloadUrl: 'https://example.invalid/app.apk',
    sha256: '0000000000000000000000000000000000000000000000000000000000000000',
    size: 1024,
    notes: '',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
  });

  test('баннер в шторке — один раз на версию, отдельно от плашки', () async {
    expect(UpdateNotice.shouldNotifyShade(info.versionName), isTrue);
    await globalPrefs.setString(
      UpdateNotice.notifiedVersionKey,
      info.versionName,
    );
    expect(UpdateNotice.shouldNotifyShade(info.versionName), isFalse);
    expect(UpdateNotice.shouldNotifyShade('1.6.355'), isTrue);
    expect(UpdateNotice.shouldNotifyShade(''), isFalse);
  });

  testWidgets('ручная плашка плавно показывает версию и кнопку', (
    tester,
  ) async {
    final anchor = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: Center(key: anchor, child: const SizedBox()),
          ),
        ),
      ),
    );

    UpdateNotice.instance.showOffer(
      anchor.currentContext!,
      info,
      onAction: () {},
    );
    final versionText = find.textContaining('Обновление · v1.6.354');
    double opacity() => tester
        .widgetList<FadeTransition>(
          find.ancestor(of: versionText, matching: find.byType(FadeTransition)),
        )
        .map((fade) => fade.opacity.value)
        .reduce((a, b) => a < b ? a : b);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 85));
    expect(versionText, findsOneWidget);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('snackbar_content_size')))
          .height,
      lessThanOrEqualTo(48),
    );
    final entryY = tester.getCenter(versionText).dy;
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 450));
    final restingY = tester.getCenter(versionText).dy;
    expect(entryY - restingY, inExclusiveRange(0, 21));
    expect(opacity(), 1);
    expect(find.textContaining('1.6.354'), findsOneWidget);
    final action = find.text('Обновить');
    expect(action, findsOneWidget);
    final hold = await tester.startGesture(
      tester.getCenter(action) + const Offset(26, 4),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    final pressed = tester.renderObject(action).getTransformTo(null);
    final face = find.ancestor(
      of: action,
      matching: find.byKey(const ValueKey('press_scale_transform')),
    );
    final chrome = tester.widget<Transform>(face).transform;
    expect(chrome.entry(0, 0), lessThan(.97));
    expect(
      Offset(pressed.entry(0, 1), pressed.entry(1, 1)).distance,
      closeTo(Offset(chrome.entry(0, 1), chrome.entry(1, 1)).distance, 1e-6),
    );
    expect(pressed.entry(0, 2).abs(), greaterThan(.02));
    await hold.cancel();
    await tester.pumpAndSettle();
    final released = tester.renderObject(action).getTransformTo(null);
    expect(released.entry(0, 0), closeTo(1, .001));
    expect(released.entry(0, 2), closeTo(0, .001));

    dismissBeautifulSnackBar();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 175));
    expect(versionText, findsOneWidget);
    expect(opacity(), inExclusiveRange(0, 1));
    expect(
      tester.getCenter(versionText).dy - restingY,
      inExclusiveRange(0, 21),
    );
    await tester.pump(const Duration(milliseconds: 350));
    expect(versionText, findsNothing);
  });

  testWidgets('когда обновления нет, плашки нет', (tester) async {
    final anchor = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: Center(key: anchor, child: const SizedBox()),
          ),
        ),
      ),
    );

    await UpdateNotice.instance.notifyShadeFromCache();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('Обновление · v1.6.354'), findsNothing);
  });

  Future<void> pumpAnchor(WidgetTester tester, GlobalKey anchor) {
    return tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: Center(key: anchor, child: const SizedBox()),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'кэш доступен после запуска и возврата без плашки поверх экрана',
    (tester) async {
      // Проверка идёт не чаще раза в час, а показ баннера мог не удаться:
      // плагин ещё не готов, канал выключен в системе, разрешение выдали позже.
      // В новом процессе pendingUpdate пуст — новость берётся из кэша.
      final saved = UpdateInfo(
        versionCode: 99999,
        versionName: '9.9.9',
        downloadUrl: 'https://example.invalid/app.apk',
        sha256:
            '0000000000000000000000000000000000000000000000000000000000000000',
        size: 1024,
        notes: '- пункт из кэша',
      );
      await UpdateService.savePendingCache(saved);

      final cached = UpdateService.cachedPendingUpdate();
      expect(cached?.versionName, '9.9.9');
      expect(cached?.downloadUrl, saved.downloadUrl);
      expect(cached?.notes, '- пункт из кэша');

      final anchor = GlobalKey();
      await pumpAnchor(tester, anchor);
      // The app calls this cached system-shade path on launch and resume.
      await UpdateNotice.instance.notifyShadeFromCache();
      await UpdateNotice.instance.notifyShadeFromCache();
      expect(UpdateNotice.instance.knownUpdate()?.versionName, '9.9.9');
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('9.9.9'), findsNothing);

      dismissBeautifulSnackBar();
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  testWidgets('устаревший кэш после установки не всплывает', (tester) async {
    await UpdateService.savePendingCache(
      UpdateInfo(
        versionCode: 1,
        versionName: AppVersion.current,
        downloadUrl: 'https://example.invalid/app.apk',
        sha256: '',
        size: 1,
        notes: '',
      ),
    );
    final anchor = GlobalKey();
    await pumpAnchor(tester, anchor);
    await UpdateNotice.instance.notifyShadeFromCache();
    expect(UpdateNotice.instance.knownUpdate(), isNull);
    expect(find.textContaining('Обновление · v1.6.354'), findsNothing);
  });

  test('баннер прошлого выпуска снимается, как только версия встала', () async {
    // Сценарий пользователя: обновился, а в шторке висит «доступна свежая
    // версия» о том же выпуске — и следующая проверка добавляет вторую
    // строку. Старый кэш обязан уйти до новой проверки.
    await UpdateService.savePendingCache(
      UpdateInfo(
        versionCode: 1,
        versionName: AppVersion.current,
        downloadUrl: 'https://example.invalid/app.apk',
        sha256: '',
        size: 1,
        notes: '',
      ),
    );
    await UpdateService.instance.dropInstalledAnnouncement();
    expect(UpdateService.cachedPendingUpdate(), isNull);
  });

  test('баннер о ещё не поставленном выпуске не трогаем', () async {
    await UpdateService.savePendingCache(
      UpdateInfo(
        versionCode: 99999,
        versionName: '99.0.0',
        downloadUrl: 'https://example.invalid/app.apk',
        sha256: '',
        size: 1,
        notes: '',
      ),
    );
    await UpdateService.instance.dropInstalledAnnouncement();
    expect(UpdateService.cachedPendingUpdate()?.versionName, '99.0.0');
  });

  test('битый кэш не мешает запуску', () async {
    await globalPrefs.setString(UpdateService.pendingCacheKey, '{не json');
    expect(UpdateService.cachedPendingUpdate(), isNull);
  });

  test('выпуск из кэша читается тем же, чем был записан', () {
    final info = UpdateInfo(
      versionCode: 45483,
      versionName: '1.6.407',
      downloadUrl: 'https://example.invalid/a.apk',
      sha256: 'abc',
      size: 42,
      notes: 'заметки',
      releaseName: 'Agysha 1.6.407',
    );
    final back = UpdateInfo.fromJson(info.toJson());
    expect(back?.versionCode, 45483);
    expect(back?.versionName, '1.6.407');
    expect(back?.sha256, 'abc');
    expect(back?.size, 42);
    expect(back?.releaseName, 'Agysha 1.6.407');
    expect(UpdateInfo.fromJson(<String, Object?>{}), isNull);
  });
}
