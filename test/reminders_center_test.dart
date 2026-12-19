import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/auto_reminder_repository.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/data/reminder_batch_repository.dart';
import 'package:udhaar_khata/data/reminder_repository.dart';
import 'package:udhaar_khata/data/settings_repository.dart';
import 'package:udhaar_khata/data/template_repository.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/message_language.dart';
import 'package:udhaar_khata/models/reminder.dart';
import 'package:udhaar_khata/models/reminder_batch.dart';
import 'package:udhaar_khata/models/reminder_channel.dart';
import 'package:udhaar_khata/models/reminder_item.dart';
import 'package:udhaar_khata/models/reminder_template.dart';

/// The Reminders Center on a real SQLite database.
///
/// Ali gets Rs 1,000 udhaar on 1 Dec 2026, so it is due on 8 Dec (the
/// shop default of 7 days). The tests pass their own "now".
void main() {
  late Directory tempDir;
  late AppDatabase appDb;
  late CustomerRepository customers;
  late LedgerRepository ledger;
  late ReminderRepository reminders;
  late AutoReminderRepository auto;
  late int ali;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('udhaar_reminders_');
    appDb = AppDatabase(
      factoryOverride: databaseFactoryFfi,
      pathOverride: join(tempDir.path, 'reminders.db'),
    );
    customers = CustomerRepository(appDb);
    ledger = LedgerRepository(appDb);
    reminders = ReminderRepository(appDb);
    auto = AutoReminderRepository(appDb);
    ali = await customers.insertCustomer(
      Customer(
        name: 'Ali Raza',
        phone: '+923451234567',
        createdAt: DateTime(2026, 11, 1),
      ),
    );
    await ledger.addEntry(
      LedgerEntry(
        customerId: ali,
        type: EntryType.creditGiven,
        amountPaisa: 100000,
        createdAt: DateTime(2026, 12, 1, 10),
      ),
    );
  });

  tearDown(() async {
    await appDb.close();
    tempDir.deleteSync(recursive: true);
  });

  /// Ali's reminders, oldest first.
  Future<List<Reminder>> aliReminders() async {
    final List<ReminderItem> items = await reminders.history(customerId: ali);
    return items.map((i) => i.reminder).toList().reversed.toList();
  }

  test('plans one reminder per rule, only once', () async {
    // 7 Dec: 1 day before the due date.
    expect(await auto.planToday(now: DateTime(2026, 12, 7, 8)), 1);
    expect(await auto.planToday(now: DateTime(2026, 12, 7, 18)), 0);

    final Reminder r = (await aliReminders()).single;
    expect(r.kind, ReminderKind.dueDate);
    expect(r.ruleKey, 'before:2026-12-08');
    // Queued for the daily list time (10 AM).
    expect(r.scheduledAt, DateTime(2026, 12, 7, 10));
    // Roman Urdu friendly template, filled in.
    expect(r.renderedMessage, contains('Ali Raza'));
    expect(r.renderedMessage, contains('Rs 1,000'));
    expect(r.renderedMessage, contains('8 Dec 2026'));
  });

  test('a newer automatic reminder replaces an unsent older one', () async {
    await auto.planToday(now: DateTime(2026, 12, 7, 8));
    await auto.planToday(now: DateTime(2026, 12, 8, 8)); // the due date
    final List<Reminder> all = await aliReminders();
    expect(all.map((r) => r.status), [
      ReminderStatus.cancelled,
      ReminderStatus.scheduled,
    ]);
    final List<ReminderItem> queue = await reminders.dueQueue(
      DateTime(2026, 12, 8, 12),
    );
    expect(queue.single.reminder.ruleKey, 'due:2026-12-08');
  });

  test('at most N reminders per customer in a week', () async {
    await SettingsRepository(
      appDb,
    ).save(const AppSettings(maxRemindersPerCustomerPerWeek: 1));
    await auto.planToday(now: DateTime(2026, 12, 7, 8));
    final Reminder first = (await aliReminders()).single;
    await reminders.markSent(first, ReminderChannel.whatsapp);

    // Due date: already 1 sent this week, so nothing new.
    expect(await auto.planToday(now: DateTime(2026, 12, 8, 8)), 0);
  });

  test('paying in full cancels unsent automatic reminders', () async {
    await auto.planToday(now: DateTime(2026, 12, 8, 8));
    await ledger.addEntry(
      LedgerEntry(
        customerId: ali,
        type: EntryType.paymentReceived,
        amountPaisa: 100000,
        createdAt: DateTime(2026, 12, 8, 11),
      ),
    );
    expect((await aliReminders()).single.status, ReminderStatus.cancelled);
    expect(await reminders.dueQueue(DateTime(2026, 12, 8, 12)), isEmpty);
    // And no new ones: Ali owes nothing.
    expect(await auto.planToday(now: DateTime(2026, 12, 11, 8)), 0);
  });

  test('turning reminders off for a customer cancels and stops them', () async {
    await auto.planToday(now: DateTime(2026, 12, 8, 8));
    await customers.updateManyDueSettings([ali], remindersEnabled: false);
    expect((await aliReminders()).single.status, ReminderStatus.cancelled);
    expect(await auto.planToday(now: DateTime(2026, 12, 11, 8)), 0);
    final Customer updated = (await customers.getCustomer(ali))!;
    expect(updated.remindersEnabled, isFalse);
  });

  test('overdue reminders use the firm tone on the 2nd step', () async {
    // 14 Dec = 6 days overdue = 2nd overdue reminder.
    await auto.planToday(now: DateTime(2026, 12, 14, 8));
    final Reminder r = (await aliReminders()).single;
    expect(r.kind, ReminderKind.overdue);
    expect(r.renderedMessage, contains('6 din se pending'));
  });

  test('preview counts tomorrow without planning anything', () async {
    final ({int count, int totalPaisa}) p = await auto.previewFor(
      DateTime(2026, 12, 8),
    );
    expect(p.count, 1);
    expect(p.totalPaisa, 100000);
    expect(await aliReminders(), isEmpty);
  });

  test('bulk batch: sent and skipped people finish the run', () async {
    final ReminderBatchRepository batches = ReminderBatchRepository(appDb);
    final int sara = await customers.insertCustomer(
      Customer(
        name: 'Sara',
        phone: '+923001112223',
        createdAt: DateTime(2026, 11, 1),
      ),
    );
    final int id = await batches.createBatch(
      source: 'Overdue only',
      channel: ReminderChannel.sms,
      reminders: [
        for (final int c in [ali, sara])
          Reminder(
            customerId: c,
            scheduledAt: DateTime(2026, 12, 20),
            channel: ReminderChannel.sms,
            renderedMessage: 'Hi',
            kind: ReminderKind.bulk,
          ),
      ],
    );
    final List<ReminderItem> open = await batches.openItems(id);
    expect(open.map((i) => i.customer.name), ['Ali Raza', 'Sara']);
    // Bulk reminders are not in "Due today".
    expect(await reminders.dueQueue(DateTime(2026, 12, 20, 12)), isEmpty);

    await reminders.markSent(open[0].reminder, ReminderChannel.sms);
    ReminderBatch b = (await batches.getBatch(id))!;
    expect(b.sentCount, 1);
    expect(b.isFinished, isFalse);

    await reminders.markSkipped(open[1].reminder);
    b = (await batches.getBatch(id))!;
    expect(b.isFinished, isTrue);
    expect(await batches.openItems(id), isEmpty);
  });

  test('a planned single reminder is due once its time passes', () async {
    await reminders.addManual(
      Reminder(
        customerId: ali,
        scheduledAt: DateTime(2026, 12, 9, 15),
        channel: ReminderChannel.whatsapp,
        renderedMessage: 'Kal aa jana',
        kind: ReminderKind.manual,
      ),
    );
    expect(await reminders.dueQueue(DateTime(2026, 12, 9, 14)), isEmpty);
    expect(await reminders.dueQueue(DateTime(2026, 12, 9, 16)), hasLength(1));
    expect(await reminders.lastSentFor(ali), isNull);
  });

  test('templates can be added, edited and deleted', () async {
    final TemplateRepository templates = TemplateRepository(appDb);
    final int before = (await templates.getTemplates()).length;
    final int id = await templates.addTemplate(
      const ReminderTemplate(
        name: 'Urdu firm',
        language: MessageLanguage.urdu,
        tone: TemplateTone.firm,
        body: '{name} ...',
      ),
    );
    await templates.updateTemplate(
      ReminderTemplate(
        id: id,
        name: 'Urdu firm 2',
        language: MessageLanguage.urdu,
        tone: TemplateTone.firm,
        body: '{name} !',
      ),
    );
    List<ReminderTemplate> all = await templates.getTemplates();
    expect(all, hasLength(before + 1));
    expect(all.firstWhere((t) => t.id == id).name, 'Urdu firm 2');
    await templates.deleteTemplate(id);
    all = await templates.getTemplates();
    expect(all, hasLength(before));
  });

  test('due settings for many customers', () async {
    await customers.updateManyDueSettings(
      [ali],
      defaultDueDays: () => 15,
      fixedMonthlyDueDay: null, // keep
    );
    Customer c = (await customers.getCustomer(ali))!;
    expect(c.defaultDueDays, 15);
    await customers.updateManyDueSettings([ali], defaultDueDays: () => null);
    c = (await customers.getCustomer(ali))!;
    expect(c.defaultDueDays, isNull); // back to the shop default
  });
}
