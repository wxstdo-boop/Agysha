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

/// Скрытие имени оставляет пустую шапку без изменения её геометрии.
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

  Future<void> pumpTitle(WidgetTester tester, {VoidCallback? onOnlineTap}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          appBar: AppBar(title: AnimatedBlurTitle(onOnlineTap: onOnlineTap ?? () {})),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('имя плавно сжимается и наклоняется целиком', (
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
      expect(pose().filterQuality, isNull);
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

  double opacityOf(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find.byKey(const ValueKey('classified_name_typing')),
      )
      .opacity
      .value;

  void expectNoBadge() {
    expect(find.text('CLASSIFIED'), findsNothing);
    expect(find.byKey(const ValueKey('classified_badge_typing')), findsNothing);
    expect(find.byKey(const ValueKey('classified_veil')), findsNothing);
  }

  testWidgets('имя плавно гаснет в пустоту и возвращается с того же места', (
    tester,
  ) async {
    await pumpTitle(tester);
    final title = find.byType(AnimatedBlurTitle);
    final before = tester.getRect(title);
    expect(opacityOf(tester), 1.0);
    expectNoBadge();

    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 105));
    final first = opacityOf(tester);
    expect(first, closeTo(0.854, 0.02));
    await tester.pump(const Duration(milliseconds: 105));
    expect(opacityOf(tester), closeTo(0.5, 0.02));
    await tester.pump(const Duration(milliseconds: 700));
    expect(opacityOf(tester), 0.0);
    expect(tester.getRect(title), before);
    expectNoBadge();

    await tester.tapAt(before.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 105));
    expect(opacityOf(tester), closeTo(0.146, 0.02));
    await tester.pump(const Duration(milliseconds: 105));
    expect(opacityOf(tester), closeTo(0.5, 0.02));
    expectNoBadge();

    await tester.pump(const Duration(milliseconds: 700));
    expect(opacityOf(tester), 1.0);
    expect(tester.getRect(title), before);
    expect(find.byType(ColorFiltered), findsNothing);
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
    await tester.pump(const Duration(milliseconds: 380));
    final earlier = 1 - opacityOf(tester);
    await tester.pump(const Duration(milliseconds: 20));
    final later = 1 - opacityOf(tester);
    await tester.pump(const Duration(milliseconds: 20));
    expect(opacityOf(tester), 1.0);
    expect(later, greaterThan(0.0));
    expect(later, lessThan((earlier - later) * 0.75));
  });

  testWidgets('частые тапы не показывают бейдж и возвращают имя', (
    tester,
  ) async {
    await pumpTitle(tester);
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.byType(AnimatedBlurTitle));
      await tester.pump(const Duration(milliseconds: 137));
      expectNoBadge();
    }
    await tester.pump(const Duration(milliseconds: 900));
    expectNoBadge();
    expect(opacityOf(tester), 1.0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ранний разворот сохраняет темп и не пересобирает глифы', (
    tester,
  ) async {
    await pumpTitle(tester);
    final title = find.byType(AnimatedBlurTitle);
    final name = find.byKey(const ValueKey('classified_name_typing'));
    final nameRect = tester.getRect(name);
    final nameSize = tester.getSize(name);
    final hold = await tester.startGesture(tester.getCenter(title));
    await tester.pump(const Duration(milliseconds: 350));
    expect(opacityOf(tester), 1.0);
    expect(find.byKey(const ValueKey('home_title_press_trace')), findsNothing);
    expect(find.byKey(const ValueKey('classified_scan_clip')), findsNothing);
    await hold.cancel();
    final nameBefore = tester.widget<FadeTransition>(name);

    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 105));
    expect(opacityOf(tester), closeTo(0.854, 0.02));
    expect(tester.getSize(name), nameSize);
    final ratio = tester.getRect(name).width / nameRect.width;
    expect(ratio, inExclusiveRange(.93, 1));
    expect(tester.widget<FadeTransition>(name), same(nameBefore));

    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(opacityOf(tester), closeTo(0.958, 0.02));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 450));
    expect(opacityOf(tester), 1.0);
    expect(tester.getRect(name), nameRect);
    expectNoBadge();
  });

  testWidgets('сохранённое скрытие пустое, кружок не перехватывает тап', (
    tester,
  ) async {
    globalPrefs.setBool('title_blurred', true);
    var onlineTaps = 0;
    await pumpTitle(tester, onOnlineTap: () => onlineTaps++);
    final title = find.byType(AnimatedBlurTitle);
    expect(opacityOf(tester), 0.0);
    expectNoBadge();
    final before = tester.getRect(title);

    // Invisible online-dot area belongs to the title tap, not the profile.
    await tester.tapAt(tester.getCenter(find.byType(OnlineDot)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(onlineTaps, 0);
    expect(opacityOf(tester), 1.0);
    expect(tester.getRect(title), before);
    expect(globalPrefs.getBool('title_blurred'), isFalse);

    await tester.tap(find.byType(OnlineDot));
    await tester.pump();
    expect(onlineTaps, 1);
    expect(opacityOf(tester), 1.0);
  });

  testWidgets('скрытое имя сохраняется при повторном монтаже шапки', (
    tester,
  ) async {
    await pumpTitle(tester);
    final title = find.byType(AnimatedBlurTitle);
    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(opacityOf(tester), 0.0);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpTitle(tester);
    expect(opacityOf(tester), 0.0);
    expectNoBadge();

    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(opacityOf(tester), 1.0);
  });

  testWidgets('при «убрать анимации» переключение мгновенное', (tester) async {
    MotionPrefs.enabled.value = true;
    await pumpTitle(tester);
    final before = tester.getSize(find.byType(AnimatedBlurTitle));

    await tester.tap(find.byType(AnimatedBlurTitle));
    await tester.pump();

    expect(opacityOf(tester), 0.0);
    expectNoBadge();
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

    testWidgets('шапка не схлопывается при скрытии имени', (tester) async {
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
