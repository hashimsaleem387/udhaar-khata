import '../models/message_language.dart';
import '../models/reminder_template.dart';

/// The reminder messages the app starts with. You can edit them later in
/// the Template manager. They are polite on purpose: no threats, no
/// shaming, and nothing is ever sent to anyone except the customer.
///
/// Placeholders like {name} are filled in for each customer.
/// {amount} is the number only ("12,400"), so write "Rs {amount}".
const List<ReminderTemplate> defaultTemplates = [
  // ---- Roman Urdu ----
  ReminderTemplate(
    name: 'Roman Urdu · Friendly',
    language: MessageLanguage.romanUrdu,
    tone: TemplateTone.friendly,
    isDefault: true,
    body:
        'Assalam o Alaikum {name}, umeed hai aap khairiyat se honge. '
        '{shop_name} par aap ka baqaya Rs {amount} hai. Meharbani karke '
        '{due_date} tak ada kar dein. {payment_info}. Shukriya!',
  ),
  ReminderTemplate(
    name: 'Roman Urdu · Firm',
    language: MessageLanguage.romanUrdu,
    tone: TemplateTone.firm,
    isDefault: true,
    body:
        '{name} sahib, {shop_name} ka Rs {amount} baqaya {days_overdue} din '
        'se pending hai. Guzarish hai ke jald az jald ada kar dein. '
        '{payment_info}',
  ),
  ReminderTemplate(
    name: 'Roman Urdu · Final',
    language: MessageLanguage.romanUrdu,
    tone: TemplateTone.finalNotice,
    isDefault: true,
    body:
        '{name} sahib, yeh aakhri yaad-dehani hai. Rs {amount} ka baqaya '
        'foran ada karein, warna mazeed udhaar band karna parega. '
        'Rabta: {shop_phone}',
  ),

  // ---- English ----
  ReminderTemplate(
    name: 'English · Friendly',
    language: MessageLanguage.english,
    tone: TemplateTone.friendly,
    isDefault: true,
    body:
        'Assalam o Alaikum {name}, hope you are well. Your balance at '
        '{shop_name} is Rs {amount}. Kindly pay by {due_date}. '
        '{payment_info}. Thank you!',
  ),
  ReminderTemplate(
    name: 'English · Firm',
    language: MessageLanguage.english,
    tone: TemplateTone.firm,
    isDefault: true,
    body:
        'Dear {name}, your balance of Rs {amount} at {shop_name} has been '
        'pending for {days_overdue} days. Please pay it as soon as possible. '
        '{payment_info}',
  ),
  ReminderTemplate(
    name: 'English · Final',
    language: MessageLanguage.english,
    tone: TemplateTone.finalNotice,
    isDefault: true,
    body:
        'Dear {name}, this is a final reminder. Please clear your balance of '
        'Rs {amount} right away, otherwise further credit will have to be '
        'stopped. Contact: {shop_phone}',
  ),

  // ---- Urdu script ----
  ReminderTemplate(
    name: 'اردو · Friendly',
    language: MessageLanguage.urdu,
    tone: TemplateTone.friendly,
    isDefault: true,
    body:
        'السلام علیکم {name}، امید ہے آپ خیریت سے ہوں گے۔ '
        '{shop_name} پر آپ کا بقایا {amount} روپے ہے۔ '
        'مہربانی کر کے {due_date} تک ادا کر دیں۔ {payment_info}۔ شکریہ!',
  ),
];
