import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ada_call_overlay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'character receives call state without transcripts or moved controls',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await initPrefs();
      tester.view.physicalSize = const Size(360, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = ValueNotifier(
        const AdaCallUiState(
          active: true,
          status: AdaCallStatus.listening,
          partial: 'Привет, Ада',
        ),
      );
      addTearDown(state.dispose);
      var ended = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: LocaleProvider(
            locale: const Locale('ru'),
            child: Scaffold(
              body: AdaCallOverlay(
                state: state,
                onMute: () {},
                onEnd: () => ended++,
                onRetry: () {},
                characterBuilder: (_, status) =>
                    ColoredBox(key: ValueKey(status), color: Colors.green),
              ),
            ),
          ),
        ),
      );
      final stage = find.byKey(const ValueKey('ada_call_character_stage'));
      final end = find.byIcon(Icons.call_end_rounded);
      expect(
        find.byKey(const ValueKey(AdaCallStatus.listening)),
        findsOneWidget,
      );
      expect(tester.getRect(stage).bottom, lessThan(tester.getRect(end).top));
      final controlsPosition = tester.getCenter(end);
      state.value = state.value.copyWith(
        status: AdaCallStatus.speaking,
        partial: '',
        lastUser: 'Привет, Ада.',
        lastAnswer: 'Длинный ответ. ' * 60,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.byKey(const ValueKey(AdaCallStatus.speaking)),
        findsOneWidget,
      );
      expect(find.text('Привет, Ада.'), findsNothing);
      expect(find.textContaining('Длинный ответ.'), findsNothing);
      expect(tester.getCenter(end), controlsPosition);
      expect(tester.takeException(), isNull);
      await tester.tap(end);
      expect(ended, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
