import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/open_credit.dart';
import 'package:udhaar_khata/models/reminder.dart';
import 'package:udhaar_khata/models/reminder_template.dart';
import 'package:udhaar_khata/services/reminder_rules.dart';

/// The automatic reminder rules: before due, on the due date, overdue
/// every N days with a stronger tone, and quiet hours.
void main() {
  // Defaults: 1 day before, on the day, every 3 days, 1 grace day.
  const AppSettings settings = AppSettings();
  final DateTime due = DateTime(2026, 12, 20);

  Customer owing({
    bool remindersEnabled = true,
    String? phone = '+923001234567',
    int balance = 100000,
  }) {
    return Customer(
      id: 1,
      name: 'Ali',
      phone: phone,
      createdAt: DateTime(2026, 12, 1),
      remindersEnabled: remindersEnabled,
      balancePaisa: balance,
      openCredits: [OpenCredit(dueDate: due, remainingPaisa: balance)],
    );
  }

  RuleHit? on(DateTime day, {Customer? customer, AppSettings? s}) =>
      ruleFor(customer: customer ?? owing(), day: day, settings: s ?? settings);

  group('ruleFor', () {
    test('1 day before the due date: friendly "due date" reminder', () {
      final RuleHit hit = on(DateTime(2026, 12, 19))!;
      expect(hit.kind, ReminderKind.dueDate);
      expect(hit.tone, TemplateTone.friendly);
      expect(hit.key, 'before:2026-12-20');
    });

    test('on the due date: friendly', () {
      final RuleHit hit = on(DateTime(2026, 12, 20, 15))!;
      expect(hit.kind, ReminderKind.dueDate);
      expect(hit.key, 'due:2026-12-20');
    });

    test('nothing on other days before the due date', () {
      expect(on(DateTime(2026, 12, 15)), isNull);
      expect(on(DateTime(2026, 12, 18)), isNull);
    });

    test('overdue every 3 days, friendly -> firm -> final', () {
      expect(on(DateTime(2026, 12, 21)), isNull); // grace day
      expect(on(DateTime(2026, 12, 22)), isNull); // 2 days: not a 3rd day
      final RuleHit first = on(DateTime(2026, 12, 23))!;
      expect(first.kind, ReminderKind.overdue);
      expect(first.daysOverdue, 3);
      expect(first.tone, TemplateTone.friendly);
      expect(first.key, 'overdue:2026-12-20:3');
      expect(on(DateTime(2026, 12, 26))!.tone, TemplateTone.firm);
      expect(on(DateTime(2026, 12, 29))!.tone, TemplateTone.finalNotice);
      expect(on(DateTime(2027, 1, 19))!.tone, TemplateTone.finalNotice);
    });

    test('grace days longer than the repeat skip early overdue days', () {
      final RuleHit? hit = on(
        DateTime(2026, 12, 23),
        s: settings.copyWith(graceDays: 5),
      );
      expect(hit, isNull);
      expect(
        on(DateTime(2026, 12, 26), s: settings.copyWith(graceDays: 5)),
        isNotNull,
      );
    });

    test('settings can turn single rules off', () {
      final AppSettings noBefore = settings.copyWith(remindBeforeDueDays: 0);
      expect(on(DateTime(2026, 12, 19), s: noBefore), isNull);
      final AppSettings noDay = settings.copyWith(remindOnDueDate: false);
      expect(on(DateTime(2026, 12, 20), s: noDay), isNull);
    });

    test('nobody is reminded when they should not be', () {
      final DateTime day = DateTime(2026, 12, 20);
      expect(on(day, customer: owing(remindersEnabled: false)), isNull);
      expect(on(day, customer: owing(phone: null)), isNull);
      expect(on(day, customer: owing(balance: 0)), isNull);
      expect(
        on(day, s: settings.copyWith(autoRemindersEnabled: false)),
        isNull,
      );
      expect(
        ruleFor(
          customer: owing(),
          day: day,
          settings: settings,
          hasPendingPromise: true,
        ),
        isNull,
      );
    });
  });

  test('toneForToday follows how late the customer is', () {
    final Customer c = owing();
    expect(
      toneForToday(c, settings, DateTime(2026, 12, 18)),
      TemplateTone.friendly,
    );
    expect(
      toneForToday(c, settings, DateTime(2026, 12, 23)),
      TemplateTone.friendly,
    );
    expect(
      toneForToday(c, settings, DateTime(2026, 12, 27)),
      TemplateTone.firm,
    );
    expect(
      toneForToday(c, settings, DateTime(2027, 1, 5)),
      TemplateTone.finalNotice,
    );
  });

  group('quiet hours (21:00 to 09:00)', () {
    test('isQuietMinute handles the window over midnight', () {
      const int start = 21 * 60, end = 9 * 60;
      expect(isQuietMinute(22 * 60, start, end), isTrue);
      expect(isQuietMinute(3 * 60, start, end), isTrue);
      expect(isQuietMinute(9 * 60, start, end), isFalse);
      expect(isQuietMinute(12 * 60, start, end), isFalse);
      expect(isQuietMinute(12 * 60, 600, 600), isFalse); // no quiet hours
    });

    test('a quiet time moves to the end of the quiet hours', () {
      expect(
        outsideQuietHours(DateTime(2026, 12, 20, 23), settings),
        DateTime(2026, 12, 21, 9),
      );
      expect(
        outsideQuietHours(DateTime(2026, 12, 20, 6, 30), settings),
        DateTime(2026, 12, 20, 9),
      );
      expect(
        outsideQuietHours(DateTime(2026, 12, 20, 14), settings),
        DateTime(2026, 12, 20, 14),
      );
    });

    test('automatic reminders use the daily list time', () {
      expect(
        autoReminderTime(DateTime(2026, 12, 20), settings),
        DateTime(2026, 12, 20, 10),
      );
      // A list time inside the quiet hours is moved to 9 AM.
      expect(
        autoReminderTime(
          DateTime(2026, 12, 20),
          settings.copyWith(dailyDigestMinutes: 7 * 60),
        ),
        DateTime(2026, 12, 20, 9),
      );
    });
  });
}
