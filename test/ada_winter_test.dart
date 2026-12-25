import 'package:agysha/widgets/ada_winter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Над полем только снежная кромка, она не мешает вводу', (
    tester,
  ) async {
    const field = TextField(maxLines: 4, minLines: 1);
    for (final reduced in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: const AdaSnow(child: field),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final layers = find.descendant(
        of: find.byType(AdaSnow),
        matching: find.byWidgetPredicate(
          (w) => w is Positioned && w.top != null && w.top! < 0,
        ),
      );
      expect(layers, findsOneWidget);
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Привет,\nАда');
      await tester.pump();
      expect(find.text('Привет,\nАда'), findsOneWidget);
      expect(
        tester.getSize(find.byType(AdaSnow)),
        tester.getSize(find.byType(TextField)),
      );
    }
  });
}
