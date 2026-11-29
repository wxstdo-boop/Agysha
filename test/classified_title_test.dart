import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/profile_service.dart';
import 'package:agysha/utils/motion_prefs.dart';
import 'package:agysha/widgets/animated_blur_title.dart';

/// Шапка «CLASSIFIED»: смена должна идти мягкой последовательной сменой, а не глитчем,
/// и не дёргать ширину заголовка (кружок онлайна не должен прыгать).
void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
    globalPrefs.setBool('title_blurred', false);
    MotionPrefs.enabled.value = false;
  });

  tearDown(() {
    MotionPrefs.enabled.value = false;
  });

  Future<void> pumpTitle(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          appBar: AppBar(title: AnimatedBlurTitle(onOnlineTap: () {})),
        ),
      ),
    );
    await tester.pump();
  }

  double opacityOf(WidgetTester tester, String text) {
    final key = text == 'CLASSIFIED'
        ? 'classified_badge_fade'
        : 'classified_name_fade';
    return tester.widget<Opacity>(find.byKey(ValueKey(key))).opacity;
  }

  double veilCover(WidgetTester tester) {
    final finder = find.byKey(const ValueKey('classified_veil'));
    if (finder.evaluate().isEmpty) return 0.0;
    final box = tester.widget<FractionallySizedBox>(finder);
    return box.widthFactor ?? 0.0;
  }

  void expectOnlyOneVisible(WidgetTester tester) {
    final name = opacityOf(tester, 'Agysha');
    final badge = opacityOf(tester, 'CLASSIFIED');
    expect(name == 0.0 || badge == 0.0, isTrue);
    expect(name + badge, 1.0);
  }

  testWidgets('имя уходит под полупрозрачной полосой и ширина не скачет', (
    tester,
  ) async {
    await pumpTitle(tester);
    final before = tester.getSize(find.byType(AnimatedBlurTitle));
    expect(opacityOf(tester, 'Agysha'), 1.0);
    expect(opacityOf(tester, 'CLASSIFIED'), 0.0);
    expect(veilCover(tester), 0.0);

    await tester.tap(find.byType(AnimatedBlurTitle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // К середине полоса накрывает заголовок целиком — именно под покровом
    // происходит смена слоя.
    expect(veilCover(tester), greaterThan(0.9));
    expectOnlyOneVisible(tester);
    // Никаких цветных двойников и сканлайнов от старого глитча.
    expect(find.byType(ColorFiltered), findsNothing);

    await tester.pump(const Duration(milliseconds: 900));
    expect(opacityOf(tester, 'Agysha'), 0.0);
    expect(opacityOf(tester, 'CLASSIFIED'), 1.0);
    expect(veilCover(tester), 0.0);
    final after = tester.getSize(find.byType(AnimatedBlurTitle));
    expect(after.width, closeTo(before.width, 0.5));
  });

  testWidgets('обратно имя возвращается тем же движением полосы', (
    tester,
  ) async {
    await pumpTitle(tester);
    await tester.tap(find.byType(AnimatedBlurTitle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(opacityOf(tester, 'Agysha'), 0.0);

    await tester.tap(find.byType(AnimatedBlurTitle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(veilCover(tester), greaterThan(0.0));
    expectOnlyOneVisible(tester);

    await tester.pump(const Duration(milliseconds: 900));
    expect(opacityOf(tester, 'Agysha'), 1.0);
    expect(opacityOf(tester, 'CLASSIFIED'), 0.0);
    expect(veilCover(tester), 0.0);
  });

  testWidgets('частые тапы не смешивают имя и CLASSIFIED', (tester) async {
    await pumpTitle(tester);
    // Шесть тапов подряд в разных фазах полосы: смена цели на лету не должна
    // оставлять два слоя видимыми одновременно.
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.byType(AnimatedBlurTitle));
      await tester.pump(const Duration(milliseconds: 137));
      expectOnlyOneVisible(tester);
    }
    await tester.pump(const Duration(milliseconds: 900));
    expectOnlyOneVisible(tester);
    // Чётное число тапов из видимого имени — снова имя.
    expect(opacityOf(tester, 'Agysha'), 1.0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('при «убрать анимации» переключение мгновенное', (tester) async {
    MotionPrefs.enabled.value = true;
    await pumpTitle(tester);
    final before = tester.getSize(find.byType(AnimatedBlurTitle));

    await tester.tap(find.byType(AnimatedBlurTitle));
    await tester.pump();

    expect(opacityOf(tester, 'Agysha'), 0.0);
    expect(opacityOf(tester, 'CLASSIFIED'), 1.0);
    final after = tester.getSize(find.byType(AnimatedBlurTitle));
    expect(after.width, closeTo(before.width, 0.5));
  });

  group('короткое имя', () {
    late Directory tmpDir;

    setUp(() async {
      JsonFile.resetForTesting();
      JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
      tmpDir = await Directory.systemTemp.createTemp('agysha_classified');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tmpDir.path,
          );
      await ProfileService().load();
      await ProfileService().setName('Я');
    });

    tearDown(() async {
      await ProfileService().setName('');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    });

    testWidgets('шапка не расширяется под бейдж и обратно', (tester) async {
      await pumpTitle(tester);
      final before = tester.getSize(find.byType(AnimatedBlurTitle));

      await tester.tap(find.byType(AnimatedBlurTitle));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));

      final after = tester.getSize(find.byType(AnimatedBlurTitle));
      expect(after.width, closeTo(before.width, 0.5));
    });

    testWidgets('смена имени «Classified» — фейд без масштаба', (tester) async {
      await pumpTitle(tester);
      // Настоящий файловый I/O внутри fake-async висит — выносим в runAsync.
      await tester.runAsync(() => ProfileService().setName('Classified'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // Масштаб заставлял GPU фильтровать глифы — при смене имени заголовок
      // расплывался. Теперь только прозрачность и лёгкий сдвиг.
      expect(
        find.ancestor(
          of: find.text('Classified'),
          matching: find.byType(ScaleTransition),
        ),
        findsNothing,
      );
      expect(find.text('Classified'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Classified'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
