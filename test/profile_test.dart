import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/habit.dart';
import 'package:agysha/models/task.dart';
import 'package:agysha/screens/profile_screen.dart';
import 'package:agysha/services/habit_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/profile_service.dart';
import 'package:agysha/services/task_service.dart';
import 'package:agysha/widgets/animated_blur_title.dart';
import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:agysha/widgets/online_dot.dart';
import 'package:agysha/widgets/profile_avatar.dart';
import 'package:agysha/widgets/smooth_typing.dart';

/// Профиль «Agysha-юзера»: имя, аватарка, онлайн-статус, рейтинг, музыка
/// и события. Данные — локальные, поэтому тесты работают с реальным
/// хранилищем во временной папке, без моков сервиса.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    tmpDir = await Directory.systemTemp.createTemp('agysha_profile');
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
    // Профиль читается здесь, в настоящей async-зоне: внутри testWidgets
    // (fake-async) реальный файловый I/O виснет — см. docs/MAINTENANCE.md.
    await ProfileService().load();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  test('имя, аватарка и друзья переживают перезагрузку профиля', () async {
    final svc = ProfileService();
    await svc.load();
    await svc.setName('Агыша');
    await svc.setAvatarIndex(5);
    await svc.addFriend(name: 'Гончар', colorIndex: 2, score: 42);

    // Свежий разбор файла: значения должны прийти с диска, а не из памяти.
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 7));
    await svc.load();

    expect(svc.name, 'Агыша');
    expect(svc.avatarIndex, 5);
    expect(svc.friends.length, 1);
    expect(svc.friends.first.name, 'Гончар');
    expect(svc.friends.first.score, 42);
  });

  test('онлайн-статус сохраняется отдельно и переживает перезапуск', () async {
    final svc = ProfileService();
    await svc.load();
    expect(svc.online, isFalse);

    await svc.setOnline(true);
    expect(svc.online, isTrue);

    // Онлайн лежит в prefs, а не в файле профиля: читаем заново тем же
    // способом, каким его увидит шапка после перезапуска.
    expect(globalPrefs.getBool('profile_online'), isTrue);
  });

  test(
    'рейтинг сортирует себя по очкам и считает свой счёт из активности',
    () async {
      // Реальная активность: привычка со стриком 10 и выполненная задача.
      await HabitService().load();
      for (final h in HabitService().habits.toList()) {
        await HabitService().remove(h.id);
      }
      await HabitService().add(
        Habit(
          id: 'h1',
          name: 'Зарядка',
          iconCodePoint: 57690,
          activeDays: const [1, 2, 3, 4, 5, 6, 7],
          streak: 10,
          // Живой стрик: отметка сегодня. Без даты `streak: 10` — это ровно
          // «мёртвые данные», которые сервис честно обнуляет при добавлении
          // (см. тест «осиротевший стрик»), и очков за них быть не должно.
          doneToday: true,
          lastDoneDate: HabitService.mskToday(),
        ),
      );
      await TaskService().load();
      for (final t in TaskService().tasks.toList()) {
        await TaskService().remove(t.id);
      }
      await TaskService().add(Task(id: 't1', title: 'Дело', done: true));

      final svc = ProfileService();
      await svc.load();
      await svc.setName('Я');
      await svc.addFriend(name: 'Слабак', colorIndex: 1, score: 1);

      final board = svc.leaderboard();
      expect(board.first.id, 'me', reason: 'свой счёт должен быть выше');
      expect(svc.localScore(), greaterThanOrEqualTo(11));
      expect(board.last.name, 'Слабак');
    },
  );

  testWidgets('кружок онлайна справа от последней буквы и открывает профиль', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            title: AnimatedBlurTitle(onOnlineTap: () => opened = true),
          ),
        ),
      ),
    );

    // Новогодней шапки больше нет — остаётся только кружок онлайна.
    expect(find.byType(OnlineDot), findsOneWidget);
    expect(find.textContaining('🎅'), findsNothing);

    // Кружок — справа от заголовка и ВЫШЕ его середины: он «растёт» от
    // последней буквы, но поднят над строкой, чтобы не налезать на букву.
    final dotCenter = tester.getCenter(find.byType(OnlineDot));
    final titleCenter = tester.getCenter(
      find.byWidgetPredicate((w) => w is Text && w.data == 'Agysha'),
    );
    expect(
      (dotCenter.dy - titleCenter.dy).abs(),
      lessThan(8),
      reason: 'кружок должен быть примерно на середине высоты заголовка',
    );
    expect(
      dotCenter.dx,
      greaterThan(titleCenter.dx),
      reason: 'кружок должен быть справа от заголовка',
    );

    await tester.tap(find.byType(OnlineDot));
    await tester.pump();
    expect(opened, isTrue, reason: 'тап по кружку должен открывать профиль');
  });

  group('шапка с именем юзера', () {
    // Имя ставим в setUp (реальная async-зона), а не внутри testWidgets:
    // запись профиля — файловый I/O, а он в fake-async виснет (см. docs/MAINTENANCE.md).
    setUp(() async {
      await ProfileService().load();
      await ProfileService().setName('Гончар');
    });
    tearDown(() async {
      await ProfileService().setName('');
    });

    testWidgets('в шапке вместо «Agysha» показывается имя юзера', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: AnimatedBlurTitle(onOnlineTap: () {})),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byWidgetPredicate((w) => w is Text && w.data == 'Гончар'),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data == 'Agysha'),
        findsNothing,
      );
      // Кружок онлайна остаётся — он висит над последней буквой имени.
      expect(find.byType(OnlineDot), findsOneWidget);
      const nickname = 'Lara Pond🏷️';
      await tester.runAsync(() async {
        await ProfileService().setName(nickname);
      });
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 104,
              height: 56,
              child: AnimatedBlurTitle(onOnlineTap: () => opened = true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(nickname), findsOneWidget);
      final dot = find.byType(OnlineDot);
      expect(tester.getRect(dot).width, closeTo(OnlineDot.tapTarget, .01));
      expect(tester.getRect(dot).right, lessThanOrEqualTo(104.01));
      await tester.tap(dot);
      expect(opened, isTrue);
    });
  });

  test('короткое имя обрезается до 10 символов', () async {
    final svc = ProfileService();
    await svc.load();
    await svc.setName('ОченьДлинноеИмя');
    expect(svc.name, 'ОченьДлинн');
    expect(svc.name.length, ProfileService.maxNameLength);
    await svc.setName('Lara Pond🏷️!');
    expect(svc.name, 'Lara Pond🏷️');
    await svc.load();
    expect(svc.name, 'Lara Pond🏷️');
    await svc.setName('123456789👩‍💻a');
    expect(svc.name, '123456789👩‍💻');

    // Пробелы по краям снимаются, внутри — сохраняются.
    await svc.setName('  Гончар  ');
    expect(svc.name, 'Гончар');
  });

  testWidgets('аватарка меняет цвет по индексу, вариантов достаточно', (
    tester,
  ) async {
    expect(profileAvatarVariants.length, greaterThan(20));
    expect(profileAvatarColors(0), isNot(equals(profileAvatarColors(1))));
    // Индекс не должен выходить за границы списка.
    expect(profileAvatarColors(profileAvatarVariants.length + 3), isNotEmpty);
  });

  testWidgets('экран профиля показывает все блоки', (tester) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Профиль'), findsOneWidget);
    expect(find.text('Короткое имя'), findsOneWidget);
    expect(find.text('Онлайн-статус'), findsNothing);
    expect(find.text('Твоя музыка'), findsOneWidget);

    // Остальные блоки ниже сгиба — доскролливаем, а не притворяемся, что
    // они на первом экране.
    // Внутри профиля есть и горизонтальная лента артефактов, поэтому
    // берём именно вертикальный список экрана — первый ListView.
    // Check each section while it is visible. The final event's subtitle
    // can push the earlier ranking out of the lazy list's cache.
    await tester.dragUntilVisible(
      find.text('Рейтинг'),
      find.byType(ListView).first,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(find.text('Рейтинг'), findsOneWidget);
    expect(find.text('Я'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('События'),
      find.byType(ListView).first,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(find.text('События'), findsOneWidget);
    final roulette = find.text('Рулетка насмерть');
    await tester.ensureVisible(roulette);
    await tester.pumpAndSettle();
    await tester.tap(roulette);
    await tester.pump(const Duration(milliseconds: 200));
    expect(roulette, findsOneWidget);
    expect(find.text('В ожидании'), findsOneWidget);
    expect(find.text('Неизвестная сингулярность против человека'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('События'), findsOneWidget);
  });

  test('имя можно сохранить и оно появляется в шапке профиля', () async {
    await ProfileService().setName('Агыша');
    expect(ProfileService().displayName, 'Агыша');
  });

  testWidgets('без имени в шапке профиля показан «Аноним», а кружок — слева', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    // Профиль в setUp уже пустой (временная папка) — имя не задаём: запись
    // профиля делает файловый I/O, а он в fake-async виснет (см. docs/MAINTENANCE.md).
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Пустое имя в шапке подписано «Аноним»; приглашение «Как вас звать?»
    // живёт в поле ввода (подсказка hint), а не на месте имени.
    expect(find.text('Аноним'), findsOneWidget);
    expect(find.text('Как вас звать?'), findsWidgets);
    final dotCenter = tester.getCenter(find.byType(OnlineDot));
    final nameCenter = tester.getCenter(find.text('Аноним'));
    expect(
      dotCenter.dx,
      lessThan(nameCenter.dx),
      reason: 'кружок должен быть слева от имени',
    );
    // Поле короткого имени — с плавными буквами, как остальные поля.
    // (`SmoothTyping` теперь есть и в очках рейтинга, поэтому «ровно один»
    // больше не утверждение — важно, что поле имени им обёрнуто.)
    final nameField = find.byType(TextField).first;
    expect(
      find.ancestor(of: nameField, matching: find.byType(SmoothTyping)),
      findsOneWidget,
    );

    // The profile uses the real scroll controller, not an idle ticker.
    expect(statusDropFlow(74), closeTo(1, .00001));
    expect(statusDropFlow(222), closeTo(1, .00001));
    for (final seam in [-148.0, 0.0, 148.0, 296.0]) {
      expect(statusDropFlow(seam), closeTo(0, .00001));
      expect(statusDropFlow(seam - .01),
          closeTo(statusDropFlow(seam + .01), .00001));
    }
    final scroll = tester.widget<ListView>(find.byType(ListView).first)
        .controller!;
    final avatar = find.byType(ProfileAvatar).first;
    final avatarY = tester.getCenter(avatar).dy;
    scroll.jumpTo(72);
    await tester.pump();
    expect(tester.getCenter(avatar).dy - avatarY, greaterThan(-72));
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.getCenter(avatar).dy, closeTo(avatarY, .01));
  });

  testWidgets('очки друга набираются своей клавиатурой, а не системной', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await ProfileService().addFriend(
        name: 'Гончар',
        colorIndex: 1,
        score: 42,
      );
    });
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Гончар'),
      find.byType(ListView).first,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Гончар'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Очки'));
    await tester.pumpAndSettle();

    final scoreField = tester.widget<TextField>(
      find.byWidgetPredicate((w) => w is TextField && w.readOnly),
    );
    expect(scoreField.readOnly, isTrue);
    expect(find.byType(InlineKeyboardShelf), findsOneWidget);

    await tester.tap(
      find.byWidgetPredicate((w) => w is TextField && w.readOnly),
    );
    await tester.pumpAndSettle();
    // Своя панель остаётся в дереве и раскрыта; системный IME не поднимается
    // именно потому, что поле readOnly.
    expect(
      tester.widget<InlineKeyboardShelf>(find.byType(InlineKeyboardShelf)).open,
      isTrue,
    );
  });

  testWidgets('тап по кружку в профиле переключает онлайн-статус', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await ProfileService().setOnline(false);
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(ProfileService().online, isFalse);

    await tester.tap(find.byType(OnlineDot));
    await tester.pumpAndSettle();
    expect(ProfileService().online, isTrue);

    await ProfileService().setOnline(false);
  });
}
