import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/date_format.dart';
import 'package:udhaar_khata/models/app_settings.dart';

/// Tests for the settings object and the "how long ago" text.
void main() {
  test('defaults match the plan', () {
    const AppSettings s = AppSettings();
    expect(s.globalDefaultDueDays, 7);
    expect(s.graceDays, 1);
    expect(s.quietHoursStartMinutes, 21 * 60);
    expect(s.quietHoursEndMinutes, 9 * 60);
    expect(s.hideAmountsByDefault, isTrue);
    expect(s.autoHideSeconds, 10);
    expect(s.appLockEnabled, isFalse);
    // Reminder rules: 1 day before, on the day, every 3 days overdue.
    expect(s.autoRemindersEnabled, isTrue);
    expect(s.remindBeforeDueDays, 1);
    expect(s.remindOnDueDate, isTrue);
    expect(s.overdueRepeatDays, 3);
    expect(s.maxRemindersPerCustomerPerWeek, 2);
    expect(s.shareReceiptAfterEntry, isFalse);
    expect(s.disappearingAfterDays, 15);
    expect(s.backupReminderDays, 7);
    expect(s.lastBackupAt, isNull);
  });

  test('toMap and fromMap keep every setting', () {
    final AppSettings s = AppSettings(
      shopName: 'Test',
      graceDays: 3,
      blockScreenshots: true,
      dailyDigestMinutes: 8 * 60 + 30,
      autoRemindersEnabled: false,
      remindBeforeDueDays: 2,
      remindOnDueDate: false,
      overdueRepeatDays: 5,
      shareReceiptAfterEntry: true,
      disappearingAfterDays: 21,
      backupReminderDays: 14,
      lastBackupAt: DateTime(2026, 12, 20, 18, 30),
    );
    final AppSettings back = AppSettings.fromMap(s.toMap());
    expect(back.toMap(), s.toMap());
  });

  test('broken saved values fall back to the defaults', () {
    final AppSettings s = AppSettings.fromMap({
      'graceDays': 'abc',
      'appLockEnabled': 'maybe',
    });
    expect(s.graceDays, 1);
    expect(s.appLockEnabled, isFalse);
  });

  test('copyWith changes only what is given', () {
    const AppSettings s = AppSettings(shopName: 'Kohasar Mart');
    final AppSettings changed = s.copyWith(appLockEnabled: true);
    expect(changed.appLockEnabled, isTrue);
    expect(changed.shopName, 'Kohasar Mart');
    expect(changed.autoHideSeconds, 10);
  });

  test('"how long ago" text', () {
    final DateTime now = DateTime(2026, 12, 19, 15);
    expect(formatRelativeDay(DateTime(2026, 12, 19, 8), now), 'today');
    expect(formatRelativeDay(DateTime(2026, 12, 18, 23), now), 'yesterday');
    expect(formatRelativeDay(DateTime(2026, 12, 14), now), '5 days ago');
    expect(formatRelativeDay(DateTime(2026, 12, 1), now), '1 Dec 2026');
  });
}
