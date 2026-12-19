import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/services/promise_times.dart';

/// Tests for the "Customer kab dega?" chips and the reminder times.
void main() {
  // Saturday 19 Dec 2026, 2:30 PM.
  final DateTime now = DateTime(2026, 12, 19, 14, 30);

  group('quick chips', () {
    test('Aaj shaam = today 7 PM, but not after 6 PM', () {
      expect(
        promiseTimeFor(PromiseChoice.thisEvening, now),
        DateTime(2026, 12, 19, 19),
      );
      expect(
        promiseTimeFor(PromiseChoice.thisEvening, DateTime(2026, 12, 19, 18)),
        isNull,
      );
    });

    test('Kal, 3 din and 1 hafta are at 10 AM', () {
      expect(
        promiseTimeFor(PromiseChoice.tomorrow, now),
        DateTime(2026, 12, 20, 10),
      );
      expect(
        promiseTimeFor(PromiseChoice.threeDays, now),
        DateTime(2026, 12, 22, 10),
      );
      expect(
        promiseTimeFor(PromiseChoice.oneWeek, now),
        DateTime(2026, 12, 26, 10),
      );
    });

    test('Mahine ke aakhir = last day of this month', () {
      expect(
        promiseTimeFor(PromiseChoice.monthEnd, now),
        DateTime(2026, 12, 31, 10),
      );
      // February in a normal year.
      expect(
        promiseTimeFor(PromiseChoice.monthEnd, DateTime(2027, 2, 3)),
        DateTime(2027, 2, 28, 10),
      );
    });

    test('on the last day of the month, it means next month end', () {
      expect(
        promiseTimeFor(PromiseChoice.monthEnd, DateTime(2026, 12, 31, 8)),
        DateTime(2027, 1, 31, 10),
      );
    });
  });

  group('pre-reminders', () {
    final DateTime promised = DateTime(2026, 12, 22, 19);

    test('the checkboxes become offsets and back', () {
      final offsets = preReminderOffsetsFor(
        promised,
        dayBefore: true,
        morningOf: true,
      );
      expect(offsets, [const Duration(days: 1), const Duration(hours: 10)]);
      final choices = preReminderChoicesOf(offsets);
      expect(choices.dayBefore, isTrue);
      expect(choices.morningOf, isTrue);

      expect(
        preReminderOffsetsFor(promised, dayBefore: false, morningOf: false),
        isEmpty,
      );
    });

    test('no morning reminder for a promise at or before 9 AM', () {
      expect(
        preReminderOffsetsFor(
          DateTime(2026, 12, 22, 9),
          dayBefore: false,
          morningOf: true,
        ),
        isEmpty,
      );
    });

    test('reminder times: earliest first, only the future ones', () {
      final List<Duration> offsets = [
        const Duration(days: 1),
        const Duration(hours: 10),
      ];
      expect(promiseReminderTimes(promised, offsets, now), [
        DateTime(2026, 12, 21, 19),
        DateTime(2026, 12, 22, 9),
        promised,
      ]);
      // Late on the 21st: the "day before" one is already past.
      expect(
        promiseReminderTimes(promised, offsets, DateTime(2026, 12, 21, 20)),
        [DateTime(2026, 12, 22, 9), promised],
      );
      // After the promised time: nothing left.
      expect(
        promiseReminderTimes(promised, offsets, DateTime(2026, 12, 23)),
        isEmpty,
      );
    });
  });
}
