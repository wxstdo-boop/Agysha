import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/smooth_keyboard_body.dart';

/// Регресс: когда клавиатура поднимается, поле ввода само доезжает до
/// видимой части экрана. Раньше содержимое просто прокручивалось на высоту
/// клавиатуры, и нижнее поле (например, в «Будильниках») оставалось
/// наполовину скрытым — приходилось прокручивать вручную.
void main() {
  testWidgets('клавиатура поднялась — поле видно над ней', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);

    Widget app(double inset) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 600),
          viewInsets: EdgeInsets.only(bottom: inset),
        ),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: SmoothKeyboardBody(child: _BottomField(focus: focus)),
        ),
      ),
    );

    await tester.pumpWidget(app(0));
    await tester.pump();

    final field = find.byType(TextField);
    expect(tester.getRect(field).bottom, lessThanOrEqualTo(600));

    focus.requestFocus();
    await tester.pump();

    // Клавиатура 300 px приходит кадрами, как на Android.
    for (final bottom in const [
      40.0,
      80.0,
      120.0,
      160.0,
      200.0,
      240.0,
      280.0,
      300.0,
    ]) {
      await tester.pumpWidget(app(bottom));
      await tester.pump(const Duration(milliseconds: 16));
    }

    // Доводка стартует после короткой паузы и длится 260 мс.
    await tester.pump(const Duration(milliseconds: 60));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    final bottom = tester.getRect(field).bottom;
    expect(
      bottom,
      lessThanOrEqualTo(300 - 8),
      reason: 'поле должно оказаться над клавиатурой с отступом',
    );
    expect(
      bottom,
      greaterThan(120),
      reason: 'поле не должно улетать к самому верху',
    );
  });

  testWidgets('поле уже видно — экран не дёргается', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);

    Widget app(double inset) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 600),
          viewInsets: EdgeInsets.only(bottom: inset),
        ),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: SmoothKeyboardBody(child: _TopField(focus: focus)),
        ),
      ),
    );

    await tester.pumpWidget(app(0));
    await tester.pump();

    final before = tester.getRect(find.byType(TextField)).top;
    focus.requestFocus();
    await tester.pumpWidget(app(300));
    await tester.pump(const Duration(milliseconds: 60));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(tester.getRect(find.byType(TextField)).top, closeTo(before, 0.5));
  });

  testWidgets('длинный список: поле внизу списка доезжает над клавиатурой', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);

    Widget app(double inset) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 600),
          viewInsets: EdgeInsets.only(bottom: inset),
        ),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: SmoothKeyboardBody(child: _TallList(focus: focus)),
        ),
      ),
    );

    await tester.pumpWidget(app(0));
    await tester.pump();

    focus.requestFocus();
    await tester.pumpWidget(app(300));
    await tester.pump(const Duration(milliseconds: 60));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(
      tester.getRect(find.byType(TextField)).bottom,
      lessThanOrEqualTo(300 - 8),
      reason: 'поле должно доехать над клавиатурой даже из глубины списка',
    );
  });

  testWidgets('клавиатура ушла — содержимое мягко вернулось на место', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);

    Widget app(double inset) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 600),
          viewInsets: EdgeInsets.only(bottom: inset),
        ),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: SmoothKeyboardBody(child: _BottomField(focus: focus)),
        ),
      ),
    );

    await tester.pumpWidget(app(0));
    await tester.pump();
    final start = tester.getRect(find.byType(TextField)).bottom;

    focus.requestFocus();
    await tester.pumpWidget(app(300));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.pumpWidget(app(0));
    await tester.pump(const Duration(milliseconds: 60));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(tester.getRect(find.byType(TextField)).bottom, closeTo(start, 0.5));
  });

  test('доводка сама заказывает кадр под post-frame колбэком', () {
    final src = File(
      'lib/widgets/smooth_keyboard_body.dart',
    ).readAsStringSync();
    // `addPostFrameCallback` кадр не планирует. Если после остановки
    // клавиатуры новых кадров нет, колбэк не выполняется — и на устройстве
    // поле остаётся под клавиатурой (владелец прокручивает вручную).
    expect(
      src.contains('..scheduleFrame()'),
      isTrue,
      reason:
          'без scheduleFrame доводка может не случиться до следующего кадра',
    );
  });
}

/// Поле у самого низа: клавиатура его гарантированно перекрывает.
class _BottomField extends StatelessWidget {
  final FocusNode focus;
  const _BottomField({required this.focus});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Expanded(child: SizedBox()),
      TextField(
        focusNode: focus,
        decoration: const InputDecoration(labelText: 'Название'),
      ),
      const SizedBox(height: 8),
    ],
  );
}

/// Поле наверху: при клавиатуре его и так видно, прокрутки быть не должно.
class _TopField extends StatelessWidget {
  final FocusNode focus;
  const _TopField({required this.focus});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        focusNode: focus,
        decoration: const InputDecoration(labelText: 'Верх'),
      ),
      const Expanded(child: SizedBox()),
    ],
  );
}

/// Длинный список, как в «Будильниках»: поле лежит ниже первого экрана.
class _TallList extends StatelessWidget {
  final FocusNode focus;
  const _TallList({required this.focus});

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      for (var i = 0; i < 6; i++) const SizedBox(height: 120),
      TextField(
        focusNode: focus,
        decoration: const InputDecoration(labelText: 'Название'),
      ),
      const SizedBox(height: 24),
    ],
  );
}
