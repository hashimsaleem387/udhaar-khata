import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/reminder.dart';
import 'package:udhaar_khata/models/reminder_channel.dart';
import 'package:udhaar_khata/models/reminder_item.dart';
import 'package:udhaar_khata/services/reminder_sender.dart';
import 'package:udhaar_khata/services/send_queue_controller.dart';

/// The send queue: open WhatsApp, come back = sent, next person.
/// WhatsApp and the database are replaced by fakes that note what
/// happened.
void main() {
  ReminderItem item(int id, {String? phone = '+923001234567'}) {
    return ReminderItem(
      Reminder(
        id: id,
        customerId: id,
        scheduledAt: DateTime(2026, 12, 20),
        channel: ReminderChannel.whatsapp,
        renderedMessage: 'Hi $id',
        kind: ReminderKind.bulk,
        status: ReminderStatus.due,
      ),
      Customer(id: id, name: 'C$id', phone: phone, createdAt: DateTime(2026)),
    );
  }

  late List<String> log;

  SendQueueController queue(
    List<ReminderItem> items, {
    int alreadySent = 0,
    int? total,
  }) {
    return SendQueueController(
      items,
      alreadySent: alreadySent,
      total: total,
      // Opening fails for customers without a phone.
      open: (i) async => i.customer.phone != null,
      markSent: (r) async => log.add('sent ${r.id}'),
      markSkipped: (r) async => log.add('skipped ${r.id}'),
      markFailed: (r) async => log.add('failed ${r.id}'),
    );
  }

  setUp(() => log = []);

  test('open, come back = sent, then the next person', () async {
    final SendQueueController q = queue([item(1), item(2)]);
    expect(q.progressLabel, '0 / 2 sent');

    await q.openCurrent();
    expect(q.waitingForReturn, isTrue);
    expect(q.current!.reminder.id, 1); // still person 1 until we return

    await q.onReturned();
    expect(log, ['sent 1']);
    expect(q.current!.reminder.id, 2);
    expect(q.progressLabel, '1 / 2 sent');

    await q.openCurrent();
    await q.onReturned();
    expect(q.isFinished, isTrue);
    expect(q.progress, 1);
    expect(q.sentCount, 2);
  });

  test('coming back without opening does not count as sent', () async {
    final SendQueueController q = queue([item(1)]);
    await q.onReturned();
    expect(log, isEmpty);
    expect(q.current!.reminder.id, 1);
  });

  test('skip moves on; a failed open is noted and skipped', () async {
    final SendQueueController q = queue([item(1), item(2, phone: null)]);
    await q.skip();
    expect(log, ['skipped 1']);
    await q.openCurrent(); // no phone -> cannot open
    expect(log, ['skipped 1', 'failed 2']);
    expect(q.isFinished, isTrue);
    expect(q.skippedCount, 1);
    expect(q.failedCount, 1);
    expect(q.sentCount, 0);
  });

  test('a resumed bulk run counts the ones sent before', () async {
    final SendQueueController q = queue(
      [item(8), item(9)],
      alreadySent: 5,
      total: 7,
    );
    expect(q.progressLabel, '5 / 7 sent');
    await q.openCurrent();
    await q.onReturned();
    expect(q.progressLabel, '6 / 7 sent');
  });

  test('ReminderSender: today\'s senders open apps; future ones are off', () {
    expect(
      ReminderSender.forChannel(ReminderChannel.whatsapp),
      isA<WhatsAppDeepLinkSender>(),
    );
    expect(
      ReminderSender.forChannel(ReminderChannel.sms),
      isA<SmsIntentSender>(),
    );
    expect(const WhatsAppDeepLinkSender().isAutomatic, isFalse);
    expect(const CloudWhatsAppSender().isAvailable, isFalse);
    expect(const SmsGatewaySender().isAvailable, isFalse);
    expect(
      () => const CloudWhatsAppSender().send(phone: '1', message: 'x'),
      throwsUnsupportedError,
    );
  });
}
