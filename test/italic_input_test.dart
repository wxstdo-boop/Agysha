import 'package:agysha/utils/italic_controller.dart';
import 'package:agysha/utils/wide_dash_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Курсив не меняет текст, позицию каретки и длину поля', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final context = tester.element(find.byType(SizedBox).first);
    for (final controller in [ItalicController(), WideDashController()]) {
      controller.text = '🙂 Ада';
      controller.selection = const TextSelection(
        baseOffset: 6,
        extentOffset: 3,
      );
      controller.toggleItalic();
      final span = controller.buildTextSpan(
        context: context,
        withComposing: true,
      );
      expect(span.toPlainText(), '🙂 Ада');
      expect(
        (span.children!.last as TextSpan).style!.fontStyle,
        FontStyle.italic,
      );
      expect(controller.markdownText, '🙂 *Ада*');
      expect(controller.selection.baseOffset, 6);
      controller.toggleItalic();
      expect(controller.markdownText, '🙂 Ада');
      controller.dispose();
    }
  });
}
