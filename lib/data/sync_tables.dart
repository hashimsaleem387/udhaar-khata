import 'package:sqflite/sqflite.dart';

// The local side of "sync with my brother's phone".
//
// How it works, in short:
//   * Every customer, entry and promise gets a `uid`: a random id that is
//     the same on every phone (the normal `id` numbers are different on
//     each phone, so they can't be shared).
//   * Database TRIGGERS notice every change (from any screen) and write a
//     line in `sync_outbox`. No screen has to remember to "sync".
//   * The sync service reads the outbox, saves a new VERSION of each
//     changed entry in `entry_versions` (append-only history: nothing is
//     ever overwritten), and sends the changes to Firestore.
//   * Changes coming FROM the other phone are written while
//     `sync_control.applying = 1`, so the triggers ignore them (otherwise
//     they would be sent straight back).

/// Customer columns that are shared between phones. (The cached balance
/// columns are NOT shared: each phone works them out from the entries.)
const List<String> syncedCustomerColumns = [
  'name',
  'phone',
  'alt_phone',
  'address',
  'notes',
  'created_at',
  'is_archived',
  'credit_limit_paisa',
  'default_due_days',
  'fixed_monthly_due_day',
  'reminders_enabled',
  'preferred_channel',
  'message_language',
  'tags',
];

/// Entry columns that make up one version of an entry. `customer_id` and
/// `promise_id` are local numbers, so they are shared as uids instead.
const List<String> syncedEntryColumns = [
  'type',
  'amount_paisa',
  'note',
  'created_at',
  'due_date',
  'is_deleted',
  'edited_at',
  'edit_reason',
  'items',
];

/// Promise columns that are shared (`customer_id` and `entry_id` are
/// shared as uids).
const List<String> syncedPromiseColumns = [
  'amount_paisa',
  'promised_at',
  'status',
  'reschedule_count',
  'remind_owner',
  'remind_customer',
  'pre_reminder_minutes',
  'created_at',
  'resolved_at',
];

/// The time, as ISO text in local time ("2026-12-21T19:01:05.123"),
/// written by SQLite itself inside the triggers.
const String _now = "strftime('%Y-%m-%dT%H:%M:%f', 'now', 'localtime')";
const String _actor = '(SELECT actor_uid FROM sync_control WHERE id = 1)';
const String _notApplying =
    '(SELECT applying FROM sync_control WHERE id = 1) = 0';

/// A new random uid made by SQLite: 20 hex letters.
const String _newUid = 'lower(hex(randomblob(10)))';

/// "Did any of these columns really change?" for an UPDATE trigger.
String _changed(List<String> columns) =>
    '(${columns.map((c) => 'OLD.$c IS NOT NEW.$c').join(' OR ')})';

/// Makes the sync tables and triggers (database version 6).
Future<void> createSyncTables(DatabaseExecutor db) async {
  // New columns on the shared tables.
  const Map<String, List<String>> newColumns = {
    'customers': ['uid', 'created_by', 'updated_by', 'updated_at'],
    'ledger_entries': [
      'uid',
      'created_by',
      'updated_by',
      'updated_at',
      'version_uid',
      'items',
    ],
    'payment_promises': ['uid', 'updated_by', 'updated_at'],
  };
  for (final MapEntry<String, List<String>> table in newColumns.entries) {
    for (final String column in table.value) {
      await db.execute('ALTER TABLE ${table.key} ADD COLUMN $column TEXT');
    }
    // Every existing row gets its uid now.
    await db.execute(
      'UPDATE ${table.key} SET uid = $_newUid WHERE uid IS NULL',
    );
    await db.execute(
      'CREATE UNIQUE INDEX idx_${table.key}_uid ON ${table.key}(uid)',
    );
  }

  // One row: is a change from the other phone being written right now,
  // and who is signed in on this phone.
  await db.execute('''
    CREATE TABLE sync_control (
      id         INTEGER PRIMARY KEY CHECK (id = 1),
      applying   INTEGER NOT NULL DEFAULT 0,
      actor_uid  TEXT
    )
  ''');
  await db.insert('sync_control', {'id': 1, 'applying': 0});

  // Changes waiting to be turned into versions / sent.
  await db.execute('''
    CREATE TABLE sync_outbox (
      seq        INTEGER PRIMARY KEY AUTOINCREMENT,
      kind       TEXT NOT NULL,
      local_id   INTEGER,
      ref_uid    TEXT,
      actor_uid  TEXT,
      at         TEXT NOT NULL
    )
  ''');

  // The full history of every entry. Rows are only ever ADDED.
  await db.execute('''
    CREATE TABLE entry_versions (
      version_uid       TEXT PRIMARY KEY,
      entry_uid         TEXT NOT NULL,
      customer_uid      TEXT NOT NULL,
      author_uid        TEXT,
      at                TEXT NOT NULL,
      data              TEXT NOT NULL,
      prev_version_uid  TEXT,
      uploaded          INTEGER NOT NULL DEFAULT 0
    )
  ''');
  await db.execute(
    'CREATE INDEX idx_versions_entry ON entry_versions(entry_uid, at)',
  );

  // Small "key -> value" store for sync: shop id, members, cursors.
  await db.execute('''
    CREATE TABLE sync_meta (
      key    TEXT PRIMARY KEY,
      value  TEXT NOT NULL
    )
  ''');

  await _createTriggers(db);

  // Every entry that already exists gets its first version (its
  // history starts here). The sync service makes them on first run.
  await db.execute('''
    INSERT INTO sync_outbox (kind, local_id, at)
    SELECT 'entry', id, COALESCE(edited_at, created_at)
    FROM ledger_entries ORDER BY id
  ''');
}

Future<void> _createTriggers(DatabaseExecutor db) async {
  // tableName -> (outbox kind, shared columns, stamp created_by?)
  const List<(String, String, List<String>, bool)> tables = [
    ('customers', 'customer', syncedCustomerColumns, true),
    (
      'ledger_entries',
      'entry',
      [...syncedEntryColumns, 'customer_id', 'promise_id'],
      true,
    ),
    (
      'payment_promises',
      'promise',
      [...syncedPromiseColumns, 'customer_id', 'entry_id'],
      false,
    ),
  ];

  for (final (
        String table,
        String kind,
        List<String> columns,
        bool hasCreatedBy,
      )
      in tables) {
    final String createdBy = hasCreatedBy
        ? 'created_by = COALESCE(created_by, $_actor),'
        : '';
    // A new row: give it a uid, note who made it, put it in the outbox.
    await db.execute('''
      CREATE TRIGGER trg_${table}_insert AFTER INSERT ON $table
      WHEN $_notApplying
      BEGIN
        UPDATE $table SET
          uid = COALESCE(uid, $_newUid),
          $createdBy
          updated_by = $_actor,
          updated_at = $_now
        WHERE id = NEW.id;
        INSERT INTO sync_outbox (kind, local_id, actor_uid, at)
        VALUES ('$kind', NEW.id, $_actor, $_now);
      END
    ''');
    // A changed row (only when a shared column really changed).
    await db.execute('''
      CREATE TRIGGER trg_${table}_update
      AFTER UPDATE OF ${columns.join(', ')} ON $table
      WHEN $_notApplying AND ${_changed(columns)}
      BEGIN
        UPDATE $table SET updated_by = $_actor, updated_at = $_now
        WHERE id = NEW.id;
        INSERT INTO sync_outbox (kind, local_id, actor_uid, at)
        VALUES ('$kind', NEW.id, $_actor, $_now);
      END
    ''');
  }

  // A customer deleted forever: tell the other phone too.
  await db.execute('''
    CREATE TRIGGER trg_customers_delete AFTER DELETE ON customers
    WHEN $_notApplying AND OLD.uid IS NOT NULL
    BEGIN
      INSERT INTO sync_outbox (kind, ref_uid, actor_uid, at)
      VALUES ('customerDelete', OLD.uid, $_actor, $_now);
    END
  ''');
}
