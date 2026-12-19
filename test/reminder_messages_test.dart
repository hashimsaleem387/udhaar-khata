import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/data/default_templates.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/message_language.dart';
import 'package:udhaar_khata/models/open_credit.dart';
import 'package:udhaar_khata/models/reminder_template.dart';
import 'package:udhaar_khata/services/receipt.dart';
import 'package:udhaar_khata/services/reminder_messages.dart';
import 'package:udhaar_khata/services/reminder_scheduler.dart';

/// Choosing a template and filling it for one customer, the receipt
/// text, and the daily digest text.
void main() {
  // The default templates, with ids like in the database.
  final List<ReminderTemplate> templates = [
    for (int i = 0; i < defaultTemplates.length; i++)
      ReminderTemplate(
        id: i + 1,
        name: defaultTemplates[i].name,
        language: defaultTemplates[i].language,
        tone: defaultTemplates[i].tone,
        body: defaultTemplates[i].body,
        isDefault: true,
      ),
  ];

  group('pickTemplate', () {
    test('exact language and tone', () {
      final ReminderTemplate t = pickTemplate(
        templates,
        MessageLanguage.english,
        TemplateTone.firm,
      )!;
      expect(t.name, 'English · Firm');
    });

    test('Urdu has no firm template yet: falls back to Roman Urdu', () {
      final ReminderTemplate t = pickTemplate(
        templates,
        MessageLanguage.urdu,
        TemplateTone.firm,
      )!;
      expect(t.name, 'Roman Urdu · Firm');
    });

    test("a default template wins over one you added", () {
      final ReminderTemplate mine = const ReminderTemplate(
        id: 99,
        name: 'Mine',
        language: MessageLanguage.english,
        tone: TemplateTone.friendly,
        body: 'Hi {name}',
      );
      final ReminderTemplate t = pickTemplate(
        [mine, ...templates],
        MessageLanguage.english,
        TemplateTone.friendly,
      )!;
      expect(t.name, 'English · Friendly');
      // When it is the only one of its kind, yours is used.
      expect(
        pickTemplate(
          [mine],
          MessageLanguage.romanUrdu,
          TemplateTone.finalNotice,
        ),
        mine,
      );
    });

    test('no templates at all: null', () {
      expect(
        pickTemplate([], MessageLanguage.english, TemplateTone.friendly),
        isNull,
      );
    });
  });

  group('customerMessage', () {
    final DateTime now = DateTime(2026, 12, 26);
    final Customer zahid = Customer(
      id: 1,
      name: 'Zahid',
      createdAt: DateTime(2026, 11, 1),
      balancePaisa: 840000,
      lastPaymentAt: DateTime(2026, 12, 1),
      openCredits: [
        OpenCredit(dueDate: DateTime(2026, 12, 20), remainingPaisa: 840000),
      ],
    );
    const AppSettings settings = AppSettings(
      shopName: 'Kohasar Mart',
      paymentInfo: 'Easypaisa 0300 1234567',
    );

    test('fills name, amount, days overdue and payment info', () {
      final String text = customerMessage(
        zahid,
        settings,
        pickTemplate(templates, MessageLanguage.romanUrdu, TemplateTone.firm),
        now,
      );
      expect(
        text,
        'Zahid sahib, Kohasar Mart ka Rs 8,400 baqaya 6 din se pending '
        'hai. Guzarish hai ke jald az jald ada kar dein. '
        'Easypaisa 0300 1234567',
      );
    });

    test('last_payment_date and due_date placeholders', () {
      final String text = customerMessage(
        zahid,
        settings,
        const ReminderTemplate(
          name: 't',
          language: MessageLanguage.english,
          tone: TemplateTone.friendly,
          body: 'Due {due_date}, last paid {last_payment_date}',
        ),
        now,
      );
      expect(text, 'Due 20 Dec 2026, last paid 1 Dec 2026');
    });

    test('no template: a simple polite message', () {
      expect(
        customerMessage(zahid, settings, null, now),
        'Assalam o Alaikum Zahid, Kohasar Mart par aap ka baqaya Rs 8,400 '
        'hai. Shukriya!',
      );
    });
  });

  group('receiptMessage', () {
    test('udhaar and payment', () {
      expect(
        receiptMessage(
          type: EntryType.creditGiven,
          amountPaisa: 120000,
          newBalancePaisa: 560000,
          shopName: 'Kohasar Mart',
        ),
        'Rs 1,200 udhaar add hua · New balance Rs 5,600 · Kohasar Mart',
      );
      expect(
        receiptMessage(
          type: EntryType.paymentReceived,
          amountPaisa: 120000,
          newBalancePaisa: -5000,
          shopName: '',
        ),
        'Rs 1,200 payment mili, shukriya · Advance Rs 50',
      );
    });
  });

  group('digestText', () {
    test('count and amount, or count only when amounts are hidden', () {
      expect(
        digestText(count: 8, totalPaisa: 3450000, showAmounts: true).title,
        'Aaj 8 customers ko remind karna hai · Rs 34,500 expected',
      );
      expect(
        digestText(count: 1, totalPaisa: 100, showAmounts: false).title,
        'Aaj 1 customer ko remind karna hai',
      );
    });
  });
}
