// Генератор скриншотов для каталогов приложений (F-Droid / IzzyOnDroid).
//
// Зачем отдельный прогон, а не ручной `adb screencap`: снимки должны быть
// воспроизводимы и без личных данных — один и тот же набор демо-записей,
// одна тема, один размер. Скрипт монтирует РЕАЛЬНЫЕ экраны приложения в
// настоящей теме (lib/theme/app_theme.dart), поэтому каталог не расходится
// с видом приложения.
//
// Запуск (нужен Flutter SDK и настоящие шрифты — см. docs/MAINTENANCE.md):
//   flutter test tool/screenshots/render_screenshots.dart
// PNG кладутся в fastlane/metadata/android/<локаль>/images/phoneScreenshots/
// (F-Droid/IzzyOnDroid).
//
// Файл лежит вне test/, поэтому обычный `flutter test` его не подхватывает.
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/alarm.dart';
import 'package:agysha/models/habit.dart';
import 'package:agysha/models/task.dart';
import 'package:agysha/models/wake_task.dart';
import 'package:agysha/screens/home_screen.dart';
import 'package:agysha/screens/stats_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/completion_log_service.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/services/timer_service.dart';
import 'package:agysha/theme/app_theme.dart';

const _storeLocale = String.fromEnvironment(
  'AGYSHA_SCREENSHOT_LOCALE',
  defaultValue: 'ru',
);

const _storeLanguage = _storeLocale == 'en-US' ? 'en' : _storeLocale;

String _demo(String ru, String en, String fr) => switch (_storeLanguage) {
  'en' => en,
  'fr' => fr,
  _ => ru,
};

/// Демо-набор: осмысленные данные, без личных записей.
Future<void> _seed() async {
  final alarms = AlarmService();
  for (final a in alarms.alarms.toList()) {
    await alarms.remove(a.id);
  }
  await alarms.add(
    Alarm(
      id: 'demo1',
      time: const TimeOfDay(hour: 6, minute: 30),
      label: _demo('Утренний подъём', 'Wake up', 'Réveil'),
      repeatDays: const [1, 2, 3, 4, 5],
      taskType: WakeUpTask.math,
    ),
  );
  await alarms.add(
    Alarm(
      id: 'demo2',
      time: const TimeOfDay(hour: 7, minute: 0),
      label: _demo('Суббота — пробежка', 'Saturday run', 'Course du samedi'),
      repeatDays: const [6],
      enabled: false,
    ),
  );
  await alarms.add(
    Alarm(
      id: 'demo3',
      time: const TimeOfDay(hour: 22, minute: 45),
      label: _demo('Отбой', 'Bedtime', 'Coucher'),
      repeatDays: const [0, 1, 2, 3, 4, 5, 6],
    ),
  );

  final habits = HabitService();
  for (final h in habits.habits.toList()) {
    await habits.remove(h.id);
  }
  const demoHabits = <List<Object>>[
    ['Чтение 20 минут', 14, 57856],
    ['Зарядка', 9, 58611],
    ['Стакан воды утром', 32, 57442],
    ['Дневник', 5, 57758],
    ['Прогулка 8000 шагов', 21, 58378],
  ];
  for (var i = 0; i < demoHabits.length; i++) {
    final d = demoHabits[i];
    await habits.add(
      Habit(
        id: 'demo-h$i',
        name: d[0] as String,
        streak: d[1] as int,
        iconCodePoint: d[2] as int,
        doneToday: i < 3,
        activeDays: const [0, 1, 2, 3, 4, 5, 6],
        pinned: i == 0,
      ),
    );
  }

  final tasks = TaskService();
  for (final t in tasks.tasks.toList()) {
    await tasks.remove(t.id);
  }
  await tasks.add(
    Task(
      id: 'demo-t1',
      title: _demo('Оплатить интернет', 'Pay internet bill', 'Payer Internet'),
      priority: 2,
      dueAt: DateTime.now(),
      iconCodePoint: 58830,
    ),
  );
  await tasks.add(
    Task(
      id: 'demo-t2',
      title: _demo(
        'Купить продукты на неделю',
        'Buy groceries for the week',
        'Courses de la semaine',
      ),
      priority: 1,
      category: _demo('Дом', 'Home', 'Maison'),
      iconCodePoint: 57413,
    ),
  );
  await tasks.add(
    Task(
      id: 'demo-t3',
      title: _demo(
        'Позвонить в сервис',
        'Call the repair shop',
        'Appeler l’atelier',
      ),
      done: true,
      priority: 0,
      iconCodePoint: 57536,
    ),
  );
  await tasks.add(
    Task(
      id: 'demo-t4',
      title: _demo(
        'Забрать посылку',
        'Pick up the parcel',
        'Récupérer le colis',
      ),
      priority: 0,
      estimateMinutes: 30,
      iconCodePoint: 57889,
    ),
  );
}

/// Ищет шрифты Roboto в кеше pub: пакет shared_preferences таскает их
/// внутри devtools-расширения. Путь берём из PUB_CACHE/HOME, а не хардкодом,
/// иначе скрипт работает только на машине автора.
String? _findRobotoInPubCache() {
  final pubCache =
      Platform.environment['PUB_CACHE'] ??
      (Platform.environment['HOME'] == null
          ? null
          : '${Platform.environment['HOME']}/.pub-cache');
  if (pubCache == null) return null;
  final hosted = Directory('$pubCache/hosted/pub.dev');
  if (!hosted.existsSync()) return null;
  for (final entry in hosted.listSync()) {
    if (entry is! Directory) continue;
    final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (!name.startsWith('shared_preferences-')) continue;
    final fonts =
        '${entry.path}/extension/devtools/build/assets/packages/devtools_app_shared/fonts/Roboto';
    if (Directory(fonts).existsSync()) return fonts;
  }
  return null;
}

Future<void> _loadFonts() async {
  final robotoRoot = _findRobotoInPubCache();
  const dejavuRoot = '/usr/share/fonts/truetype/dejavu';
  final useRoboto = robotoRoot != null;
  final regular = useRoboto
      ? '$robotoRoot/Roboto-Regular.ttf'
      : '$dejavuRoot/DejaVuSans.ttf';
  final bold = useRoboto
      ? '$robotoRoot/Roboto-Bold.ttf'
      : '$dejavuRoot/DejaVuSans-Bold.ttf';

  // Один и тот же набор под несколькими именами: обычная тема берёт
  // системный Roboto, а WideDashController — 'RobotoDash'.
  for (final family in const ['Roboto', 'RobotoDash']) {
    final loader = FontLoader(family)
      ..addFont(
        File(regular).readAsBytes().then((b) => ByteData.view(b.buffer)),
      )
      ..addFont(File(bold).readAsBytes().then((b) => ByteData.view(b.buffer)));
    await loader.load();
  }
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    final materialPath =
        '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    final material = File(materialPath);
    if (material.existsSync()) {
      await (FontLoader(
        'MaterialIcons',
      )..addFont(material.readAsBytes().then(ByteData.sublistView))).load();
    }
  }
}

void main() {
  if (!const {'ru', 'en-US', 'fr'}.contains(_storeLocale)) {
    throw ArgumentError('Unsupported store locale: $_storeLocale');
  }
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    SharedPreferences.setMockInitialValues(<String, Object>{
      'welcome_dismissed': true,
      'popup_warning_shown': true,
      'last_home_tab': 0,
    });
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_shots');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async {
            if (call.method == 'getApplicationDocumentsDirectory') {
              return tmpDir.path;
            }
            return null;
          },
        );
    await AlarmService().load();
    await TimerService().load();
    await HabitService().load();
    await TaskService().load();
    await CompletionLogService().load();
    await _seed();
  });

  tearDown(() {
    try {
      tmpDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> render(WidgetTester tester, String name, Widget child) async {
    final key = GlobalKey();
    // Точная светлая тема приложения по умолчанию (lib/main.dart), а не
    // fromSeed: витрина обязана совпадать с тем, что видит пользователь.
    const scheme = ColorScheme.light(
      primary: Color(0xFF6750A4),
      onPrimary: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFFEADDFF),
      onPrimaryContainer: Color(0xFF21005D),
      secondary: Color(0xFF625B71),
      onSecondary: Color(0xFFFFFFFF),
      secondaryContainer: Color(0xFFE8DEF8),
      onSecondaryContainer: Color(0xFF1D192B),
      surface: Color(0xFFFEF7FF),
      onSurface: Color(0xFF1D1B20),
      onSurfaceVariant: Color(0xFF49454F),
      outline: Color(0xFF79747E),
      outlineVariant: Color(0xFFCAC4D0),
      surfaceContainerHighest: Color(0xFFE7E0EC),
    );
    final theme = buildAgyshaTheme(scheme, isDark: false, isGrokStyle: false);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale(_storeLanguage),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: RepaintBoundary(key: key, child: child),
        ),
      ),
    );
    // Дискретные кадры вместо pumpAndSettle: в приложении есть вечные петли,
    // pumpAndSettle на них зависает.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 600));
    // Let real file reads finish before freezing the listing to a PNG.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump(const Duration(milliseconds: 400));
    if (name == 'alarms') {
      expect(
        find.text(_demo('Утренний подъём', 'Wake up', 'Réveil')),
        findsOneWidget,
      );
    }

    late final ui.Image image;
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      image = await boundary.toImage(pixelRatio: 3.0);
    });
    final bytes = await tester.runAsync(() async {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    });
    final fastlane = Directory(
      'fastlane/metadata/android/$_storeLocale/images/phoneScreenshots',
    );
    if (fastlane.existsSync()) {
      File('${fastlane.path}/$name.png').writeAsBytesSync(bytes!);
    }
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
  }

  // HomeScreen стартует в разделе из 'last_home_tab', поэтому индекс
  // ставим в настройках, а не в sectionCurrentIndex.
  testWidgets('будильники', (tester) async {
    await tester.runAsync(_loadFonts);
    phone(tester);
    await globalPrefs.setInt('last_home_tab', 0);
    await render(tester, 'alarms', const HomeScreen());
  });

  testWidgets('привычки', (tester) async {
    await tester.runAsync(_loadFonts);
    phone(tester);
    await globalPrefs.setInt('last_home_tab', 1);
    await render(tester, 'habits', const HomeScreen());
  });

  testWidgets('задачи', (tester) async {
    await tester.runAsync(_loadFonts);
    phone(tester);
    await globalPrefs.setInt('last_home_tab', 2);
    await render(tester, 'tasks', const HomeScreen());
  });

  testWidgets('статистика', (tester) async {
    await tester.runAsync(_loadFonts);
    phone(tester);
    await render(tester, 'stats', const RealityCheckStatsScreen());
  });
}
