import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../models/activity_log_entry.dart';
import '../models/app_settings.dart';
import '../services/backup_format.dart';
import 'activity_log_repository.dart';
import 'app_database.dart';
import 'backup_repository.dart';
import 'customer_cache.dart';
import 'schema.dart';
import 'sync_store.dart';
import 'sync_tables.dart';

// Adds a whole khata (this phone's own khata, or a backup file) to a
// shop's khata.
//
//   * Every customer, entry and promise has a fixed uid. One that is
//     already in the shop is never added again, so doing this twice (or
//     again after it was cut off) makes no duplicates.
//   * Something that is NEWER in the shop is never overwritten.
//   * Everything happens in one transaction, and the customers, entries
//     and total balance are compared before it is saved. If they don't
//     match, nothing at all is changed.

/// The three numbers that must be the same before and after a move.
class KhataTotals {
  final int customers;

  /// Entries that count (deleted ones are kept too, but not counted).
  final int entries;
  final int balancePaisa;

  const KhataTotals({
    required this.customers,
    required this.entries,
    required this.balancePaisa,
  });

  static const KhataTotals zero = KhataTotals(
    customers: 0,
    entries: 0,
    balancePaisa: 0,
  );

  @override
  bool operator ==(Object other) =>
      other is KhataTotals &&
      other.customers == customers &&
      other.entries == entries &&
      other.balancePaisa == balancePaisa;

  @override
  int get hashCode => Object.hash(customers, entries, balancePaisa);

  @override
  String toString() =>
      '$customers customers, $entries entries, $balancePaisa paisa';
}

/// Adds up a khata. With [customerUids] and [entryUids], only those are
/// counted (to find a moved khata again inside a bigger shop).
Future<KhataTotals> khataTotals(
  DatabaseExecutor db, {
  Set<String>? customerUids,
  Set<String>? entryUids,
}) async {
  int customers = 0;
  for (final row in await db.query('customers', columns: ['uid'])) {
    if (customerUids == null || customerUids.contains(row['uid'])) customers++;
  }
  int entries = 0;
  int balance = 0;
  for (final row in await db.query(
    'ledger_entries',
    columns: ['uid', 'type', 'amount_paisa'],
    where: 'is_deleted = 0',
  )) {
    if (entryUids != null && !entryUids.contains(row['uid'])) continue;
    entries++;
    balance += _signed(row);
  }
  return KhataTotals(
    customers: customers,
    entries: entries,
    balancePaisa: balance,
  );
}

/// Udhaar and adjustments add to the balance; payments and write-offs
/// take away (the same rule as `LedgerEntry.signedAmountPaisa`).
int _signed(Map<String, Object?> row) {
  final int amount = row['amount_paisa'] as int;
  final bool minus =
      row['type'] == 'paymentReceived' || row['type'] == 'writeOff';
  return minus ? -amount : amount;
}

/// A khata to add: all its tables, plus its entry history if known.
class KhataSource {
  final BackupSummary tables;

  /// Rows of `entry_versions` (empty for a backup file).
  final List<Map<String, Object?>> versions;

  const KhataSource(this.tables, {this.versions = const []});

  /// Reads a whole khata from its database, with its history.
  static Future<KhataSource> read(AppDatabase database) async {
    // Changes still waiting become history first.
    await SyncStore(database).drainOutbox(inShop: false);
    final String json = await BackupRepository(database).exportJson();
    final Database db = await database.database;
    return KhataSource(
      decodeBackup(json, currentSchemaVersion: schemaVersion),
      versions: await db.query('entry_versions', orderBy: 'at, version_uid'),
    );
  }

  KhataTotals get totals {
    int entries = 0;
    int balance = 0;
    for (final row in tables.tables['ledger_entries']!) {
      if (row['is_deleted'] == 1) continue;
      entries++;
      balance += _signed(row);
    }
    return KhataTotals(
      customers: tables.count('customers'),
      entries: entries,
      balancePaisa: balance,
    );
  }
}

class KhataMergeResult {
  /// The khata that was added, and the same khata found inside the shop.
  final KhataTotals before;
  final KhataTotals after;

  /// The whole shop, after adding.
  final KhataTotals shop;

  final int newCustomers;
  final int newEntries;

  /// Things that were newer in the shop, so the shop's version stayed.
  final int keptNewer;

  /// Which customers and entries were in the khata that was added.
  final Set<String> customerUids;
  final Set<String> entryUids;

  const KhataMergeResult({
    required this.before,
    required this.after,
    required this.shop,
    required this.newCustomers,
    required this.newEntries,
    required this.keptNewer,
    required this.customerUids,
    required this.entryUids,
  });
}

/// The numbers did not match, so nothing was changed.
class KhataMismatchException implements Exception {
  final KhataTotals before;
  final KhataTotals after;
  const KhataMismatchException(this.before, this.after);

  @override
  String toString() =>
      'The numbers did not match, so nothing was changed. '
      'Before: $before. After: $after.';
}

/// Adds [source] to the shop khata in [target], signed as [me].
/// [knownPeople]: account ids already known in this shop, so "added by"
/// stays right when a shop's own backup is restored.
Future<KhataMergeResult> mergeKhata(
  AppDatabase target, {
  required KhataSource source,
  required String me,
  Set<String> knownPeople = const {},
  DateTime? now,
}) async {
  // Changes still waiting in the shop become history first, so the
  // "which one is newer" check sees them.
  await SyncStore(target).drainOutbox(inShop: false);
  final Database db = await target.database;
  return db.transaction((txn) async {
    // Written by hand here, so the change triggers must stay quiet.
    await txn.update('sync_control', {'applying': 1});
    final KhataMergeResult result = await _Merge(txn, source, me, {
      ...knownPeople,
      me,
    }, (now ?? DateTime.now()).toIso8601String()).run();
    await txn.update('sync_control', {'applying': 0});
    return result;
  });
}

class _Merge {
  _Merge(this.txn, this.source, this.me, this.known, this.now);

  final Transaction txn;
  final KhataSource source;
  final String me;
  final Set<String> known;
  final String now;

  List<Map<String, Object?>> _rows(String table) =>
      source.tables.tables[table]!;

  // Row number in the source -> row number / uid in the shop.
  final Map<int, int> customerIds = {};
  final Map<int, String> customerUids = {};
  final Map<int, int> promiseIds = {};
  final Map<int, String> promiseUids = {};
  final Map<int, int> entryIds = {};
  final Map<int, String> entryUids = {};
  final Set<int> changedCustomers = {};
  int newCustomers = 0;
  int newEntries = 0;
  int keptNewer = 0;

  Future<KhataMergeResult> run() async {
    final bool shopWasEmpty = (await txn.query('customers', limit: 1)).isEmpty;

    await _customers();
    await _promises();
    await _entries();
    await _linkPromises();
    for (final int id in changedCustomers) {
      await refreshCustomerCache(txn, id);
    }
    final Map<int, int> templates = await _templates();
    await _reminders(templates);
    await _activityLog();
    if (shopWasEmpty) await _settings();

    final Set<String> customers = customerUids.values.toSet();
    final Set<String> entries = entryUids.values.toSet();
    final KhataTotals before = source.totals;
    final KhataTotals after = await khataTotals(
      txn,
      customerUids: customers,
      entryUids: entries,
    );
    // Only a newer change already in the shop may explain a difference.
    // Throwing undoes the whole transaction.
    if (after != before && keptNewer == 0) {
      throw KhataMismatchException(before, after);
    }
    await ActivityLogRepository.write(
      txn,
      action: ActivityAction.backupRestore,
      newValue: {
        'addedToShop': true,
        'customers': newCustomers,
        'entries': newEntries,
      },
    );
    return KhataMergeResult(
      before: before,
      after: after,
      shop: await khataTotals(txn),
      newCustomers: newCustomers,
      newEntries: newEntries,
      keptNewer: keptNewer,
      customerUids: customers,
      entryUids: entries,
    );
  }

  /// The row's own uid. Backups from before sync have none: then a row
  /// made at the same moment is the same row, and otherwise the uid is
  /// worked out from the row, so the same file always gives the same one.
  Future<String> _uidFor(
    String table,
    Map<String, Object?> row, {
    int? customerId,
  }) async {
    final Object? uid = row['uid'];
    if (uid is String && uid.isNotEmpty) return uid;
    final bool isCustomer = table == 'customers';
    final same = await txn.query(
      table,
      columns: ['uid'],
      where: isCustomer
          ? 'created_at = ? AND name = ?'
          : 'created_at = ? AND customer_id = ? AND amount_paisa = ?',
      whereArgs: isCustomer
          ? [row['created_at'], row['name']]
          : [row['created_at'], customerId, row['amount_paisa']],
    );
    if (same.length == 1) return same.single['uid'] as String;
    return _hash('$table|${row['id']}|${row['created_at']}');
  }

  static String _hash(String text) =>
      sha256.convert(utf8.encode(text)).toString().substring(0, 20);

  String _personOrMe(Object? uid) =>
      uid is String && known.contains(uid) ? uid : me;

  static bool _newer(Object? a, Object? b) =>
      a is String && (b is! String || a.compareTo(b) > 0);

  Future<Map<String, Object?>?> _byUid(String table, String uid) async {
    final rows = await txn.query(table, where: 'uid = ?', whereArgs: [uid]);
    return rows.isEmpty ? null : rows.first;
  }

  /// Adds or updates a customer or promise. The change time is NOW, so
  /// it is sent to the cloud, and wins over an earlier "deleted" there.
  Future<int> _upsert(
    String table,
    String uid,
    Map<String, Object?> row,
    Map<String, Object?> values, {
    Map<String, Object?> Function()? onNew,
  }) async {
    final Map<String, Object?>? here = await _byUid(table, uid);
    final Map<String, Object?> all = {
      ...values,
      'uid': uid,
      'updated_by': me,
      'updated_at': now,
    };
    if (here == null) {
      return txn.insert(table, {...all, ...?onNew?.call()});
    }
    final int id = here['id'] as int;
    final bool same = values.entries.every((e) => here[e.key] == e.value);
    if (same) return id;
    if (_newer(row['updated_at'], here['updated_at'])) {
      await txn.update(table, all, where: 'id = ?', whereArgs: [id]);
    } else {
      keptNewer++;
    }
    return id;
  }

  Future<void> _customers() async {
    for (final row in _rows('customers')) {
      final int oldId = row['id'] as int;
      final String uid = await _uidFor('customers', row);
      final Map<String, Object?> values = {
        for (final String c in syncedCustomerColumns)
          if (row.containsKey(c)) c: row[c],
      };
      final int id = await _upsert(
        'customers',
        uid,
        row,
        values,
        onNew: () {
          newCustomers++;
          return {'created_by': _personOrMe(row['created_by'])};
        },
      );
      customerIds[oldId] = id;
      customerUids[oldId] = uid;
      changedCustomers.add(id);
    }
  }

  Future<void> _promises() async {
    for (final row in _rows('payment_promises')) {
      final int oldId = row['id'] as int;
      final int customerId = customerIds[row['customer_id']]!;
      final String uid = await _uidFor(
        'payment_promises',
        row,
        customerId: customerId,
      );
      promiseUids[oldId] = uid;
      promiseIds[oldId] = await _upsert('payment_promises', uid, row, {
        for (final String c in syncedPromiseColumns)
          if (row.containsKey(c)) c: row[c],
        'customer_id': customerId,
      });
    }
  }

  Future<void> _entries() async {
    final Map<String, List<Map<String, Object?>>> history = {};
    for (final v in source.versions) {
      history.putIfAbsent(v['entry_uid'] as String, () => []).add(v);
    }
    // What the shop already has, read once (much faster than asking for
    // every entry).
    final Set<Object?> here = {
      for (final r in await txn.query('ledger_entries', columns: ['uid']))
        r['uid'],
    };
    final Map<Object?, Map<String, Object?>> newest = {
      for (final v in await txn.query(
        'entry_versions',
        columns: ['version_uid', 'entry_uid', 'at', 'data'],
        orderBy: 'at, version_uid', // the last one wins
      ))
        v['entry_uid']: v,
    };
    // Entries the shop has never seen are added together at the end.
    final Batch batch = txn.batch();
    final List<int?> added = []; // the old row number, or null = a version

    for (final row in _rows('ledger_entries')) {
      final int oldId = row['id'] as int;
      final int oldCustomer = row['customer_id'] as int;
      final String uid = await _uidFor(
        'ledger_entries',
        row,
        customerId: customerIds[oldCustomer],
      );
      entryUids[oldId] = uid;

      final String data = jsonEncode({
        for (final String c in syncedEntryColumns)
          c: c == 'is_deleted' ? row[c] ?? 0 : row[c],
        'promise_uid': promiseUids[row['promise_id']],
      });
      final String at =
          (row['updated_at'] ?? row['edited_at'] ?? row['created_at'])
              as String;

      final Map<String, Object?>? latest = newest[uid];
      final List<Map<String, Object?>> versions =
          history[uid] ??
          [
            {
              // The same file always gives the same version id, so sending
              // it again can never make a second copy.
              'version_uid': _hash('$uid|$at|$data|$me'),
              'entry_uid': uid,
              'customer_uid': customerUids[oldCustomer],
              'at': at,
              'data': data,
              'prev_version_uid': latest?['version_uid'],
            },
          ];
      final String createdBy = _personOrMe(row['created_by']);

      if (latest == null && here.add(uid)) {
        for (final v in versions) {
          _addVersion(batch, v);
          added.add(null);
        }
        batch.insert('ledger_entries', {
          for (final String c in syncedEntryColumns)
            c: c == 'is_deleted' ? row[c] ?? 0 : row[c],
          'customer_id': customerIds[oldCustomer],
          'promise_id': promiseIds[row['promise_id']],
          'uid': uid,
          'version_uid': versions.last['version_uid'],
          'created_by': createdBy,
          'updated_by': me,
          'updated_at': versions.last['at'],
        });
        added.add(oldId);
        newEntries++;
        continue;
      }

      if (latest != null && latest['data'] != data) {
        if (_newer(at, latest['at'])) {
          final Batch one = txn.batch();
          for (final v in versions) {
            _addVersion(one, v);
          }
          await one.commit(noResult: true);
        } else {
          keptNewer++;
        }
      }
      await SyncStore.writeLatestVersion(txn, uid);
      final Map<String, Object?>? now = await _byUid('ledger_entries', uid);
      if (now == null) continue; // still in the batch: found by the check
      entryIds[oldId] = now['id'] as int;
      changedCustomers.add(now['customer_id'] as int);
      if (here.add(uid)) {
        newEntries++;
        await txn.update(
          'ledger_entries',
          {'created_by': createdBy},
          where: 'id = ?',
          whereArgs: [now['id']],
        );
      }
    }

    final List<Object?> ids = await batch.commit();
    for (final (int i, int? oldId) in added.indexed) {
      if (oldId != null) entryIds[oldId] = ids[i]! as int;
    }
  }

  /// Saved as mine and "not sent yet": the cloud only accepts history in
  /// the name of whoever sends it.
  void _addVersion(Batch batch, Map<String, Object?> v) => batch.insert(
    'entry_versions',
    {...v, 'author_uid': me, 'uploaded': 0},
    conflictAlgorithm: ConflictAlgorithm.ignore,
  );

  /// Promises point at their entry; both exist now.
  Future<void> _linkPromises() async {
    for (final row in _rows('payment_promises')) {
      final int? entryId = entryIds[row['entry_id']];
      if (entryId == null) continue;
      await txn.update(
        'payment_promises',
        {'entry_id': entryId},
        where: 'id = ? AND entry_id IS NULL',
        whereArgs: [promiseIds[row['id']]],
      );
    }
  }

  // ---- Things that stay on this phone (not sent to the cloud) ----

  Future<Map<int, int>> _templates() async {
    final Map<int, int> ids = {};
    for (final row in _rows('reminder_templates')) {
      final same = await txn.query(
        'reminder_templates',
        columns: ['id'],
        where: 'name = ? AND language = ? AND tone = ? AND body = ?',
        whereArgs: [row['name'], row['language'], row['tone'], row['body']],
      );
      ids[row['id'] as int] = same.isNotEmpty
          ? same.first['id'] as int
          : await txn.insert('reminder_templates', {
              ...await _known('reminder_templates', row),
              'is_default': 0,
            });
    }
    return ids;
  }

  Future<void> _reminders(Map<int, int> templates) async {
    final Map<int, int> batches = {};
    for (final row in _rows('reminder_batches')) {
      batches[row['id'] as int] = await _addOnce('reminder_batches', row, [
        'created_at',
        'source',
      ]);
    }
    for (final row in _rows('reminders')) {
      await _addOnce(
        'reminders',
        {
          ...row,
          'customer_id': customerIds[row['customer_id']],
          'template_id': templates[row['template_id']],
          'promise_id': promiseIds[row['promise_id']],
          'bulk_batch_id': batches[row['bulk_batch_id']],
        },
        ['customer_id', 'scheduled_at', 'kind', 'channel'],
      );
    }
  }

  Future<void> _activityLog() async {
    for (final row in _rows('activity_log')) {
      await _addOnce(
        'activity_log',
        {
          ...row,
          'customer_id': customerIds[row['customer_id']],
          'entry_id': entryIds[row['entry_id']],
        },
        ['timestamp', 'action'],
      );
    }
  }

  /// Adds a row unless one with the same [keys] is there. Returns its id.
  Future<int> _addOnce(
    String table,
    Map<String, Object?> row,
    List<String> keys,
  ) async {
    final same = await txn.query(
      table,
      columns: ['id'],
      where: keys.map((k) => '$k IS ?').join(' AND '),
      whereArgs: [for (final String k in keys) row[k]],
      limit: 1,
    );
    if (same.isNotEmpty) return same.first['id'] as int;
    return txn.insert(
      table,
      await _known(table, row),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  final Map<String, Set<String>> _columns = {};

  /// Only the columns this app version has, without the old row number.
  Future<Map<String, Object?>> _known(
    String table,
    Map<String, Object?> row,
  ) async {
    final Set<String> columns = _columns[table] ??= {
      for (final c in await txn.rawQuery('PRAGMA table_info($table)'))
        c['name'] as String,
    };
    return {
      for (final e in row.entries)
        if (e.key != 'id' && columns.contains(e.key)) e.key: e.value,
    };
  }

  /// A new shop takes over the khata's settings (due days, payment
  /// details...). Its name and phone are what was typed for the shop.
  Future<void> _settings() async {
    const Set<String> skip = {
      'shopName',
      'shopPhone',
      // These belong to the phone: an old backup must never quietly turn
      // off the app lock.
      ...AppSettings.phoneKeys,
    };
    for (final row in _rows('app_settings')) {
      if (skip.contains(row['key'])) continue;
      await txn.insert('app_settings', {
        'key': row['key'],
        'value': row['value'],
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }
}
