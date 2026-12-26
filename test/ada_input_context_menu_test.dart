import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/utils/context_menu.dart';

/// Поле ввода Ады `readOnly`, поэтому системное меню не показывает «Вставить»,
/// а без него в чате нельзя ни вставить из буфера, ни забрать свой черновик.
/// Своё меню обязано давать Copy и Paste всегда, а Cut и «Курсив» — по
/// выделению.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String? clipboard;

  setUp(() {
    clipboard = null;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.getData':
          final text = clipboard;
          return text == null ? null : <String, dynamic>{'text': text};
        case 'Clipboard.setData':
          clipboard = (call.arguments as Map)['text'] as String?;
          return null;
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<TextEditingController> pumpField(
    WidgetTester tester,
    String text, {
    TextSelection? selection,
  }) async {
    final controller = TextEditingController(text: text);
    if (selection != null) controller.selection = selection;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(
            controller: controller,
            readOnly: true,
            contextMenuBuilder: adaInputContextMenuBuilder,
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  List<ContextMenuButtonItem> menuItems(WidgetTester tester) {
    final state = tester.state<EditableTextState>(find.byType(EditableText));
    final menu =
        adaInputContextMenuBuilder(
              tester.element(find.byType(EditableText)),
              state,
            )
            as SmoothSelectionMenu;
    return menu.buttonItems;
  }

  ContextMenuButtonItem item(WidgetTester tester, ContextMenuButtonType type) =>
      menuItems(tester).firstWhere((i) => i.type == type);

  testWidgets('readOnly-поле: всегда есть Copy и Paste, даже без выделения', (
    tester,
  ) async {
    await pumpField(
      tester,
      'черновик',
      selection: const TextSelection.collapsed(offset: 0),
    );
    final types = menuItems(tester).map((i) => i.type).toList();
    expect(types, contains(ContextMenuButtonType.copy));
    expect(types, contains(ContextMenuButtonType.paste));
    // Cut и курсив без выделения не предлагаются.
    expect(types, isNot(contains(ContextMenuButtonType.cut)));
  });

  testWidgets('Paste вставляет буфер в позицию курсора', (tester) async {
    clipboard = 'мир';
    final controller = await pumpField(
      tester,
      'Привет, !',
      selection: const TextSelection.collapsed(offset: 8),
    );
    item(tester, ContextMenuButtonType.paste).onPressed!();
    await tester.pumpAndSettle();

    expect(controller.text, 'Привет, мир!');
    expect(controller.selection.baseOffset, 11);
  });

  testWidgets('Paste заменяет выделение, пустой буфер ничего не ломает', (
    tester,
  ) async {
    clipboard = 'замена';
    final controller = await pumpField(
      tester,
      'старое слово',
      selection: const TextSelection(baseOffset: 0, extentOffset: 6),
    );
    item(tester, ContextMenuButtonType.paste).onPressed!();
    await tester.pumpAndSettle();
    expect(controller.text, 'замена слово');

    final before = controller.text;
    clipboard = '';
    item(tester, ContextMenuButtonType.paste).onPressed!();
    await tester.pumpAndSettle();
    expect(controller.text, before);
  });

  testWidgets('Copy берёт выделение, а без него — весь текст', (tester) async {
    final controller = await pumpField(
      tester,
      'abcdef',
      selection: const TextSelection(baseOffset: 1, extentOffset: 4),
    );
    item(tester, ContextMenuButtonType.copy).onPressed!();
    await tester.pumpAndSettle();
    expect(clipboard, 'bcd');
    expect(controller.text, 'abcdef');

    controller.selection = const TextSelection.collapsed(offset: 2);
    item(tester, ContextMenuButtonType.copy).onPressed!();
    await tester.pumpAndSettle();
    expect(clipboard, 'abcdef');
  });

  testWidgets('Cut вырезает выделение в буфер', (tester) async {
    final controller = await pumpField(
      tester,
      'abcdef',
      selection: const TextSelection(baseOffset: 1, extentOffset: 4),
    );
    expect(
      menuItems(tester).any((i) => i.type == ContextMenuButtonType.custom),
      isTrue,
      reason: 'по выделению должно быть доступно оформление курсивом',
    );

    item(tester, ContextMenuButtonType.cut).onPressed!();
    await tester.pumpAndSettle();
    expect(clipboard, 'bcd');
    expect(controller.text, 'aef');
  });

  testWidgets('«Курсив» оборачивает выделение в звёздочки', (tester) async {
    final controller = await pumpField(
      tester,
      'abcdef',
      selection: const TextSelection(baseOffset: 1, extentOffset: 4),
    );
    item(tester, ContextMenuButtonType.custom).onPressed!();
    await tester.pumpAndSettle();
    expect(controller.text, 'a*bcd*ef');

    // Повторное нажатие на том же выделении снимает курсив.
    controller.selection = const TextSelection(baseOffset: 1, extentOffset: 6);
    await tester.pump();
    item(tester, ContextMenuButtonType.custom).onPressed!();
    await tester.pumpAndSettle();
    expect(controller.text, 'abcdef');
  });

  testWidgets('пустое поле: Copy/Cut не предлагаются, Paste остаётся', (
    tester,
  ) async {
    await pumpField(tester, '');
    final types = menuItems(tester).map((i) => i.type).toList();
    expect(types, isNot(contains(ContextMenuButtonType.copy)));
    expect(types, contains(ContextMenuButtonType.paste));
  });

  for (final readOnly in [false, true]) {
    testWidgets('меню поля плавно входит, уходит и не дублируется ($readOnly)',
        (tester) async {
      final controller = TextEditingController(text: 'abc def');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(
              controller: controller,
              readOnly: readOnly,
              contextMenuBuilder: readOnly
                  ? adaInputContextMenuBuilder
                  : minimalContextMenuBuilder,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      final state = tester.state<EditableTextState>(find.byType(EditableText));
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
      await tester.pump();
      state.showToolbar();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final entry = find.byKey(const ValueKey('selection_menu'));
      double alpha(Finder finder) =>
          tester.widget<FadeTransition>(finder).opacity.value;
      expect(entry, findsOneWidget);
      expect(alpha(entry), inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 180));
      expect(alpha(entry), 1);
      final toolbar = find.byType(AdaptiveTextSelectionToolbar);
      final original = tester.element(toolbar);
      final originalPosition = tester.getRect(find.text('Copy'));
      state.hideToolbar();
      await tester.pump();
      // The exact same element (including its placement) survives hide.
      expect(toolbar, findsOneWidget);
      expect(tester.element(toolbar), same(original));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      expect(entry, findsOneWidget);
      expect(alpha(entry), inExclusiveRange(0, 1));
      expect(tester.element(toolbar), same(original));
      expect(tester.getRect(find.text('Copy')), originalPosition);

      // Reopen while fading. The retained toolbar reverses without overlap.
      state.showToolbar();
      await tester.pump();
      await tester.pump();
      expect(toolbar, findsOneWidget);
      expect(tester.element(toolbar), same(original));
      expect(entry, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 240));
      expect(controller.selection,
          const TextSelection(baseOffset: 0, extentOffset: 3));
      state.hideToolbar();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 230));
      await tester.pump();
      expect(entry, findsNothing);
      expect(toolbar, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('сокращение движения убирает анимацию меню', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: Center(child: SmoothSelectionMenu(
            anchors: const TextSelectionToolbarAnchors(primaryAnchor: Offset(150, 200)),
            buttonItems: [ContextMenuButtonItem(type: ContextMenuButtonType.copy, onPressed: () {})],
          )),
        )),
      ),
    ));
    await tester.pump();
    final entry = find.byKey(const ValueKey('selection_menu'));
    expect(tester.widget<FadeTransition>(entry).opacity.value, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(find.byKey(const ValueKey('selection_menu')), findsNothing);
  });
}
