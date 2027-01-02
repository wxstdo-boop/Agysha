import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ada_call_overlay.dart';
import 'package:agysha/widgets/ada_space_backdrop.dart';
import 'package:agysha/widgets/ada_winter.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/smooth_tooltip.dart';

/// Вид звонка: кнопка рядом с отправкой и оверлей с живым статусом,
/// транскриптом, ответом и кнопками «микрофон»/«завершить».
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
  });

  testWidgets('звонок сохраняет портрет и пропускает невидимые промежуточные фразы', (tester) async {
    final state = ValueNotifier(
      const AdaCallUiState(active: false, status: AdaCallStatus.connecting),
    );
    addTearDown(state.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdaCallOverlay(
          state: state,
          onEnd: () {},
          onMute: () {},
          onRetry: () {},
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    final ring = find.byKey(const ValueKey('ada_call_avatar_ring'));
    final portrait = tester.widget(ring);
    state.value = const AdaCallUiState(active: true, status: AdaCallStatus.listening);
    await tester.pump();
    expect(tester.widget(ring), same(portrait));
    final backdrop = find.byKey(const ValueKey('ada_call_backdrop'));
    final frame = tester.widget(backdrop);
    state.value = state.value.copyWith(partial: 'Привет');
    await tester.pump();
    expect(tester.widget(backdrop), same(frame));
    state.value = state.value.copyWith(status: AdaCallStatus.muted, muted: true);
    await tester.pump();
    expect(tester.widget(backdrop), isNot(same(frame)));
  });

  testWidgets('на красном отбое заметный светлый отклик касания', (
    tester,
  ) async {
    final state = ValueNotifier(
      const AdaCallUiState(active: true, status: AdaCallStatus.listening),
    );
    addTearDown(state.dispose);
    var hangups = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdaCallOverlay(
            state: state,
            onEnd: () => hangups++,
            onMute: () {},
            onRetry: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    InkWell ink(IconData icon) => tester.widget(
      find.ancestor(of: find.byIcon(icon), matching: find.byType(InkWell)),
    );
    final hangup = ink(Icons.call_end_rounded);
    final mic = ink(Icons.mic_rounded);
    expect(hangup.splashColor!.withValues(alpha: 1), Colors.white);
    expect(hangup.splashColor!.a, greaterThan(mic.splashColor!.a));
    expect(hangup.highlightColor!.a, greaterThan(mic.highlightColor!.a));
    final button = find.byIcon(Icons.call_end_rounded);
    final cancelled = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 60));
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(hangups, 0);
    await tester.tap(button);
    expect(hangups, 1);
  });

  testWidgets('кнопка звонка рисует свой глиф и отдаёт тап', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: AdaCallButton(onTap: () => taps++)),
        ),
      ),
    );

    expect(
      find.descendant(
        of: find.byType(AdaCallButton),
        matching: find.byType(CustomPaint),
      ),
      findsWidgets,
    );

    await tester.tap(find.byType(AdaCallButton));
    await tester.pump(const Duration(milliseconds: 200));
    expect(taps, 1);
  });

  testWidgets('зажатие значка звонка не показывает лишнюю подсказку', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: Center(child: AdaCallButton(onTap: () => taps++)),
          ),
        ),
      ),
    );
    final control = find.byType(AdaCallButton);
    final tooltip = find.descendant(
      of: control,
      matching: find.byType(SmoothTooltip),
    );
    expect(tooltip, findsNothing);
    expect(find.byType(Tooltip), findsNothing);
    expect(find.text('Позвонить Аде'), findsNothing);
    final named = find.descendant(
      of: control,
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Позвонить Аде',
      ),
    );
    expect(named, findsOneWidget);
    final press = await tester.startGesture(tester.getCenter(control));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 230));
    expect(find.text('Позвонить Аде'), findsNothing);
    await press.cancel();
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, 0);
    await tester.tap(control);
    await tester.pump(const Duration(milliseconds: 220));
    expect(taps, 1);
  });

  testWidgets('кнопка звонка тускнеет и блокируется до конца ответа', (
    tester,
  ) async {
    var taps = 0;
    final state = ValueNotifier((enabled: true, active: false));
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ValueListenableBuilder(
              valueListenable: state,
              builder: (context, value, _) => AdaCallButton(
                enabled: value.enabled,
                active: value.active,
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      ),
    );
    final button = find.byType(AdaCallButton);
    final glyph = find.byKey(const ValueKey('ada_call_button_glyph'));
    final glass = find.byKey(const ValueKey('ada_call_button_glass'));
    final dot = find.byKey(const ValueKey('ada_call_button_active_dot'));
    final control = find
        .descendant(
          of: button,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.enabled != null,
          ),
        )
        .first;
    double opacityOf(Finder target) => tester.widget<Opacity>(target).opacity;
    BoxDecoration decorationOf() =>
        tester.widget<DecoratedBox>(glass).decoration as BoxDecoration;
    final available = decorationOf();
    expect(opacityOf(glyph), 1);
    state.value = (enabled: false, active: false);
    await tester.pump();
    expect(tester.widget<Semantics>(control).properties.enabled, isFalse);
    expect(opacityOf(glyph), 1);
    expect(decorationOf(), available);
    await tester.tap(button);
    expect(taps, 0);

    await tester.pump(const Duration(milliseconds: 200));
    final intermediate = opacityOf(glyph);
    final glassDuring = decorationOf();
    expect(intermediate, inExclusiveRange(0.38, 1.0));
    expect(glassDuring, isNot(available));
    state.value = (enabled: true, active: true);
    await tester.pump();
    expect(tester.widget<Semantics>(control).properties.enabled, isTrue);
    expect(opacityOf(glyph), intermediate);
    expect(decorationOf(), glassDuring);
    expect(dot, findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacityOf(glyph), inExclusiveRange(intermediate, 1.0));
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 210));
    expect(taps, 1);
    expect(opacityOf(glyph), 1);
    expect(dot, findsNothing);
    state.value = (enabled: false, active: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 210));
    expect(opacityOf(glyph), closeTo(0.38, 0.001));
    expect(dot, findsNothing);
  });

  testWidgets('кнопка звонка уважает системное отключение анимации', (
    tester,
  ) async {
    final busy = ValueNotifier(false);
    addTearDown(busy.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: busy,
              builder: (context, busy, _) => Center(
                child: AdaCallButton(enabled: !busy, onTap: () {}),
              ),
            ),
          ),
        ),
      ),
    );
    final glyph = find.byKey(const ValueKey('ada_call_button_glyph'));
    expect(tester.widget<Opacity>(glyph).opacity, 1);
    busy.value = true;
    await tester.pump();
    expect(tester.widget<Opacity>(glyph).opacity, closeTo(0.38, 0.001));
    busy.value = false;
    await tester.pump();
    expect(tester.widget<Opacity>(glyph).opacity, 1);
  });

  testWidgets('отпускание скрывает кнопку перебивания без скачка высоты', (
    tester,
  ) async {
    final state = ValueNotifier(
      const AdaCallUiState(active: true, status: AdaCallStatus.listening),
    );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdaCallOverlay(
            state: state,
            onMute: () {},
            onEnd: () {},
            onRetry: () {},
            onInterrupt: () {
              state.value = state.value.copyWith(
                status: AdaCallStatus.listening,
              );
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final button = find.byKey(const ValueKey('ada_call_interrupt'));
    final slot = find.byKey(const ValueKey('ada_call_interrupt_slot'));
    final fade = find.byKey(const ValueKey('ada_call_interrupt_opacity'));
    final press = find.byKey(const ValueKey('ada_call_interrupt_press'));
    final initialHeight = tester.getSize(slot).height;
    final pressState = tester.state(press);
    expect(button.hitTestable(), findsNothing);
    expect(tester.widget<Opacity>(fade).opacity, 0);
    state.value = state.value.copyWith(status: AdaCallStatus.speaking);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 135));
    expect(tester.widget<Opacity>(fade).opacity, inExclusiveRange(0, 1));
    expect(tester.getSize(slot).height, initialHeight);
    await tester.pump(const Duration(milliseconds: 220));
    final pillSize = tester.getSize(button);
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    await gesture.up();
    await tester.pump();
    expect(tester.getSize(slot).height, closeTo(initialHeight, 0.1));
    expect(button.hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getSize(slot).height, initialHeight);
    expect(tester.getSize(button), pillSize);
    expect(tester.widget<Opacity>(fade).opacity, inExclusiveRange(0, 1));
    expect(tester.state(press), same(pressState));

    // If Ada starts speaking again mid-fade, the same control resumes
    // from its current opacity rather than snapping open or duplicating.
    final midOpacity = tester.widget<Opacity>(fade).opacity;
    state.value = state.value.copyWith(status: AdaCallStatus.speaking);
    await tester.pump();
    expect(tester.widget<Opacity>(fade).opacity, closeTo(midOpacity, 0.01));
    expect(button, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 340));
    expect(tester.getSize(slot).height, closeTo(initialHeight, 0.1));

    state.value = state.value.copyWith(status: AdaCallStatus.listening);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<Opacity>(fade).opacity, lessThan(0.1));
    await tester.pump(const Duration(milliseconds: 30));
    expect(tester.getSize(slot).height, initialHeight);
    expect(tester.widget<Opacity>(fade).opacity, 0);
    expect(button.hitTestable(), findsNothing);
  });

  testWidgets('кнопка перебивания наклоняется без сжатия надписи', (
    tester,
  ) async {
    final state = ValueNotifier(
      AdaCallUiState(active: true, status: AdaCallStatus.speaking),
    );
    addTearDown(state.dispose);
    var interruptions = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: AdaCallOverlay(
              state: state,
              onMute: () {},
              onEnd: () {},
              onRetry: () {},
              onInterrupt: () => interruptions++,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final button = find.byKey(const ValueKey('ada_call_interrupt'));
    expect(
      tester
          .widgetList<SmoothTooltip>(find.byType(SmoothTooltip))
          .map((tooltip) => tooltip.message),
      allOf(
        containsAll(['Выключить микрофон', 'Завершить звонок']),
        isNot(contains('Перебить Аду')),
      ),
    );
    final feedback = find.descendant(
      of: find.byKey(const ValueKey('ada_call_interrupt_press')),
      matching: find.byKey(const ValueKey('press_scale_transform')),
    );
    final label = find.text('Перебить Аду');
    Matrix4 position() => tester.renderObject(label).getTransformTo(null);
    Matrix4 chrome() => tester.widget<Transform>(feedback).transform;

    Offset inkBasis() {
      final pose = position();
      return Offset(pose.entry(0, 0), pose.entry(1, 0));
    }

    final before = position();
    expect(chrome().entry(0, 0), 1);
    final gesture = await tester.startGesture(
      tester.getCenter(button) + const Offset(12, -6),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final pressed = chrome().entry(0, 0);
    expect(pressed, lessThan(0.98));
    expect(chrome().entry(3, 2), 0);
    expect(chrome().entry(0, 2).abs(), greaterThan(0.005));
    expect(
      inkBasis().distance,
      closeTo(
        Offset(chrome().entry(0, 0), chrome().entry(1, 0)).distance,
        1e-6,
      ),
    );
    expect(interruptions, 0);

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(interruptions, 1);
    expect(chrome().entry(0, 0), inExclusiveRange(pressed, 1));
    expect(
      inkBasis().distance,
      closeTo(
        Offset(chrome().entry(0, 0), chrome().entry(1, 0)).distance,
        1e-6,
      ),
    );
    await tester.pump(const Duration(milliseconds: 460));
    expect(chrome().entry(0, 0), 1);
    expect(position().storage, orderedEquals(before.storage));
  });

  testWidgets('звонок показывает статус, но не выводит карточки реплик', (
    tester,
  ) async {
    final state = ValueNotifier<AdaCallUiState>(
      AdaCallUiState(
        active: true,
        status: AdaCallStatus.listening,
        partial: 'привет, Ада',
        startedAt: DateTime.now(),
      ),
    );
    addTearDown(state.dispose);

    var muted = 0;
    var ended = 0;
    var retried = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: AdaCallOverlay(
              state: state,
              onMute: () => muted++,
              onEnd: () => ended++,
              onRetry: () => retried++,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Слушаю…'), findsOneWidget);
    expect(find.text('привет, Ада'), findsNothing);
    expect(find.byIcon(Icons.call_end_rounded), findsOneWidget);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_alt_outlined), findsNothing);
    expect(find.byKey(const ValueKey('ada_call_elapsed')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.call_end_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    expect(ended, 1);

    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    expect(muted, 1);

    state.value = state.value.copyWith(
      status: AdaCallStatus.muted,
      muted: true,
      partial: '',
      lastAnswer: 'Я рядом.',
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Микрофон выключен'), findsOneWidget);
    expect(find.text('Я рядом.'), findsNothing);
    expect(find.byIcon(Icons.mic_off_rounded), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('3D preview badge is informative and hides on the real stage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(300, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = ValueNotifier(
      const AdaCallUiState(active: true, status: AdaCallStatus.listening),
    );
    addTearDown(state.dispose);

    Future<void> showCall({required bool realStage}) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.7)),
            child: child!,
          ),
          home: LocaleProvider(
            locale: const Locale('ru'),
            child: Scaffold(
              body: AdaCallOverlay(
                state: state,
                onMute: () {},
                onEnd: () {},
                onRetry: () {},
                characterBuilder: realStage
                    ? (_, _) => const ColoredBox(color: Colors.black)
                    : null,
              ),
            ),
          ),
        ),
      );
    }

    final badge = find.byKey(const ValueKey('ada_call_3d_preview_badge'));
    await showCall(realStage: false);
    expect(find.text('3D-метавселенная · скоро'), findsOneWidget);
    expect(
      find.ancestor(of: badge, matching: find.byType(AdaSnow)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: badge, matching: find.byType(ButtonStyleButton)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await showCall(realStage: true);
    expect(badge, findsNothing);
    expect(
      find.byKey(const ValueKey('ada_call_character_stage')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('чёрная дыра в звонке не мешает кнопкам после смены размера', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final state = ValueNotifier(
      const AdaCallUiState(active: true, status: AdaCallStatus.listening),
    );
    addTearDown(state.dispose);
    var muteTaps = 0;
    var endTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdaCallOverlay(
            state: state,
            onMute: () => muteTaps++,
            onEnd: () => endTaps++,
            onRetry: () {},
          ),
        ),
      ),
    );
    final mic = find.byIcon(Icons.mic_rounded);
    final hangup = find.byIcon(Icons.call_end_rounded);

    void checkBackdrop() {
      expect(find.byType(AdaCallBlackHole), findsOneWidget);
      expect(find.byType(AdaSpaceBackdrop), findsNothing);
    }

    await tester.pump();
    checkBackdrop();
    tester.view.physicalSize = const Size(342, 690) * 2;
    await tester.pump();
    await tester.pump();
    checkBackdrop();
    await tester.tap(mic);
    await tester.tap(hangup);
    expect(muteTaps, 1);
    expect(endTaps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('длинное название звонка не обрезается на узком экране', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(280, 620) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final state = ValueNotifier(
      AdaCallUiState(
        active: true,
        status: AdaCallStatus.listening,
        startedAt: DateTime.now(),
      ),
    );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.7)),
          child: child!,
        ),
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: AdaCallOverlay(
              state: state,
              onMute: () {},
              onEnd: () {},
              onRetry: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final title = find.byKey(const ValueKey('ada_call_heading'));
    expect(tester.widget<Text>(title).data, 'Пограничье с Адой');
    final snow = find.ancestor(of: title, matching: find.byType(AdaSnow));
    expect(snow, findsNothing);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: title, matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    final timer = find.byKey(const ValueKey('ada_call_elapsed'));
    expect(tester.getRect(title).bottom, lessThan(tester.getRect(timer).top));
    expect(find.byIcon(Icons.call_end_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('текст и ошибка не сдвигают кнопки на компактном экране', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = ValueNotifier(
      const AdaCallUiState(active: true, status: AdaCallStatus.listening),
    );
    addTearDown(state.dispose);
    var ended = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdaCallOverlay(
            state: state,
            onMute: () {},
            onEnd: () => ended++,
            onRetry: () {},
          ),
        ),
      ),
    );

    final endCall = find.byIcon(Icons.call_end_rounded);
    final original = tester.getCenter(endCall);
    final longText = List.filled(50, 'длинная реплика').join(' ');
    for (final status in [
      AdaCallStatus.thinking,
      AdaCallStatus.speaking,
      AdaCallStatus.error,
    ]) {
      state.value = state.value.copyWith(
        status: status,
        lastUser: longText,
        lastAnswer: longText,
        error: longText,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getCenter(endCall), original);
    }
    await tester.tap(endCall);
    expect(ended, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('call portrait pivots toward a press and settles on up/cancel', (
    tester,
  ) async {
    final state = ValueNotifier(
      const AdaCallUiState(active: true, status: AdaCallStatus.listening),
    );
    addTearDown(state.dispose);
    final reducedMotion = ValueNotifier(false);
    addTearDown(reducedMotion.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: reducedMotion,
          builder: (context, reduced, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          child: Scaffold(
            body: AdaCallOverlay(
              state: state,
              onMute: () {},
              onEnd: () {},
              onRetry: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 450));
    final ring = find.byKey(const ValueKey('ada_call_avatar_ring'));
    final press = find.byKey(const ValueKey('ada_call_avatar_press'));
    final matrix = find.descendant(
      of: press,
      matching: find.byKey(const ValueKey('press_scale_transform')),
    );
    final origin = tester.getCenter(ring);
    double entry(int row, int column) =>
        tester.widget<Transform>(matrix).transform.entry(row, column);
    Future<void> advance(int milliseconds) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: milliseconds));
    }

    expect(entry(0, 0), 1.0);
    expect(entry(3, 2), 0.0);
    final centered = await tester.startGesture(origin);
    await advance(275);
    expect(entry(2, 1), greaterThan(0.055));
    expect(entry(3, 2), greaterThan(0.001));
    expect(entry(0, 0), closeTo(0.965, 0.001));
    final heldAngle = entry(2, 1);
    await centered.up();
    await advance(95);
    expect(entry(2, 1), inExclusiveRange(0, heldAngle));
    expect(entry(0, 0), inExclusiveRange(0.965, 1));
    await advance(350);
    expect(entry(0, 0), 1.0);
    expect(entry(3, 2), 0.0);
    expect(tester.getCenter(ring), origin);

    final right = await tester.startGesture(
      origin + Offset(tester.getSize(ring).width * 0.32, 0),
    );
    await advance(275);
    expect(entry(2, 0), lessThan(-0.075));
    final edgeAngle = entry(2, 0);
    await right.cancel();
    await advance(110);
    expect(entry(2, 0), inExclusiveRange(edgeAngle, 0));
    await advance(330);
    expect(entry(2, 0), 0.0);
    expect(entry(3, 2), 0.0);

    reducedMotion.value = true;
    await tester.pump();
    final disabled = await tester.startGesture(origin);
    await advance(275);
    expect(entry(0, 0), 1.0);
    expect(entry(3, 2), 0.0);
    await disabled.up();
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('статус и таймер мягко меняются без пульса аватарки', (
    tester,
  ) async {
    final state = ValueNotifier(
      const AdaCallUiState(active: true, status: AdaCallStatus.connecting),
    );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: AdaCallOverlay(
              state: state,
              onMute: () {},
              onEnd: () {},
              onRetry: () {},
            ),
          ),
        ),
      ),
    );

    final ring = find.byKey(const ValueKey('ada_call_avatar_ring'));
    final elapsed = find.byKey(const ValueKey('ada_call_elapsed'));
    final initialRing = tester.getRect(ring);
    final timerWidth = tester.getSize(elapsed).width;
    expect(find.text('Соединяюсь…'), findsOneWidget);
    expect(find.text('00:00'), findsOneWidget);

    state.value = state.value.copyWith(
      status: AdaCallStatus.listening,
      startedAt: DateTime.now().subtract(const Duration(seconds: 9)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(find.text('Соединяюсь…'), findsOneWidget);
    final listeningFade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.text('Слушаю…'),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(listeningFade.opacity.value, inExclusiveRange(0, 1));
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('00:09'), findsOneWidget);
    expect(tester.getSize(elapsed).width, closeTo(timerWidth, 0.01));

    await tester.pump(const Duration(milliseconds: 210));
    expect(find.text('Соединяюсь…'), findsNothing);
    expect(find.text('00:00'), findsNothing);
    expect(tester.getRect(ring), initialRing);

    final backdrop = find.byKey(const ValueKey('ada_call_backdrop'));
    BoxDecoration backdropDecoration() =>
        tester
                .widget<DecoratedBox>(
                  find
                      .descendant(
                        of: backdrop,
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .decoration
            as BoxDecoration;
    final previous = backdropDecoration();
    state.value = state.value.copyWith(
      status: AdaCallStatus.muted,
      muted: true,
    );
    await tester.pump();
    expect(backdropDecoration(), previous);
    await tester.pump(const Duration(milliseconds: 110));
    expect(backdropDecoration(), isNot(previous));
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    expect(find.byIcon(Icons.mic_off_rounded), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 210));
    expect(find.byIcon(Icons.mic_rounded), findsNothing);
    expect(tester.getRect(ring), initialRing);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'смена «думает» и «говорит» держит размеры и мягко гасит старое',
    (tester) async {
      final state = ValueNotifier(
        const AdaCallUiState(active: true, status: AdaCallStatus.thinking),
      );
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: LocaleProvider(
            locale: const Locale('ru'),
            child: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.7)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 280,
                    child: AdaCallOverlay(
                      state: state,
                      onMute: () {},
                      onEnd: () {},
                      onRetry: () {},
                      onInterrupt: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final slot = find.byKey(const ValueKey('ada_call_status_slot'));
      final thinking = find.byKey(const ValueKey('ada_call_status_thinking'));
      final speaking = find.byKey(const ValueKey('ada_call_status_speaking'));
      final anchor = tester.getRect(slot);
      double opacityOf(Finder text) => tester
          .widget<FadeTransition>(
            find
                .ancestor(of: text, matching: find.byType(FadeTransition))
                .first,
          )
          .opacity
          .value;

      expect(thinking, findsOneWidget);
      state.value = state.value.copyWith(status: AdaCallStatus.speaking);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(opacityOf(thinking), inExclusiveRange(0, 1));
      expect(opacityOf(speaking), inExclusiveRange(0, 1));
      expect(tester.getRect(slot), anchor);
      await tester.pump(const Duration(milliseconds: 190));
      expect(thinking, findsNothing);
      expect(opacityOf(speaking), 1.0);
      expect(tester.getRect(slot), anchor);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('после отбоя кадр плавно гаснет, кнопки уже не активны', (
    tester,
  ) async {
    final state = ValueNotifier(
      const AdaCallUiState(
        active: true,
        status: AdaCallStatus.speaking,
        lastAnswer: 'Последний ответ Ады.',
      ),
    );
    addTearDown(state.dispose);
    var ended = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdaCallTransition(
            state: state,
            child: AdaCallOverlay(
              key: const ValueKey('ada_call_overlay'),
              state: state,
              onMute: () {},
              onEnd: () {
                ended++;
                state.value = const AdaCallUiState();
              },
              onRetry: () {},
            ),
          ),
        ),
      ),
    );
    final button = find.byIcon(Icons.call_end_rounded);
    final point = tester.getCenter(button);
    await tester.tapAt(point);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    expect(find.byKey(const ValueKey('ada_call_backdrop')), findsOneWidget);
    expect(find.text('Последний ответ Ады.'), findsNothing);
    final fades = find.ancestor(
      of: find.byType(AdaCallOverlay),
      matching: find.byType(FadeTransition),
    );
    final fade = tester.widget<FadeTransition>(fades.first);
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    expect(button.hitTestable(), findsNothing);
    await tester.tapAt(point);
    expect(ended, 1);
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byType(AdaCallOverlay), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ошибка показывает причину и кнопку повтора', (tester) async {
    final state = ValueNotifier<AdaCallUiState>(
      const AdaCallUiState(
        active: true,
        status: AdaCallStatus.error,
        error: 'Разреши доступ к микрофону.',
        startedAt: null,
      ),
    );
    addTearDown(state.dispose);

    var retried = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: AdaCallOverlay(
              state: state,
              onMute: () {},
              onEnd: () {},
              onRetry: () => retried++,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Разреши доступ к микрофону.'), findsOneWidget);
    final retry = find.widgetWithText(TextButton, 'Повторить');
    expect(retry, findsOneWidget);
    expect(
      find.ancestor(of: retry, matching: find.byType(SmoothTooltip)),
      findsNothing,
    );
    expect(
      find.ancestor(of: retry, matching: find.byType(PressScale)),
      findsOneWidget,
    );
    await tester.tap(retry);
    await tester.pump(const Duration(milliseconds: 100));
    expect(retried, 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
