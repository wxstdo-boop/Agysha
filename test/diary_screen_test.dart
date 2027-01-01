import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:agysha/models/diary_entry.dart';
import 'package:agysha/screens/diary_screen.dart';
import 'package:agysha/services/diary_service.dart';

void main() {
  group('DiaryService', () {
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
    testWidgets('renders empty state and existing entries with mood filter', (
      tester,
    ) async {
      final service = DiaryService.inMemory();

      await tester.pumpWidget(
        MaterialApp(
          home: DiaryScreen(service: service),
        ),
      );
      await tester.pump();

      expect(find.text('Атараксия'), findsOneWidget);
      expect(find.text('Страницы пока чисты'), findsOneWidget);

      await service.addEntry(
        title: 'Утренний фокус',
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

      expect(find.text('Утренний фокус'), findsOneWidget);
      expect(find.text('Вечернее спокойствие'), findsOneWidget);

      await tester.tap(find.text('В потоке').first);
      await tester.pump();

      expect(find.text('Утренний фокус'), findsOneWidget);
      expect(find.text('Вечернее спокойствие'), findsNothing);
    });
  });
}
