import 'package:agysha/models/alarm.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('all weekday combinations agree with the weekly fallback', () {
    for (var mask = 0; mask < 128; mask++) {
      final days = [
        for (var i = 0; i < 7; i++)
          if (mask & (1 << i) != 0) i + 1,
      ];
      final alarm = Alarm(
        id: 'a',
        time: const TimeOfDay(hour: 8, minute: 5),
        repeatDays: days,
      );
      for (var day = 1; day <= 7; day++) {
        for (final hour in [7, 9]) {
          final now = DateTime(2026, 12, 27 + day, hour);
          final next = alarm.nextRing(now);
          final plan = alarm.fallbackTimes(now);
          expect(next.isAfter(now), isTrue);
          expect(next.hour, 8);
          expect(next.minute, 5);
          expect(plan.values.reduce((a, b) => a.isBefore(b) ? a : b), next);
          if (days.isEmpty || days.length == 7) {
            expect(plan.keys.single, alarm.id.hashCode);
            expect(
              next,
              DateTime(2026, 12, 27 + day + (hour == 7 ? 0 : 1), 8, 5),
            );
          } else {
            expect(plan.values.map((d) => d.weekday), unorderedEquals(days));
            expect(plan.keys.every((id) => id < 0), isTrue);
          }
        }
      }
    }
  });

  test('same-minute preview applies only to one-shot alarms', () {
    final now = DateTime(2027, 1, 1, 8, 5, 15);
    final alarm = Alarm(id: 'a', time: const TimeOfDay(hour: 8, minute: 5));
    expect(alarm.nextRing(now), now.add(const Duration(seconds: 5)));
    expect(
      alarm.copyWith(repeatDays: [5]).nextRing(now),
      DateTime(2027, 1, 8, 8, 5),
    );
  });
}
