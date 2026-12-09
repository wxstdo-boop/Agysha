import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ada_call_overlay.dart';

/// Вид звонка: кнопка рядом с отправкой и оверлей с живым статусом,
/// транскриптом, ответом и кнопками «микрофон»/«завершить».
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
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

  testWidgets('выключенная кнопка звонка не срабатывает', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: AdaCallButton(enabled: false, onTap: () => taps++),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(AdaCallButton));
    await tester.pump(const Duration(milliseconds: 200));
    expect(taps, 0);
  });

  testWidgets('оверлей показывает статус, транскрипт и ответ', (tester) async {
    final state = ValueNotifier<AdaCallUiState>(
      AdaCallUiState(
        active: true,
        status: AdaCallStatus.listening,
        partial: 'привет, Ада',
        startedAt: DateTime.now(),
      ),
    );
    addTearDown(state.dispose);
    final level = ValueNotifier<double>(0.4);
    addTearDown(level.dispose);

    var muted = 0;
    var ended = 0;
    var retried = 0;
    var switched = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: AdaCallOverlay(
              state: state,
              level: level,
              onMute: () => muted++,
              onEnd: () => ended++,
              onRetry: () => retried++,
              onSwitchToText: () => switched++,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Слушаю…'), findsOneWidget);
    expect(find.text('привет, Ада'), findsOneWidget);
    expect(find.byIcon(Icons.call_end_rounded), findsOneWidget);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);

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
    expect(find.text('Я рядом.'), findsOneWidget);
    expect(find.byIcon(Icons.mic_off_rounded), findsOneWidget);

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
    final level = ValueNotifier(0.0);
    addTearDown(state.dispose);
    addTearDown(level.dispose);
    var ended = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdaCallOverlay(
            state: state,
            level: level,
            onMute: () {},
            onEnd: () => ended++,
            onRetry: () {},
            onSwitchToText: () {},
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
    final level = ValueNotifier(0.0);
    addTearDown(state.dispose);
    addTearDown(level.dispose);
    var ended = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdaCallTransition(
            state: state,
            child: AdaCallOverlay(
              key: const ValueKey('ada_call_overlay'),
              state: state,
              level: level,
              onMute: () {},
              onEnd: () {
                ended++;
                state.value = const AdaCallUiState();
              },
              onRetry: () {},
              onSwitchToText: () {},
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
    expect(find.text('Последний ответ Ады.'), findsOneWidget);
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
    final level = ValueNotifier<double>(0);
    addTearDown(level.dispose);

    var retried = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LocaleProvider(
          locale: const Locale('ru'),
          child: Scaffold(
            body: AdaCallOverlay(
              state: state,
              level: level,
              onMute: () {},
              onEnd: () {},
              onRetry: () => retried++,
              onSwitchToText: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Разреши доступ к микрофону.'), findsOneWidget);
    await tester.tap(find.text('Повторить'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(retried, 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
