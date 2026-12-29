import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/models/alarm.dart';
import 'package:agysha/screens/alarms_screen.dart';
import 'package:agysha/services/alarm_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/timer_service.dart';
import 'package:agysha/widgets/volumetric_switch.dart';

/// Регресс на «плашки будильников не уже по бокам».
///
/// Владелец просил сузить карточки именно слева и справа. Раньше в
/// `ReorderableListView` стоял общий отступ страницы 16 — карточки тянулись
/// почти от края до края. Теперь по 26 с каждой стороны, как у карточки
/// звука в редакторе будильника.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 21));
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_alarm_inset');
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

    final alarms = AlarmService();
    await alarms.load();
    for (final id in alarms.alarms.map((Alarm a) => a.id).toList()) {
      await alarms.remove(id);
    }
    await alarms.add(
      Alarm(
        id: 'a1',
        time: TimeOfDay(hour: 7, minute: 0),
        label: 'Длинная подпись будильника занимает всю доступную строку',
        repeatDays: const [1, 2, 3],
      ),
    );

    final timers = TimerService();
    await timers.load();
    for (final t in timers.timers.toList()) {
      await timers.remove(t.id);
    }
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

  testWidgets('карточка будильника уже экрана на 26 с каждой стороны', (
    tester,
  ) async {
    // Ширина 800, а не 420: тестовый шрифт (Ahem) вдвое шире настоящего, и
    // строка «следующий будильник» в тесной ширине переполняет Row — к
    // боковым отступам карточки это отношения не имеет.
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: const MaterialApp(home: Scaffold(body: AlarmsScreen())),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final card = find.byKey(const ValueKey('item_alarm_a1'));
    expect(card, findsOneWidget);

    final rect = tester.getRect(card);
    expect(
      rect.left,
      greaterThanOrEqualTo(26.0),
      reason: 'слева карточка прижата к краю экрана',
    );
    expect(
      800.0 - rect.right,
      greaterThanOrEqualTo(26.0),
      reason: 'справа карточка прижата к краю экрана',
    );
    expect(
      rect.width,
      closeTo(800.0 - 52.0, 0.6),
      reason: 'ширина карточки должна быть экран минус отступы по бокам',
    );

    final label = find.descendant(
      of: card,
      matching: find.text(
        'Длинная подпись будильника занимает всю доступную строку',
      ),
    );
    final testIcon = find.descendant(
      of: card,
      matching: find.byIcon(Icons.notifications_active_outlined),
    );
    final labelRect = tester.getRect(label);
    final iconRect = tester.getRect(testIcon);
    expect(labelRect.width, greaterThan(rect.width - 30));
    expect(iconRect.width, 15);
    expect(iconRect.right, greaterThan(rect.right - 30));
    expect(iconRect.bottom, lessThanOrEqualTo(labelRect.top));
    final alarmSwitch = find.descendant(
      of: card,
      matching: find.byType(VolumetricSwitch),
    );
    final switchSlot = find.ancestor(
      of: alarmSwitch,
      matching: find.byWidgetPredicate((w) => w is SizedBox && w.width == 56),
    );
    final slotRect = tester.getRect(switchSlot);
    final track = tester.getRect(alarmSwitch);
    final time = tester.getRect(
      find.descendant(of: card, matching: find.text('07:00')),
    );
    expect(time.left - track.right, inInclusiveRange(0, 12));
    expect(track.center.dy, inInclusiveRange(time.top, time.bottom));
    expect(track.width, closeTo(48.6, 0.1));
    expect(track.left - slotRect.left, greaterThan(3));
    expect(slotRect.right - track.right, greaterThan(3));

    final thumb = find.descendant(
      of: alarmSwitch,
      matching: find.byType(AnimatedContainer),
    );
    final gesture = await tester.startGesture(track.center);
    await tester.pump(const Duration(milliseconds: 150));
    expect(track.contains(tester.getRect(thumb).topLeft), isTrue);
    expect(track.contains(tester.getRect(thumb).bottomRight), isTrue);
    await gesture.cancel();
    expect(tester.takeException(), isNull);
  });
}
