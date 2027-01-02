import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/models/diary_entry.dart';
import 'package:agysha/utils/diary_ink.dart';
import 'package:agysha/utils/context_menu.dart';
import 'package:agysha/screens/diary_screen.dart';
import 'package:agysha/services/diary_service.dart';

void main() {
  test(
    'diary italic ranges move with edits, split, and restore legacy notes',
    () {
      final original = DiaryEntry.fromJson({
        'body': 'one🍬two',
        'italic': true,
      });
      final c = DiaryInk(original.body, original.bodyInk);
      expect(c.ranges, [const TextRange(start: 0, end: 8)]);
      c.selection = const TextSelection(baseOffset: 5, extentOffset: 3);
      c.toggleItalic();
      expect(c.ranges, [
        const TextRange(start: 0, end: 3),
        const TextRange(start: 5, end: 8),
      ]);
      c.value = const TextEditingValue(
        text: 'one two',
        selection: TextSelection.collapsed(offset: 4),
      );
      expect(c.ranges.last, const TextRange(start: 4, end: 7));
      expect(DiaryInk.span(c.text, null, c.ranges).toPlainText(), 'one two');
      c.dispose();
    },
  );

  group('DiaryService', () {
    test('15 tags, 30 graphemes per tag, including joined emoji', () async {
      final service = DiaryService.inMemory();
      final tags = ['👩‍🚀' * 30, for (var i = 1; i < 15; i++) 'tag$i'];
      final entry = await service.addEntry(
        title: 'Сон',
        body: '',
        tags: tags,
        mood: DiaryMood.calm,
      );
      await expectLater(
        service.updateEntry(entry.copyWith(tags: [...tags, 'лишний'])),
        throwsArgumentError,
      );
      await expectLater(
        service.addEntry(
          title: 'x',
          body: '',
          tags: ['ю' * 31],
          mood: DiaryMood.calm,
        ),
        throwsArgumentError,
      );
      expect(service.entries.single.tags, tags);
      service.dispose();
    });
    test(
      'million-entry limit uses the same boundary for adds and the longest permitted text',
      () async {
        expect(DiaryService.maxEntries, 1000000);
        final service = DiaryService.inMemory(capacity: 80);
        final long = await service.addEntry(
          title: 'я' * 100,
          body: 'б' * 800000,
          mood: DiaryMood.calm,
        );
        expect(long.body.length, 800000);
        for (var i = 1; i < 80; i++) {
          await service.addEntry(title: 'x', body: '', mood: DiaryMood.calm);
        }
        expect(service.totalCount, 80);
        await expectLater(
          service.addEntry(title: 'extra', body: '', mood: DiaryMood.calm),
          throwsStateError,
        );
        expect(service.totalCount, 80);
        service.dispose();
      },
    );
    test('adds, pins, updates, deletes and restores entries', () async {
      final service = DiaryService.inMemory();

      final first = await service.addEntry(
        title: 'Первая мысль',
        body: 'Тихий вечер и ясная голова.',
        mood: DiaryMood.calm,
        tags: ['мысли', 'вечер'],
      );
      final second = await service.addEntry(
        title: 'Идея',
        body: 'Сделать плавный переход в дневник.',
        mood: DiaryMood.inspired,
      );

      expect(service.totalCount, 2);
      final legacy = first.toJson()..remove('kind');
      expect(DiaryEntry.fromJson(legacy).kind, DiaryKind.life);
      expect(
        DiaryEntry.fromJson(
          first.copyWith(kind: DiaryKind.dream).toJson(),
        ).kind,
        DiaryKind.dream,
      );
      expect(
        () =>
            service.addEntry(title: 'а' * 101, body: '', mood: DiaryMood.calm),
        throwsArgumentError,
      );
      expect(
        () => service.addEntry(
          title: '',
          body: 'а' * 800001,
          mood: DiaryMood.calm,
        ),
        throwsArgumentError,
      );
      expect(service.currentStreakDays, 1);
      expect(service.entriesThisWeek, 2);

      await service.togglePin(first.id);
      expect(service.entries.first.id, first.id);
      expect(service.entries.first.pinned, isTrue);

      await service.updateEntry(
        second.copyWith(title: 'Обновлённая идея', mood: DiaryMood.focused),
      );
      expect(
        service.entries.firstWhere((e) => e.id == second.id).mood,
        DiaryMood.focused,
      );

      final removed = await service.deleteEntry(first.id);
      expect(removed, isNotNull);
      expect(service.totalCount, 1);

      await service.restoreEntry(removed!);
      expect(service.totalCount, 2);
    });
  });

  group('DiaryScreen', () {
    testWidgets(
      'tab switch keeps current pixels without restoring an old position',
      (tester) async {
        final service = DiaryService.inMemory();
        for (var i = 0; i < 20; i++) {
          await service.addEntry(
            title: 'Запись $i',
            body: 'Строка',
            mood: DiaryMood.calm,
          );
          await service.addEntry(
            title: 'Сон $i',
            body: 'Сон',
            kind: DiaryKind.dream,
            mood: DiaryMood.calm,
          );
        }
        await tester.pumpWidget(
          MaterialApp(home: DiaryScreen(service: service)),
        );
        await tester.pumpAndSettle();
        final list = find.byType(CustomScrollView).first;
        final scroll = tester.widget<CustomScrollView>(list).controller!;
        scroll.jumpTo(720);
        await tester.pumpAndSettle();
        await tester.drag(list, const Offset(-180, 0));
        await tester.pumpAndSettle();
        expect(service.selectedKind, DiaryKind.dream);
        expect(scroll.offset, closeTo(720, 1));
        scroll.jumpTo(340);
        await tester.pumpAndSettle();
        await tester.drag(list, const Offset(180, 0));
        await tester.pumpAndSettle();
        expect(service.selectedKind, DiaryKind.life);
        expect(scroll.offset, closeTo(340, 1));
      },
    );

    testWidgets(
      'long press expands, short swipe stays, both deletes require confirmation',
      (tester) async {
        final service = DiaryService.inMemory();
        final body = ('Длинная запись ' * 60).trimRight();
        await service.addEntry(
          title: 'Океан',
          body: body,
          mood: DiaryMood.calm,
        );
        await tester.pumpWidget(
          MaterialApp(home: DiaryScreen(service: service)),
        );
        await tester.pumpAndSettle();
        await tester.drag(find.text('Жизнь').first, const Offset(-65, 0));
        await tester.pumpAndSettle();
        expect(service.selectedKind, DiaryKind.life);
        final shortHeight = tester
            .getSize(find.byKey(const ValueKey('reading-body')))
            .height;
        await tester.longPress(find.text('Океан'));
        await tester.pumpAndSettle();
        expect(find.text(body), findsOneWidget);
        expect(
          tester.getSize(find.byKey(const ValueKey('reading-body'))).height,
          greaterThan(shortHeight),
        );
        await tester.longPress(find.text('Океан'));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byKey(const ValueKey('reading-body'))).height,
          shortHeight,
        );
        await tester.tap(find.byTooltip('Удалить'));
        await tester.pumpAndSettle();
        expect(find.text('Удалить запись?'), findsOneWidget);
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect(service.totalCount, 1);
        await tester.tap(find.text('Океан'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Удалить запись'));
        await tester.pumpAndSettle();
        expect(find.text('Удалить запись?'), findsOneWidget);
        await tester.tap(find.text('Удалить').last);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(service.totalCount, 0);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
      },
    );

    test('a second pin stays below the first even after editing', () async {
      final service = DiaryService.inMemory();
      final a = await service.addEntry(
        title: 'A',
        body: '',
        mood: DiaryMood.calm,
      );
      final b = await service.addEntry(
        title: 'B',
        body: '',
        mood: DiaryMood.calm,
      );
      await service.togglePin(a.id);
      await service.togglePin(b.id);
      await service.updateEntry(service.entries.first.copyWith(title: 'AA'));
      expect(service.entries.map((e) => e.title), ['AA', 'B']);
      expect(DiaryEntry.fromJson(service.entries.last.toJson()).pinOrder, 2);
    });
    testWidgets('swipe persists kind and pinning moves rows without a jump', (
      tester,
    ) async {
      final service = DiaryService.inMemory();
      for (final text in ['Река', 'Горы']) {
        await service.addEntry(title: text, body: 'Путь', mood: DiaryMood.calm);
      }
      Widget page() => MaterialApp(home: DiaryScreen(service: service));
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      final old = find.text('Река');
      final y = tester.getTopLeft(old).dy;
      await tester.tap(find.byTooltip('Закрепить').last);
      await tester.pump();
      expect(tester.getTopLeft(old).dy, closeTo(y, 1));
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.getTopLeft(old).dy, lessThan(y));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(old).dy,
        lessThan(tester.getTopLeft(find.text('Горы')).dy),
      );
      await tester.drag(find.text('Жизнь').first, const Offset(-160, 0));
      await tester.pumpAndSettle();
      expect(service.selectedKind, DiaryKind.dream);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.text('Здесь будут твои сны'), findsOneWidget);
    });

    testWidgets('editor creates a dream with a custom tag without autofocus', (
      tester,
    ) async {
      final service = DiaryService.inMemory();
      await tester.pumpWidget(MaterialApp(home: DiaryScreen(service: service)));
      await tester.tap(find.text('Новая запись'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(3));
      expect(tester.testTextInput.isVisible, isFalse);
      final width = tester.getSize(fields.first).width;
      final form = find
          .ancestor(
            of: fields.first,
            matching: find.byType(SingleChildScrollView),
          )
          .last;
      final formHeight = tester.getSize(form).height;
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(tester.getSize(fields.first).width, width);
      expect(tester.getSize(form).height, formHeight);
      tester.view.resetViewInsets();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(tester.getSize(fields.first).width, width);
      expect(tester.widget<TextField>(fields.first).maxLength, 100);
      expect(tester.widget<TextField>(fields.at(1)).maxLength, 800000);
      await tester.tap(find.text('Сновидения').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 190));
      expect(find.text('Что тебе приснилось?'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Что тебе приснилось?')).style!.fontSize,
        greaterThan(17),
      );
      expect(
        tester.widget<TextField>(fields.at(1)).decoration!.hintFadeDuration,
        const Duration(milliseconds: 320),
      );
      expect(find.text('Что хочется запомнить?'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Что хочется запомнить?'), findsNothing);
      expect(find.byTooltip('Курсив'), findsNothing);
      expect(find.text('Новый День — Старый Ты🦊'), findsOneWidget);
      await tester.enterText(fields.first, 'Полёт');
      final height = tester.getSize(fields.at(1)).height;
      await tester.enterText(fields.at(1), 'Вижу море\n' * 40);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getSize(fields.at(1)).height, height);
      final input =
          tester.widget<TextField>(fields.at(1)).controller! as DiaryInk;
      input.selection = const TextSelection(baseOffset: 5, extentOffset: 9);
      await tester.pump();
      final editable = tester.state<EditableTextState>(
        find.descendant(of: fields.at(1), matching: find.byType(EditableText)),
      );
      editable.showToolbar();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final menu = tester.widget<SmoothSelectionMenu>(
        find.byType(SmoothSelectionMenu),
      );
      menu.buttonItems
          .singleWhere((item) => item.type == ContextMenuButtonType.custom)
          .onPressed!();
      await tester.pump();
      expect(input.text, 'Вижу море\n' * 40);
      expect(input.atOffset(const TextStyle(), 5).fontStyle, FontStyle.italic);
      expect(input.atOffset(const TextStyle(), 4).fontStyle, isNull);
      await tester.enterText(fields.last, 'море');
      await tester.tap(find.byIcon(Icons.add_rounded).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(find.text('#море'), findsOneWidget);
      final save = find.text('Сохранить в дневник');
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.tap(save);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(service.entries.single.kind, DiaryKind.dream);
      expect(service.entries.single.tags, ['море']);
      expect(service.entries.single.bodyInk, [
        const TextRange(start: 5, end: 9),
      ]);
      final saved = DiaryEntry.fromJson(service.entries.single.toJson());
      expect(saved.copyWith(pinned: true).bodyInk, [
        const TextRange(start: 5, end: 9),
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets(
      'renders empty state and existing entries with life and dreams',
      (tester) async {
        final service = DiaryService.inMemory();

        await tester.pumpWidget(
          MaterialApp(home: DiaryScreen(service: service)),
        );
        await tester.pump();

        expect(find.text('Дневник'), findsOneWidget);
        expect(find.text('Страницы пока чисты'), findsOneWidget);
        expect(find.text('Новый День — Старый Ты🦊'), findsNothing);

        await service.addEntry(
          title: 'Утренний фокус',
          kind: DiaryKind.dream,
          body: 'Всё идёт по плану.',
          mood: DiaryMood.focused,
          tags: ['фокус'],
        );
        await service.addEntry(
          title: 'Вечернее спокойствие',
          body: 'Хороший день.',
          mood: DiaryMood.calm,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Утренний фокус'), findsNothing);
        expect(find.text('Вечернее спокойствие'), findsOneWidget);

        await tester.tap(find.text('Сновидения').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 190));
        await tester.pump(const Duration(milliseconds: 420));

        expect(find.text('Утренний фокус'), findsOneWidget);
        expect(find.text('Вечернее спокойствие'), findsNothing);
      },
    );
  });
}
