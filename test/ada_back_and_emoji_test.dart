import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/translations.dart';
import 'package:agysha/services/ada_emoji.dart';
import 'package:agysha/services/ai_guide_service.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ada_tap_ripple.dart';
import 'package:agysha/widgets/ai_guide.dart';
import 'package:agysha/widgets/inline_keyboard.dart';
import 'package:agysha/widgets/press_scale.dart';

/// Два регресса от владельца: «назад» сначала убирает клавиатуру Ады и лишь
/// потом закрывает окно, а Ада перестаёт ставить один и тот же смайлик.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('системный «назад»', () {
    test('при открытой клавиатуре убирает только клавиатуру', () {
      expect(
        adaBackStepFor(keyboardOpen: true, inputFocused: false),
        AdaBackStep.hideKeyboard,
      );
      // Курсор в поле, клавиатура свёрнута руками — «назад» всё равно
      // сначала снимает фокус, иначе системная клавиатура останется висеть.
      expect(
        adaBackStepFor(keyboardOpen: false, inputFocused: true),
        AdaBackStep.hideKeyboard,
      );
    });

    test('без клавиатуры закрывает окно', () {
      expect(
        adaBackStepFor(keyboardOpen: false, inputFocused: false),
        AdaBackStep.closeSheet,
      );
    });
  });

  group('эмодзи', () {
    test('разбирает смайлик с модификатором целиком', () {
      expect(adaEmojisIn('Привет ❤️ и 👨‍💻'), ['❤️', '👨‍💻']);
    });

    test('повтор из прошлых ответов заменяется родственником', () {
      expect(varyAdaEmoji('Держись 💛', ['💛']), isNot(contains('💛')));
      // Замена остаётся в той же смысловой группе: тепло не стало злостью.
      final out = varyAdaEmoji('Держись 💛', ['💛']);
      expect(kAdaEmojiGroups['тепло'], contains(adaEmojisIn(out).single));
    });

    test('новый смайлик остаётся как есть', () {
      const text = 'Отдыхай 🌿';
      expect(varyAdaEmoji(text, ['💛', '🔥']), text);
    });

    test('текст без эмодзи и пустая строка не меняются', () {
      expect(varyAdaEmoji('Просто текст', ['💛']), 'Просто текст');
      expect(varyAdaEmoji('', ['💛']), '');
    });

    test('маркеры списка и текст вокруг смайлика не портятся', () {
      final out = varyAdaEmoji('• попить воды 💛\n• лечь спать', ['💛']);
      expect(out, startsWith('• попить воды '));
      expect(out, endsWith('\n• лечь спать'));
      expect(out, isNot(contains('💛')));
    });

    test('в одном ответе два одинаковых меняются на разные', () {
      final out = varyAdaEmoji('💛 раз, 💛 два', ['💛']);
      final got = adaEmojisIn(out);
      expect(got, hasLength(2));
      expect(
        got.toSet(),
        hasLength(2),
        reason: 'два одинаковых подряд — снова шаблон',
      );
    });
  });

  _widgetBackTests();

  group('сервис помнит смайлики ответов', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await initPrefs();
    });

    test(
      'смайлик прошлого ответа не повторяется, история помнит замену',
      () async {
        await globalPrefs.setStringList('ai_recent_emoji', ['💛']);
        final out = AiGuideService.varyEmojiForTesting('Всё получится 💛');
        expect(out, isNot(contains('💛')));
        await Future<void>.delayed(Duration.zero);
        // Старый 💛 остаётся «недавним» ещё на несколько ответов, но в
        // конце списка теперь другой смайлик — именно его увидят дальше.
        final recent = AiGuideService.recentEmojisForTesting();
        expect(recent, isNotEmpty);
        expect(recent.last, isNot('💛'));
      },
    );

    test('список не растёт бесконечно', () async {
      await globalPrefs.setStringList(
        'ai_recent_emoji',
        List<String>.generate(20, (i) => ['💛', '🌿'][i % 2]),
      );
      AiGuideService.varyEmojiForTesting('Готово ✅');
      await Future<void>.delayed(Duration.zero);
      expect(
        AiGuideService.recentEmojisForTesting().length,
        lessThanOrEqualTo(12),
      );
    });
  });
}

/// Живая проверка на настоящем листе: «назад» сначала закрывает клавиатуру
/// Ады, лист остаётся; следующий «назад» закрывает сам лист.
void _widgetBackTests() {
  testWidgets('назад: клавиатура, потом лист', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
    // Телефонный экран: чат Ады рисуется под высоту устройства, на
    // тестовых 800×600 верхний блок не помещался и давал overflow.
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () => showAiGuideChat(ctx),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(InlineKeyboardHandle), findsNothing);
    expect(find.byType(InlineKeyboard), findsNothing);
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    expect(find.byType(InlineKeyboardShelf), findsOneWidget);
    expect(
      tester.widget<InlineKeyboardShelf>(find.byType(InlineKeyboardShelf)).open,
      isTrue,
    );

    // У Ады свой отклик на касание и общая геометрия клавиш с формой друга.
    expect(find.byType(AdaTapRipple), findsOneWidget);
    expect(
      tester.widget<InlineKeyboard>(find.byType(InlineKeyboard)).keyHeight,
      46,
      reason: 'высота клавиш совпадает с формой добавления друга',
    );
    expect(
      tester.widget<Text>(find.text('а')).style?.fontSize,
      26,
      reason: 'буквы клавиатуры Ады крупные',
    );
    final cap = tester.getRect(
      find
          .ancestor(of: find.text('а'), matching: find.byType(PressScale))
          .first,
    );
    expect(
      cap.height,
      54,
      reason: 'клавиша 46 и отступы по 4 сверху и снизу',
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      find.byType(InlineKeyboardShelf),
      findsOneWidget,
      reason: 'первый «назад» не должен закрывать окно Ады',
    );
    expect(
      tester.widget<InlineKeyboardShelf>(find.byType(InlineKeyboardShelf)).open,
      isFalse,
      reason: 'первый «назад» убирает клавиатуру',
    );

    final window = find.byKey(const ValueKey('ada_chat_fold_sheet'));
    final handle = find.byKey(const ValueKey('ada_chat_fold_handle'));
    final content = find.byKey(const ValueKey('ada_chat_fold_content'));
    final opened = tester.getRect(window);
    final fullContent = tester.getRect(content);
    void expectStableContent() {
      final current = tester.getRect(content);
      expect(current.left, closeTo(fullContent.left, 0.1));
      expect(current.top, closeTo(fullContent.top, 0.1));
      expect(current.width, closeTo(fullContent.width, 0.1));
      expect(current.height, closeTo(fullContent.height, 0.1));
    }

    final finger = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(tester.getRect(window).width, lessThan(opened.width - 8));
    expect(tester.getRect(window).top, greaterThan(opened.top + 4));
    expectStableContent();
    await finger.moveBy(const Offset(0, 50));
    await tester.pump(const Duration(milliseconds: 16));
    await finger.moveBy(const Offset(0, 100));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final dragged = tester.getRect(window);
    expect(dragged.top, greaterThan(opened.top + 10));
    expect(dragged.height, lessThan(opened.height - 10));
    expectStableContent();
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(window).dy, closeTo(opened.top, 1));

    Future<Object?> edge(String method, [double? progress]) async {
      const codec = StandardMethodCodec();
      Object? result;
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            SystemChannels.backGesture.name,
            codec.encodeMethodCall(
              MethodCall(
                method,
                progress == null
                    ? null
                    : {
                        'progress': progress,
                        'swipeEdge': 0,
                        'touchOffset': [1.0, 360.0],
                      },
              ),
            ),
            (data) {
              if (data != null) result = codec.decodeEnvelope(data);
            },
          );
      return result;
    }

    expect(await edge('startBackGesture', 0), isTrue);
    await edge('updateBackGestureProgress', 0.55);
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final edgeFrame = tester.getRect(window);
    expect(edgeFrame.top, greaterThan(opened.top + 20));
    expect(edgeFrame.width, lessThan(opened.width - 10));
    expectStableContent();
    await edge('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(window).dy, closeTo(opened.top, 1));
    expect(tester.getRect(window).width, closeTo(opened.width, 1));

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 210));
    expect(find.byType(InlineKeyboardShelf), findsOneWidget);
    expect(tester.getTopLeft(window).dy, greaterThan(opened.top));
    expect(tester.getRect(window).width, lessThan(opened.width - 12));
    expectStableContent();
    expect(tester.takeException(), isNull);
    // Повторный «назад» во время складывания не запускает его заново.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 160));
    expect(
      find.byType(InlineKeyboardShelf),
      findsNothing,
      reason: 'второй «назад» закрывает окно',
    );

    // The marker should hold a visible sheet in the bottom quarter until
    // release, then finish the collapse without an immediate route pop.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 320)),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(InlineKeyboardHandle), findsNothing);
    final expanded = tester.getRect(window);
    final down = await tester.startGesture(tester.getCenter(handle));
    for (var i = 0; i < 12; i++) {
      await down.moveBy(Offset(0, expanded.height * 0.071));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    final held = tester.getRect(window);
    expect(held.height, inInclusiveRange(1, expanded.height * 0.28));
    await down.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getRect(window).height, lessThan(held.height));
    await tester.pumpAndSettle();
    expect(window, findsNothing);
  });

  test('заголовок Ады показывает её версию', () {
    expect(Translations.tFor('ru', 'adaCryTitle'), 'Ада Край (Cry 0.72)');
    expect(Translations.tFor('en', 'adaCryTitle'), 'Ada Cry 0.72');
  });

  group('клавиатура Ады: каждая клавиша ловит палец', () {
    Future<List<String>> pumpKeyboard(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final got = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: InlineKeyboard(
                onChar: got.add,
                onBackspace: () {},
                onSpace: () {},
                keyHeight: 60,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return got;
    }

    testWidgets('любая буква отвечает по всей площади шляпки', (tester) async {
      final got = await pumpKeyboard(tester);
      const letters = 'йцукенгшщзхфывапролджэячсмитьбюъ';
      final dead = <String>[];
      for (final ch in letters.split('')) {
        final cap = tester.getRect(
          find
              .ancestor(of: find.text(ch), matching: find.byType(PressScale))
              .first,
        );
        // Ближе к краю, чем палец реально попадает: владелец жаловался, что
        // «буква о не нажимается» — правая полоса шляпки не ловила тап.
        for (final dx in [-0.44, 0.0, 0.44]) {
          got.clear();
          await tester.tapAt(
            Offset(cap.center.dx + cap.width * dx, cap.center.dy),
          );
          await tester.pump();
          if (got.join() != ch) dead.add('$ch@$dx');
        }
      }
      expect(dead, isEmpty, reason: 'мёртвые зоны на клавишах: $dead');
    });

    testWidgets('быстрый набор: касание с уходом пальца всё равно печатает', (
      tester,
    ) async {
      final got = await pumpKeyboard(tester);
      final cap = tester.getRect(
        find
            .ancestor(of: find.text('а'), matching: find.byType(PressScale))
            .first,
      );
      // Палец при быстром наборе успевает проехать больше kTouchSlop
      // (18 px) — раньше GestureDetector отменял такой тап и буква терялась.
      final g = await tester.startGesture(cap.center);
      await g.moveBy(const Offset(30, 0));
      await g.up();
      await tester.pump();
      expect(got, ['а'], reason: 'буква потерялась при сдвиге пальца');
    });

    testWidgets('подряд идущие быстрые касания дают все символы', (
      tester,
    ) async {
      final got = await pumpKeyboard(tester);
      const word = 'привет';
      for (final ch in word.split('')) {
        final cap = tester.getRect(
          find
              .ancestor(of: find.text(ch), matching: find.byType(PressScale))
              .first,
        );
        final g = await tester.startGesture(cap.center);
        await g.up();
      }
      await tester.pump();
      expect(got.join(), word, reason: 'часть касаний проглочена');
    });

    testWidgets('буква стоит по центру шляпки, а не у левого края', (
      tester,
    ) async {
      await pumpKeyboard(tester);
      for (final ch in ['о', 'л', 'а', 'п']) {
        final cap = tester.getRect(
          find
              .ancestor(of: find.text(ch), matching: find.byType(PressScale))
              .first,
        );
        final glyph = tester.getRect(find.text(ch));
        final left = glyph.left - cap.left;
        final right = cap.right - glyph.right;
        expect(
          (left - right).abs(),
          lessThan(0.6),
          reason:
              '«$ch» съехала: слева $left px, справа $right px '
              '(владелец: «съехали влево и не под фон»)',
        );
        expect(left, greaterThan(1.5), reason: 'буква «$ch» в упор к краю');
      }
    });
  });
}
