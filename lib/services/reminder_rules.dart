import '../core/utils/date_format.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/reminder.dart';
import '../models/reminder_template.dart';

// The automatic reminder rules (Reminders Center → Reminder rules).
// Pure functions: no database, no screens, easy to test.
//
// For each customer, once a day, the app asks "does a rule say to
// remind them TODAY?":
//   - X days before the due date (default 1)  -> friendly
//   - on the due date                          -> friendly
//   - overdue: every N days (default 3), getting stronger each time:
//     friendly -> firm -> final
// The reminder is NOT sent by itself: it goes in the "Due today" list,
// and you press Send.

/// What a rule decided for one customer on one day.
class RuleHit {
  /// dueDate (before or on the day) or overdue.
  final ReminderKind kind;

  final TemplateTone tone;

  /// The due date the reminder is about.
  final DateTime dueDate;

  /// Days past the due date (0 when not overdue yet).
  final int daysOverdue;

  /// Unique per customer, so the same reminder is never planned twice.
  final String key;

  const RuleHit({
    required this.kind,
    required this.tone,
    required this.dueDate,
    required this.daysOverdue,
    required this.key,
  });
}

/// The tone of the n-th overdue reminder: 1st friendly, 2nd firm,
/// 3rd and later final.
TemplateTone overdueTone(int step) {
  if (step <= 1) return TemplateTone.friendly;
  if (step == 2) return TemplateTone.firm;
  return TemplateTone.finalNotice;
}

/// The tone for a reminder sent by hand today: friendly until the
/// customer is overdue, then the same steps as the overdue rule.
TemplateTone toneForToday(
  Customer customer,
  AppSettings settings,
  DateTime now,
) {
  final DateTime? due = customer.earliestDueDate;
  if (due == null) return TemplateTone.friendly;
  final int late = daysBetween(due, now);
  if (late <= settings.graceDays) return TemplateTone.friendly;
  final int every = settings.overdueRepeatDays < 1
      ? 1
      : settings.overdueRepeatDays;
  return overdueTone(late ~/ every);
}

/// Does a rule say to remind this customer on `day`? Null = no.
///
/// Nobody is reminded when: rules are off, the customer turned reminders
/// off, is archived, has no phone, owes nothing, or has a pending promise
/// (the promise has its own reminders).
RuleHit? ruleFor({
  required Customer customer,
  required DateTime day,
  required AppSettings settings,
  bool hasPendingPromise = false,
}) {
  if (!settings.autoRemindersEnabled) return null;
  if (!customer.remindersEnabled || customer.isArchived) return null;
  if (customer.phone == null || !customer.owesMoney) return null;
  if (hasPendingPromise) return null;
  final DateTime? due = customer.earliestDueDate;
  if (due == null) return null;

  final String dueText = toDateOnlyString(due);
  final int daysLeft = daysBetween(day, due); // negative = overdue

  final int before = settings.remindBeforeDueDays;
  if (before > 0 && daysLeft == before) {
    return RuleHit(
      kind: ReminderKind.dueDate,
      tone: TemplateTone.friendly,
      dueDate: due,
      daysOverdue: 0,
      key: 'before:$dueText',
    );
  }
  if (daysLeft == 0 && settings.remindOnDueDate) {
    return RuleHit(
      kind: ReminderKind.dueDate,
      tone: TemplateTone.friendly,
      dueDate: due,
      daysOverdue: 0,
      key: 'due:$dueText',
    );
  }

  final int late = -daysLeft;
  final int every = settings.overdueRepeatDays;
  // Still inside the grace days, or the overdue rule is off (0).
  if (late <= settings.graceDays || every < 1) return null;
  if (late % every != 0) return null;
  return RuleHit(
    kind: ReminderKind.overdue,
    tone: overdueTone(late ~/ every),
    dueDate: due,
    daysOverdue: late,
    key: 'overdue:$dueText:$late',
  );
}

/// True if `minuteOfDay` (0..1439) is inside the quiet hours.
/// Quiet hours may cross midnight (21:00 -> 09:00).
bool isQuietMinute(int minuteOfDay, int start, int end) {
  if (start == end) return false; // no quiet hours
  if (start < end) return minuteOfDay >= start && minuteOfDay < end;
  return minuteOfDay >= start || minuteOfDay < end;
}

/// `time`, or the end of the quiet hours if `time` falls inside them.
DateTime outsideQuietHours(DateTime time, AppSettings settings) {
  final int start = settings.quietHoursStartMinutes;
  final int end = settings.quietHoursEndMinutes;
  final int minute = time.hour * 60 + time.minute;
  if (!isQuietMinute(minute, start, end)) return time;
  final DateTime day = dateOnly(time);
  // Before midnight in an overnight window: the quiet hours end TOMORROW.
  final bool endsTomorrow = start > end && minute >= start;
  return DateTime(
    day.year,
    day.month,
    day.day + (endsTomorrow ? 1 : 0),
    end ~/ 60,
    end % 60,
  );
}

/// When an automatic reminder for `day` goes in the "Due today" list:
/// the daily digest time, moved out of the quiet hours if needed.
DateTime autoReminderTime(DateTime day, AppSettings settings) {
  final int minutes = settings.dailyDigestMinutes;
  return outsideQuietHours(
    DateTime(day.year, day.month, day.day, minutes ~/ 60, minutes % 60),
    settings,
  );
}
