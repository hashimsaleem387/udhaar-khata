import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/data/promise_repository.dart';
import 'package:udhaar_khata/data/reminder_repository.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/payment_promise.dart';
import 'package:udhaar_khata/models/reminder.dart';

/// The whole "Customer kab dega?" flow on a real SQLite database:
/// udhaar with a promise -> reminders planned -> payment keeps it.
///
/// Promises are far in the future (2030), because reminders are only
/// planned for times after the real "now".
void main() {
  late Directory tempDir;
  late AppDatabase appDb;
  late LedgerRepository ledger;
  late PromiseRepository promises;
  late ReminderRepository reminders;
  late int ali;

  final DateTime given = DateTime(2026, 12, 1, 10);
  final DateTime promisedAt = DateTime(2030, 1, 10, 19);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('udhaar_promise_');
    appDb = AppDatabase(
      factoryOverride: databaseFactoryFfi,
      pathOverride: join(tempDir.path, 'promise.db'),
    );
    ledger = LedgerRepository(appDb);
    promises = PromiseRepository(appDb);
    reminders = ReminderRepository(appDb);
    ali = await CustomerRepository(appDb).insertCustomer(
      Customer(
        name: 'Ali Raza',
        phone: '+923451234567',
        createdAt: DateTime(2026, 11, 1),
      ),
    );
  });

  tearDown(() async {
    await appDb.close();
    tempDir.deleteSync(recursive: true);
  });

  /// Rs 1,000 udhaar, promised for 10 Jan 2030 7 PM, with a reminder
  /// 1 day before as well.
  Future<int> giveWithPromise() => ledger.addEntry(
    LedgerEntry(
      customerId: ali,
      type: EntryType.creditGiven,
      amountPaisa: 100000,
      createdAt: given,
    ),
    promise: PaymentPromise(
      customerId: ali,
      amountPaisa: 100000,
      promisedAt: promisedAt,
      remindCustomer: true,
      preReminderOffsets: const [Duration(days: 1)],
      createdAt: given,
    ),
  );

  test('udhaar with a promise: linked, due that day, 2 reminders', () async {
    final int entryId = await giveWithPromise();

    final PaymentPromise promise = (await promises.nextPendingFor(ali))!;
    expect(promise.entryId, entryId);
    final LedgerEntry entry = (await ledger.getEntries(ali)).single;
    expect(entry.promiseId, promise.id);
    expect(entry.dueDate, DateTime(2030, 1, 10));

    final List<Reminder> planned = await reminders.upcoming(given);
    expect(planned.map((r) => r.scheduledAt), [
      DateTime(2030, 1, 9, 19),
      promisedAt,
    ]);
    expect(planned.every((r) => r.promiseId == promise.id), isTrue);
    expect(planned.first.renderedMessage, contains('Ali Raza'));
    expect(planned.first.renderedMessage, contains('1,000'));
  });

  test('paying in full keeps the promise and cancels its reminders', () async {
    await giveWithPromise();
    await ledger.addEntry(
      LedgerEntry(
        customerId: ali,
        type: EntryType.paymentReceived,
        amountPaisa: 100000,
        createdAt: DateTime(2026, 12, 5),
      ),
    );

    expect(await promises.nextPendingFor(ali), isNull);
    final List<PaymentPromise> all = await promises.getForCustomer(ali);
    expect(all.single.status, PromiseStatus.kept);
    expect(await reminders.upcoming(given), isEmpty);
  });

  test('moving a promise: old one "rescheduled", new one counts +1, '
      'udhaar due on the new day', () async {
    await giveWithPromise();
    final PaymentPromise old = (await promises.nextPendingFor(ali))!;
    final DateTime later = DateTime(2030, 2, 1, 10);
    await promises.reschedule(old, later);

    final PaymentPromise moved = (await promises.nextPendingFor(ali))!;
    expect(moved.promisedAt, later);
    expect(moved.rescheduleCount, 1);
    expect(
      (await promises.getPromise(old.id!))!.status,
      PromiseStatus.rescheduled,
    );
    expect((await ledger.getEntries(ali)).single.dueDate, DateTime(2030, 2, 1));
    // Only the new promise's reminders are left.
    final List<Reminder> planned = await reminders.upcoming(given);
    expect(planned.every((r) => r.promiseId == moved.id), isTrue);
    expect(planned.last.scheduledAt, later);
  });

  test('a promise with nothing paid is broken after the grace day', () async {
    await giveWithPromise();
    // 1 grace day (the default): 11 Jan is still waiting, 12 Jan is not.
    expect(await promises.evaluateAll(now: DateTime(2030, 1, 11, 12)), isEmpty);
    final List<PaymentPromise> changed = await promises.evaluateAll(
      now: DateTime(2030, 1, 12),
    );
    expect(changed.single.status, PromiseStatus.broken);
    expect(await promises.countBroken(ali), 1);
  });

  test('cancelling removes the promise reminders', () async {
    await giveWithPromise();
    await promises.cancel((await promises.nextPendingFor(ali))!);
    expect(await promises.nextPendingFor(ali), isNull);
    expect(await reminders.upcoming(given), isEmpty);
  });
}
