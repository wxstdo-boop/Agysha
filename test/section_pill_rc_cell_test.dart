import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/reality_check_service.dart';
import 'package:agysha/widgets/section_pill.dart';

/// Состав ячеек таблетки — РОВНО состав карусели.
///
/// Регресс, который здесь стережём: таблетка считала ячейки сама
/// (`sectionLabels`), а Home — по статическому флагу [sectionRcLeaving]. Флаг
/// переживал пересоздание Home (разблокировка ПИН, перезапуск), и получалось
/// 4 страницы при 3 ячейках: три живые подписи отжимались в три четверти
/// ширины («скукожились под четыре»), а тапы уезжали не в тот раздел.
/// Теперь состав публикует Home ([sectionCount]) — таблетка не может
/// разойтись с каруселью.
void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 9));
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
    tmpDir = await Directory.systemTemp.createTemp('agysha_rc_cell');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? tmpDir.path
              : null,
        );
    await RealityCheckService().load();
    RealityCheckService().setEnabled(false);
    // Запись состояния идёт в фоне: даём ей завершиться в настоящей
    // async-зоне, иначе она добьётся уже после теста и уронит прогон.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    sectionCurrentIndex.value = 0;
    sectionRailPage.value = 0;
    sectionDragPage.value = null;
    sectionRcLeaving.value = false;
    sectionCount.value = 3;
  });

  // Каталог не удаляем: `setEnabled` пишет файл в фоне, и удаление папки
  // роняло тест «после завершения» гонкой. Состояние проверок каждый тест
  // задаёт сам, файл в /tmp живёт до уборки системы.
  tearDown(() {
    sectionRcLeaving.value = false;
    sectionCount.value = 4;
  });

  Future<void> pumpPill(WidgetTester tester) async {
    await tester.pumpWidget(
      LocaleProvider(
        locale: const Locale('ru'),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                height: 54,
                child: const SectionPill(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  double rightEdgeOf(WidgetTester tester, String label) {
    final box = tester.renderObject<RenderBox>(find.text(label).first);
    return box.localToGlobal(Offset.zero).dx + box.size.width;
  }

  testWidgets('застрявший флаг «уезжает» не отжимает три живые подписи', (
    tester,
  ) async {
    await pumpPill(tester);
    final liveRight = rightEdgeOf(tester, 'Задачи');

    // Флаг «уезжает» остался поднятым, хотя проверки выключены и Home уже
    // снял четвёртую страницу (публикует 3 раздела).
    sectionRcLeaving.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.text('Проверки'),
      findsNothing,
      reason: 'ячеек столько же, сколько страниц: четвёртой быть не должно',
    );
    expect(
      rightEdgeOf(tester, 'Задачи'),
      closeTo(liveRight, 1.0),
      reason: 'живые подписи занимают всю ширину, а не три четверти',
    );
  });

  testWidgets('пока Home держит четвёртую страницу, ячейка гаснет на месте', (
    tester,
  ) async {
    await pumpPill(tester);
    final liveRight = rightEdgeOf(tester, 'Задачи');

    // Home начал отъезд: страницы ещё четыре, подпись «Проверки» гаснет.
    sectionRcLeaving.value = true;
    sectionCount.value = 4;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.text('Проверки'),
      findsWidgets,
      reason: 'во время затухания четвёртая ячейка ещё держит место',
    );

    // Home доехал до «Задач» и убрал страницу — ячейка исчезает.
    sectionRcLeaving.value = false;
    sectionCount.value = 3;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Проверки'), findsNothing);
    expect(rightEdgeOf(tester, 'Задачи'), closeTo(liveRight, 1.0));
  });

  testWidgets('пересоздание таблетки при трёх разделах сразу даёт три ячейки', (
    tester,
  ) async {
    // Новый Home: флаг чист, состав — три страницы. Первый же кадр таблетки
    // обязан быть верным, без «расправления» следующим кадром.
    sectionCount.value = 3;
    await pumpPill(tester);
    expect(find.text('Проверки'), findsNothing);
    expect(find.text('Будильники'), findsWidgets);
  });
}
