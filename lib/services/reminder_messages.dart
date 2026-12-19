import '../core/utils/date_format.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/message_language.dart';
import '../models/open_credit.dart';
import '../models/reminder_template.dart';
import 'template_renderer.dart';

// Builds the reminder text for one customer from a template.
// Pure functions, easy to test.

/// Used when no template exists at all (e.g. every one was deleted).
const String fallbackTemplateBody =
    'Assalam o Alaikum {name}, {shop_name} par aap ka baqaya Rs {amount} '
    'hai. Shukriya!';

/// The best template for a language and tone:
/// 1. that language and tone (the app's own default first),
/// 2. Roman Urdu with that tone (e.g. there is no Urdu "firm" yet),
/// 3. any template with that tone,
/// 4. that language, friendly,
/// 5. any template at all.
/// Null only when there are no templates.
ReminderTemplate? pickTemplate(
  List<ReminderTemplate> templates,
  MessageLanguage language,
  TemplateTone tone,
) {
  ReminderTemplate? find(bool Function(ReminderTemplate t) test) {
    ReminderTemplate? found;
    for (final ReminderTemplate t in templates) {
      if (!test(t)) continue;
      // A default template wins over one you added, then the oldest.
      if (found == null || (t.isDefault && !found.isDefault)) found = t;
    }
    return found;
  }

  return find((t) => t.language == language && t.tone == tone) ??
      find((t) => t.language == MessageLanguage.romanUrdu && t.tone == tone) ??
      find((t) => t.tone == tone) ??
      find((t) => t.language == language && t.tone == TemplateTone.friendly) ??
      (templates.isEmpty ? null : templates.first);
}

/// The placeholder values for one customer today: their balance, their
/// earliest due date and how many days late it is.
Map<String, String> customerValues(
  Customer customer,
  AppSettings settings,
  DateTime now, {
  DateTime? dueDate,
}) {
  final DateTime? due = dueDate ?? customer.earliestDueDate;
  final int late = due == null ? 0 : daysBetween(due, now);
  return reminderValues(
    name: customer.name,
    shopName: settings.shopName,
    shopPhone: settings.shopPhone,
    paymentInfo: settings.paymentInfo,
    amountPaisa: customer.balancePaisa,
    dueDate: due,
    daysOverdue: late < 0 ? 0 : late,
    lastPaymentDate: customer.lastPaymentAt,
  );
}

/// The finished message for one customer.
String customerMessage(
  Customer customer,
  AppSettings settings,
  ReminderTemplate? template,
  DateTime now, {
  DateTime? dueDate,
}) {
  return renderTemplate(
    template?.body ?? fallbackTemplateBody,
    customerValues(customer, settings, now, dueDate: dueDate),
  );
}

/// A made-up customer for the template editor's live preview.
Customer sampleCustomer(DateTime now) {
  final DateTime due = dateOnly(now).subtract(const Duration(days: 6));
  return Customer(
    id: 0,
    name: 'Zahid Khan',
    phone: '+923001234567',
    createdAt: now,
    balancePaisa: 1240000,
    lastPaymentAt: dateOnly(now).subtract(const Duration(days: 20)),
    openCredits: [OpenCredit(dueDate: due, remainingPaisa: 1240000)],
  );
}
