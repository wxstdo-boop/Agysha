import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/widgets/sliding_picker.dart';

class _BounceScrollBehavior extends MaterialScrollBehavior {
  const _BounceScrollBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics();
}

class _SelectionProbe extends StatefulWidget {
  const _SelectionProbe({
    required this.items,
    required this.viewportFraction,
    required this.onLit,
    required this.onChanged,
  });

  final List<String> items;
  final double viewportFraction;
  final void Function(String item, bool selected) onLit;
  final void Function(String item) onChanged;

  @override
  State<_SelectionProbe> createState() => _SelectionProbeState();
}

class _SelectionProbeState extends State<_SelectionProbe> {
  String _selected = '';

  @override
  Widget build(BuildContext context) {
    return SlidingPicker<String>(
      items: widget.items,
      selected: _selected,
      matchDrag: true,
      height: 50,
      viewportFraction: widget.viewportFraction,
      onChanged: (value) {
        widget.onChanged(value);
        setState(() => _selected = value);
      },
      itemBuilder: (context, item, selected) {
        widget.onLit(item, selected);
        return Text(item.isEmpty ? 'ALL' : item);
      },
    );
  }
}

Future<List<String>> _run(
  WidgetTester tester,
  Future<void> Function() gesture, {
  bool matchDrag = false,
}) async {
  final calls = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      scrollBehavior: const _BounceScrollBehavior(),
      home: Scaffold(
        body: SlidingPicker<String>(
          items: const ['', 'work', 'home'],
          matchDrag: matchDrag,
          selected: '',
          onChanged: (c) => calls.add(c),
          itemBuilder: (context, c, selected) => Text(c.isEmpty ? 'ALL' : c),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await gesture();
  await tester.pumpAndSettle();
  // Дебаунс 150 мс — это Timer, а не кадр: двигаем fake-время.
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
  return calls;
}

void main() {
  for (final tap in [false, true]) {
    testWidgets('category commits once after settling (tap = $tap)', (
      tester,
    ) async {
      final calls = await _run(
        tester,
        () => tap
            ? tester.tapAt(const Offset(700, 20))
            : tester.drag(find.byType(PageView), const Offset(-350, 0)),
        matchDrag: true,
      );
      expect(calls, ['work']);
    });
  }
  testWidgets('drag settles on neighbor — onChanged fires once with it', (
    tester,
  ) async {
    final calls = await _run(
      tester,
      () => tester.drag(find.byType(PageView), const Offset(-500, 0)),
    );
    expect(calls, ['work']);
  });

  testWidgets('fast fling through 2 pages — fires ONLY the final item', (
    tester,
  ) async {
    final calls = await _run(
      tester,
      () => tester.fling(find.byType(PageView), const Offset(-700, 0), 3000),
    );
    debugPrint('FLING calls: $calls');
    expect(calls, ['home']);
  });

  testWidgets('tap the visible part of a neighbor chip — applies immediately', (
    tester,
  ) async {
    // Соседняя таблетка выступает справа от центрального слота; её центр
    // за экраном, поэтому тапаем в видимую часть слота страницы 1.
    final calls = await _run(tester, () => tester.tapAt(const Offset(700, 20)));
    expect(calls, ['work']);
  });

  testWidgets('тап по дальнему пункту не зажигает промежуточные', (
    tester,
  ) async {
    // Регресс на «обводки категорий мерцают при нажатии»: пока пружина
    // везла карусель с первого пункта на третий, выбранным на миг
    // становился каждый промежуточный пункт — его обводка вспыхивала и
    // гасла. Подсветка должна прилипнуть к тапнутому пункту.
    final lit = <String>{};
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _SelectionProbe(
            items: const ['', 'work', 'home', 'sport'],
            viewportFraction: 0.2,
            onLit: (item, selected) {
              if (selected) lit.add(item);
            },
            onChanged: calls.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    lit.clear();

    // Ширина 800, viewportFraction 0.2 → слот страницы 2 занимает 640..800.
    await tester.tapAt(const Offset(720, 25));
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();

    expect(
      lit,
      isNot(contains('work')),
      reason: 'промежуточная категория не должна вспыхивать обводкой',
    );
    expect(lit, contains('home'));
    expect(calls, ['home']);
  });
}
