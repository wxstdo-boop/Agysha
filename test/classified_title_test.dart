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
import 'package:agysha/widgets/online_dot.dart';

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

  testWidgets('имя и CLASSIFIED плавно сжимаются и наклоняются целиком', (
    tester,
  ) async {
    await pumpTitle(tester);
    final title = find.byType(AnimatedBlurTitle);
    final transform = find
        .descendant(
          of: title,
          matching: find.byKey(const ValueKey('press_scale_transform')),
        )
        .first;
    Transform pose() => tester.widget<Transform>(transform);
    for (var i = 0; i < 2; i++) {
      final finger = await tester.startGesture(
        tester.getCenter(title) - const Offset(22, 6),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final mid = pose().transform.entry(0, 0);
      expect(mid, lessThan(1));
      expect(pose().filterQuality, FilterQuality.high);
      await tester.pump(const Duration(milliseconds: 140));
      expect(pose().transform.entry(0, 0), lessThan(mid));
      expect(pose().transform.entry(2, 0).abs(), greaterThan(.001));
      await finger.up();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump(const Duration(milliseconds: 900));
      expect(pose().transform.isIdentity(), isTrue);
      expect(globalPrefs.getBool('title_blurred'), i == 0);
    }
  });

  double progressOf(WidgetTester tester, String text) {
    final key = text == 'CLASSIFIED'
        ? 'classified_badge_typing'
        : 'classified_name_typing';
    final fade = tester.widget<FadeTransition>(find.byKey(ValueKey(key)));
    return text == 'CLASSIFIED' ? fade.opacity.value : 1 - fade.opacity.value;
  }

  void expectNoMix(WidgetTester tester) {
    final name = progressOf(tester, 'Agysha');
    final badge = progressOf(tester, 'CLASSIFIED');
    // Пока имя не стёрто, бейдж ещё не набирается (и наоборот).
    expect(name >= 0.999 || badge <= 0.001, isTrue);
  }

  testWidgets('имя гаснет, затем проявляется CLASSIFIED', (tester) async {
    await pumpTitle(tester);
    final before = tester.getSize(find.byType(AnimatedBlurTitle));
    expect(progressOf(tester, 'Agysha'), 0.0);
    expect(progressOf(tester, 'CLASSIFIED'), 0.0);
    expect(find.byKey(const ValueKey('classified_veil')), findsNothing);

    await tester.tap(find.byType(AnimatedBlurTitle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Сначала уходит имя: буквы уже гаснут, бейдж ещё не начался.
    final nameMid = progressOf(tester, 'Agysha');
    expect(nameMid, greaterThan(0.0));
    expect(nameMid, lessThan(1.0));
    expect(progressOf(tester, 'CLASSIFIED'), 0.0);
    expectNoMix(tester);
    // Никаких цветных двойников и сканлайнов от старого глитча.
    expect(find.byType(ColorFiltered), findsNothing);

    await tester.pump(const Duration(milliseconds: 900));
    expect(progressOf(tester, 'Agysha'), 1.0);
    expect(progressOf(tester, 'CLASSIFIED'), 1.0);
    final after = tester.getSize(find.byType(AnimatedBlurTitle));
    expect(after.width, closeTo(before.width, 0.5));
  });

  testWidgets('обратно бейдж гаснет, имя проявляется', (tester) async {
    await pumpTitle(tester);
    await tester.tap(find.byType(AnimatedBlurTitle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(progressOf(tester, 'Agysha'), 1.0);

    await tester.tap(find.byType(AnimatedBlurTitle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final badgeMid = progressOf(tester, 'CLASSIFIED');
    expect(badgeMid, greaterThan(0.0));
    expect(badgeMid, lessThan(1.0));
    expect(progressOf(tester, 'Agysha'), 1.0);
    expectNoMix(tester);

    await tester.pump(const Duration(milliseconds: 900));
    expect(progressOf(tester, 'Agysha'), 0.0);
    expect(progressOf(tester, 'CLASSIFIED'), 0.0);
  });

  testWidgets('возвращающееся имя замедляется перед последним кадром', (
    tester,
  ) async {
    await pumpTitle(tester);
    final title = find.byType(AnimatedBlurTitle);
    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final earlier = progressOf(tester, 'Agysha');
    await tester.pump(const Duration(milliseconds: 20));
    final later = progressOf(tester, 'Agysha');
    await tester.pump(const Duration(milliseconds: 20));
    expect(progressOf(tester, 'Agysha'), 0.0);
    expect(later, greaterThan(0.0));
    expect(later, lessThan((earlier - later) * 0.75));
  });

  testWidgets('частые тапы не смешивают имя и CLASSIFIED', (tester) async {
    await pumpTitle(tester);
    // Шесть тапов подряд в разных фазах: смена цели на лету не должна
    // оставлять два слоя видимыми одновременно.
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.byType(AnimatedBlurTitle));
      await tester.pump(const Duration(milliseconds: 137));
      expectNoMix(tester);
    }
    await tester.pump(const Duration(milliseconds: 900));
    expectNoMix(tester);
    // Чётное число тапов из видимого имени — снова имя.
    expect(progressOf(tester, 'Agysha'), 0.0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ранний разворот сохраняет темп и не пересобирает глифы', (
    tester,
  ) async {
    await pumpTitle(tester);
    final title = find.byType(AnimatedBlurTitle);
    final name = find.byKey(const ValueKey('classified_name_typing'));
    final badge = find.byKey(const ValueKey('classified_badge_typing'));
    final nameRect = tester.getRect(name);
    final badgeRect = tester.getRect(badge);
    final nameSize = tester.getSize(name);
    final badgeSize = tester.getSize(badge);
    final hold = await tester.startGesture(tester.getCenter(title));
    await tester.pump(const Duration(milliseconds: 350));
    expect(progressOf(tester, 'Agysha'), 0.0);
    expect(find.byKey(const ValueKey('home_title_press_trace')), findsNothing);
    expect(find.byKey(const ValueKey('classified_scan_clip')), findsNothing);
    await hold.cancel();
    final nameBefore = tester.widget<FadeTransition>(name);
    final badgeBefore = tester.widget<FadeTransition>(badge);

    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 105));
    expect(progressOf(tester, 'Agysha'), closeTo(0.146, 0.01));
    // The press now scales both layers together, without laying them out again.
    expect(tester.getSize(name), nameSize);
    expect(tester.getSize(badge), badgeSize);
    final ratio = tester.getRect(name).width / nameRect.width;
    expect(ratio, inExclusiveRange(.93, 1));
    expect(tester.getRect(badge).width / badgeRect.width, closeTo(ratio, .001));
    expect(tester.widget<FadeTransition>(name), same(nameBefore));
    expect(tester.widget<FadeTransition>(badge), same(badgeBefore));

    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 27));
    expect(progressOf(tester, 'Agysha'), closeTo(0.039, 0.012));
    await tester.pump(const Duration(milliseconds: 29));
    expect(progressOf(tester, 'Agysha'), 0.0);
    expect(progressOf(tester, 'CLASSIFIED'), 0.0);
    expectNoMix(tester);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.getRect(name), nameRect);
    expect(tester.getRect(badge), badgeRect);
  });

  testWidgets('обратный переход не будит скрытый слой на каждом кадре', (
    tester,
  ) async {
    globalPrefs.setBool('title_blurred', true);
    await pumpTitle(tester);
    final title = find.byType(AnimatedBlurTitle);
    final name = tester
        .widget<FadeTransition>(
          find.byKey(const ValueKey('classified_name_typing')),
        )
        .opacity;
    final badge = tester
        .widget<FadeTransition>(
          find.byKey(const ValueKey('classified_badge_typing')),
        )
        .opacity;
    var nameTicks = 0;
    var badgeTicks = 0;
    name.addListener(() => nameTicks++);
    badge.addListener(() => badgeTicks++);

    await tester.tap(title);
    await tester.pump();
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(nameTicks, 0);
    expect(badgeTicks, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 48));
    final lastBadgeTick = badgeTicks;
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expectNoMix(tester);
    }
    expect(badgeTicks, lastBadgeTick);
    expect(nameTicks, greaterThan(0));
    expect(name.value, 1);
    expect(badge.value, 0);
  });

  testWidgets('при «убрать анимации» переключение мгновенное', (tester) async {
    MotionPrefs.enabled.value = true;
    await pumpTitle(tester);
    final before = tester.getSize(find.byType(AnimatedBlurTitle));

    await tester.tap(find.byType(AnimatedBlurTitle));
    await tester.pump();

    expect(progressOf(tester, 'Agysha'), 1.0);
    expect(progressOf(tester, 'CLASSIFIED'), 1.0);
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

    testWidgets('смена имени не плодит второй кружок онлайна', (tester) async {
      await pumpTitle(tester);
      expect(find.byType(OnlineDot), findsOneWidget);
      final before = tester.getCenter(find.byType(OnlineDot));

      await tester.runAsync(() => ProfileService().setName('Classified'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // Старый и новый текст живут одновременно, но кружок и хвостик —
      // ОДИН слой: второй `_TitleWithDot` давал два кружка и «мусор».
      expect(find.byType(OnlineDot), findsOneWidget);
      final mid = tester.getCenter(find.byType(OnlineDot));
      expect(
        mid.dx,
        greaterThan(before.dx),
        reason: 'кружок едет, а не прыгает',
      );

      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(OnlineDot), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('смена имени «Classified» — фейд без масштаба', (tester) async {
      await pumpTitle(tester);
      // Настоящий файловый I/O внутри fake-async висит — выносим в runAsync.
      await tester.runAsync(() => ProfileService().setName('Classified'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      final typed = find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == 'Classified',
      );
      // Масштаб заставлял GPU фильтровать глифы — при смене имени заголовок
      // расплывался. Теперь только прозрачность.
      expect(
        find.ancestor(of: typed, matching: find.byType(ScaleTransition)),
        findsNothing,
      );
      expect(typed, findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600));
      expect(typed, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('старое имя гаснет до появления нового', (tester) async {
      await pumpTitle(tester);

      double opacityOf(String text) {
        final typed = find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == text,
        );
        if (typed.evaluate().isEmpty) return 0;
        double? opacity;
        typed.evaluate().first.visitAncestorElements((element) {
          final widget = element.widget;
          if (widget is FadeTransition &&
              widget.key != const ValueKey('classified_name_typing')) {
            opacity = widget.opacity.value;
            return false;
          }
          return true;
        });
        return opacity ?? 0;
      }

      await tester.runAsync(() => ProfileService().setName('Classified'));
      await tester.pump();
      // Первая половина перехода: старый текст уже гаснет, новый ещё не
      // начал проявляться. Раньше оба были видны одновременно — это и
      // читалось мусором.
      await tester.pump(const Duration(milliseconds: 120));
      expect(opacityOf('Я'), greaterThan(0.01));
      expect(opacityOf('Classified'), lessThan(0.01));

      // Вторая половина: старый уже погас, новый проявляется.
      await tester.pump(const Duration(milliseconds: 300));
      expect(opacityOf('Я'), lessThan(0.01));
      expect(opacityOf('Classified'), greaterThan(0.01));

      await tester.pump(const Duration(milliseconds: 400));
      expect(opacityOf('Classified'), greaterThan(0.99));
      expect(tester.takeException(), isNull);
    });
  });
}
