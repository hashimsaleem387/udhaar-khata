import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/utils/pakistani_phone.dart';
import '../models/activity_log_entry.dart';
import 'customer_cache.dart';
import 'default_templates.dart';
import 'sync_tables.dart';

// The database tables, and how to upgrade an old database to the new
// tables WITHOUT losing anyone's data.
//
// Version history:
//   1  customers + transactions (whole rupees)
//   2  ledger in paisa, soft delete, promises, reminders, templates,
//      activity log, settings, and cached balances on customers
//   3  customers.open_credits: cached unpaid udhaar with due dates
//   4  reminders.promise_id
//   5  reminders.rule_key (an automatic reminder is never made twice)
//   6  sync between phones: uids, who/when stamps, entry versions,
//      outbox and triggers (see sync_tables.dart), entry items

/// The newest version. Raise it (and add a step in `upgradeSchema`)
/// whenever the tables change.
const int schemaVersion = 6;

/// The customer columns added in version 2. Used both to make a new
/// table and to add the columns to an old one, so they always match.
const List<String> _customerColumnsV2 = [
  'alt_phone TEXT',
  'address TEXT',
  'notes TEXT',
  'is_archived INTEGER NOT NULL DEFAULT 0',
  'credit_limit_paisa INTEGER',
  'default_due_days INTEGER',
  'fixed_monthly_due_day INTEGER',
  'reminders_enabled INTEGER NOT NULL DEFAULT 1',
  "preferred_channel TEXT NOT NULL DEFAULT 'whatsapp'",
  "message_language TEXT NOT NULL DEFAULT 'romanUrdu'",
  "tags TEXT NOT NULL DEFAULT '[]'",
  // Cached numbers (see customer_cache.dart).
  'balance_paisa INTEGER NOT NULL DEFAULT 0',
  'oldest_unpaid_at TEXT',
  'last_activity_at TEXT',
  'last_payment_at TEXT',
];

/// Customer columns added in version 3.
const List<String> _customerColumnsV3 = [
  "open_credits TEXT NOT NULL DEFAULT '[]'",
];

/// Builds a brand-new database (first install).
Future<void> createSchema(Database db, int version) async {
  await db.execute('''
    CREATE TABLE customers (
      id          INTEGER PRIMARY KEY AUTOINCREMENT,
      name        TEXT NOT NULL,
      phone       TEXT,
      created_at  TEXT NOT NULL,
      ${[..._customerColumnsV2, ..._customerColumnsV3].join(',\n      ')}
    )
  ''');
  await _createV2Tables(db);
  await _upgradeV3ToV4(db);
  await _upgradeV4ToV5(db);
  await createSyncTables(db);
}

/// Upgrades an older database step by step, e.g. 1 -> 2 -> 3.
/// sqflite runs this inside a transaction: if any step fails, NOTHING
/// changes and the old data stays exactly as it was.
Future<void> upgradeSchema(Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 2) await _upgradeV1ToV2(db);
  if (oldVersion < 3) await _upgradeV2ToV3(db);
  if (oldVersion < 4) await _upgradeV3ToV4(db);
  if (oldVersion < 5) await _upgradeV4ToV5(db);
  if (oldVersion < 6) await createSyncTables(db);

  // Fill in the cached numbers with the newest rules, then note the
  // upgrade in the activity log.
  await refreshAllCustomerCaches(db);
  await db.insert('activity_log', {
    'timestamp': DateTime.now().toIso8601String(),
    'action': ActivityAction.databaseUpgrade,
    'new_value': jsonEncode({'from': oldVersion, 'to': newVersion}),
  });
}

Future<void> _upgradeV2ToV3(Database db) async {
  for (final String column in _customerColumnsV3) {
    await db.execute('ALTER TABLE customers ADD COLUMN $column');
  }
}

/// Version 4: each reminder can belong to a promise, so the promise's
/// reminders can be cancelled or moved together with it.
Future<void> _upgradeV3ToV4(Database db) async {
  await db.execute(
    'ALTER TABLE reminders ADD COLUMN promise_id INTEGER '
    'REFERENCES payment_promises(id) ON DELETE SET NULL',
  );
  await db.execute(
    'CREATE INDEX idx_reminders_promise ON reminders(promise_id)',
  );
}

/// Version 5: automatic reminders remember which rule made them. The
/// UNIQUE index means a customer can't get the same rule's reminder twice
/// (e.g. "6 days overdue" planned again every time the app opens).
/// Rows without a rule key (promise, single, bulk) are not affected.
Future<void> _upgradeV4ToV5(Database db) async {
  await db.execute('ALTER TABLE reminders ADD COLUMN rule_key TEXT');
  await db.execute(
    'CREATE UNIQUE INDEX idx_reminders_rule '
    'ON reminders(customer_id, rule_key) WHERE rule_key IS NOT NULL',
  );
}

Future<void> _upgradeV1ToV2(Database db) async {
  // 1. Customers: add the new columns. Existing rows get the defaults.
  for (final String column in _customerColumnsV2) {
    await db.execute('ALTER TABLE customers ADD COLUMN $column');
  }

  // 2. Phones: "0300-1234567" -> "+923001234567".
  final List<Map<String, Object?>> phones = await db.query(
    'customers',
    columns: ['id', 'phone'],
    where: 'phone IS NOT NULL',
  );
  for (final Map<String, Object?> row in phones) {
    final String? normalized = PakistaniPhone.normalize(row['phone'] as String);
    // A number that can't be read is kept exactly as it was.
    if (normalized == null) continue;
    await db.update(
      'customers',
      {'phone': normalized},
      where: 'id = ?',
      whereArgs: [row['id']],
    );
  }

  // 3. Make the new tables, then copy every old entry into the ledger:
  //    'gave' -> 'creditGiven', 'got' -> 'paymentReceived',
  //    rupees x 100 = paisa, and the old day gets the time 12:00.
  //    Old udhaar is due 7 days later (the default).
  //    The ids stay the same.
  await _createV2Tables(db);
  await db.execute('''
    INSERT INTO ledger_entries
      (id, customer_id, type, amount_paisa, note, created_at, due_date)
    SELECT id,
           customer_id,
           CASE type WHEN 'gave' THEN 'creditGiven'
                     ELSE 'paymentReceived' END,
           amount * 100,
           note,
           date || 'T12:00:00.000',
           CASE type WHEN 'gave' THEN date(date, '+7 days')
                     ELSE NULL END
    FROM transactions
  ''');

  // 4. The old table is no longer needed (its data is in the ledger now).
  //    The cached balances are filled in at the end of `upgradeSchema`.
  await db.execute('DROP TABLE transactions');
}

/// All the tables that are new in version 2, plus their indexes and the
/// default reminder templates.
Future<void> _createV2Tables(Database db) async {
  // The khata itself. Deleting a customer deletes their entries
  // (ON DELETE CASCADE); deleting a single entry only hides it.
  await db.execute('''
    CREATE TABLE ledger_entries (
      id            INTEGER PRIMARY KEY AUTOINCREMENT,
      customer_id   INTEGER NOT NULL
                    REFERENCES customers(id) ON DELETE CASCADE,
      type          TEXT NOT NULL CHECK (type IN
                      ('creditGiven', 'paymentReceived',
                       'writeOff', 'adjustment')),
      amount_paisa  INTEGER NOT NULL CHECK (amount_paisa > 0 OR
                      (type = 'adjustment' AND amount_paisa != 0)),
      note          TEXT,
      created_at    TEXT NOT NULL,
      due_date      TEXT,
      promise_id    INTEGER
                    REFERENCES payment_promises(id) ON DELETE SET NULL,
      is_deleted    INTEGER NOT NULL DEFAULT 0,
      edited_at     TEXT,
      edit_reason   TEXT
    )
  ''');

  await db.execute('''
    CREATE TABLE payment_promises (
      id                    INTEGER PRIMARY KEY AUTOINCREMENT,
      customer_id           INTEGER NOT NULL
                            REFERENCES customers(id) ON DELETE CASCADE,
      entry_id              INTEGER
                            REFERENCES ledger_entries(id) ON DELETE SET NULL,
      amount_paisa          INTEGER NOT NULL CHECK (amount_paisa > 0),
      promised_at           TEXT NOT NULL,
      status                TEXT NOT NULL DEFAULT 'pending' CHECK (status IN
                              ('pending', 'kept', 'partiallyKept', 'broken',
                               'rescheduled', 'cancelled')),
      reschedule_count      INTEGER NOT NULL DEFAULT 0,
      remind_owner          INTEGER NOT NULL DEFAULT 1,
      remind_customer       INTEGER NOT NULL DEFAULT 0,
      pre_reminder_minutes  TEXT NOT NULL DEFAULT '[]',
      created_at            TEXT NOT NULL,
      resolved_at           TEXT
    )
  ''');

  await db.execute('''
    CREATE TABLE reminder_templates (
      id          INTEGER PRIMARY KEY AUTOINCREMENT,
      name        TEXT NOT NULL,
      language    TEXT NOT NULL,
      tone        TEXT NOT NULL,
      body        TEXT NOT NULL,
      is_default  INTEGER NOT NULL DEFAULT 0
    )
  ''');

  // One row per "bulk reminders" run.
  await db.execute('''
    CREATE TABLE reminder_batches (
      id           INTEGER PRIMARY KEY AUTOINCREMENT,
      created_at   TEXT NOT NULL,
      source       TEXT NOT NULL,
      channel      TEXT NOT NULL,
      total_count  INTEGER NOT NULL,
      sent_count   INTEGER NOT NULL DEFAULT 0,
      is_finished  INTEGER NOT NULL DEFAULT 0
    )
  ''');

  await db.execute('''
    CREATE TABLE reminders (
      id                INTEGER PRIMARY KEY AUTOINCREMENT,
      customer_id       INTEGER NOT NULL
                        REFERENCES customers(id) ON DELETE CASCADE,
      scheduled_at      TEXT NOT NULL,
      channel           TEXT NOT NULL,
      template_id       INTEGER
                        REFERENCES reminder_templates(id) ON DELETE SET NULL,
      rendered_message  TEXT NOT NULL,
      kind              TEXT NOT NULL,
      status            TEXT NOT NULL DEFAULT 'scheduled',
      bulk_batch_id     INTEGER
                        REFERENCES reminder_batches(id) ON DELETE SET NULL,
      sent_at           TEXT
    )
  ''');

  // Append-only proof of every change. No link to `customers` on
  // purpose: the log must survive even if a customer is deleted.
  await db.execute('''
    CREATE TABLE activity_log (
      id           INTEGER PRIMARY KEY AUTOINCREMENT,
      timestamp    TEXT NOT NULL,
      action       TEXT NOT NULL,
      customer_id  INTEGER,
      entry_id     INTEGER,
      old_value    TEXT,
      new_value    TEXT
    )
  ''');

  // Settings as simple "key -> value" rows.
  await db.execute('''
    CREATE TABLE app_settings (
      key    TEXT PRIMARY KEY,
      value  TEXT NOT NULL
    )
  ''');

  // Indexes make searching these columns fast (like a book's index),
  // so screens never have to read every row.
  const List<String> indexes = [
    'CREATE INDEX idx_customers_archived ON customers(is_archived)',
    'CREATE INDEX idx_customers_phone ON customers(phone)',
    'CREATE INDEX idx_ledger_customer ON ledger_entries(customer_id, created_at)',
    'CREATE INDEX idx_ledger_created ON ledger_entries(created_at)',
    'CREATE INDEX idx_ledger_due ON ledger_entries(due_date)',
    'CREATE INDEX idx_promises_customer ON payment_promises(customer_id)',
    'CREATE INDEX idx_promises_status ON payment_promises(status, promised_at)',
    'CREATE INDEX idx_reminders_customer ON reminders(customer_id)',
    'CREATE INDEX idx_reminders_status ON reminders(status, scheduled_at)',
    'CREATE INDEX idx_log_customer ON activity_log(customer_id, timestamp)',
  ];
  for (final String sql in indexes) {
    await db.execute(sql);
  }

  for (final template in defaultTemplates) {
    await db.insert('reminder_templates', template.toMap());
  }
}
