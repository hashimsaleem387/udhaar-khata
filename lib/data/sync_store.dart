import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../models/entry_version.dart';
import '../models/payment_promise.dart';
import 'app_database.dart';
import 'auto_reminder_repository.dart';
import 'customer_cache.dart';
import 'promise_repository.dart';
import 'reminder_repository.dart';
import 'sync_tables.dart';

/// One document to send to Firestore: `shops/{shop}/{collection}/{id}`.
class CloudWrite {
  final String collection;
  final String id;
  final Map<String, Object?> data;

  /// True = only change the fields given (used for "customer deleted").
  final bool merge;

  const CloudWrite(this.collection, this.id, this.data, {this.merge = false});
}

/// Firestore collection names (inside the shop).
class CloudCollections {
  static const String customers = 'customers';
  static const String entryVersions = 'entryVersions';
  static const String promises = 'promises';
}

/// What `applyBatch` did with documents from the other phone.
class ApplyResult {
  /// Local ids of customers whose khata changed.
  final Set<int> changedCustomers;

  /// Customer uids that a document needed but this phone doesn't have
  /// yet. The caller fetches them and tries those documents again.
  final Set<String> missingCustomers;

  const ApplyResult(this.changedCustomers, this.missingCustomers);
}

/// The local (SQLite) half of syncing. No Firebase in here, so it can be
/// tested on a computer.
class SyncStore {
  SyncStore(this._db);

  static final SyncStore instance = SyncStore(AppDatabase.instance);

  final AppDatabase _db;
  final Random _random = Random.secure();

  /// A new random id, the same style the database triggers make.
  String newUid() => List.generate(
    10,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  // ---------------------------------------------------------------- meta

  Future<String?> meta(String key) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'sync_meta',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setMeta(String key, String? value) async {
    final Database db = await _db.database;
    if (value == null) {
      await db.delete('sync_meta', where: 'key = ?', whereArgs: [key]);
    } else {
      await db.insert('sync_meta', {
        'key': key,
        'value': value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  /// Who is signed in on this phone: the triggers write it on every
  /// change ("added by ..."). Null when signed out.
  Future<void> setActor(String? uid) async {
    final Database db = await _db.database;
    await db.update('sync_control', {'actor_uid': uid}, where: 'id = 1');
  }

  Future<String?> actor() async {
    final Database db = await _db.database;
    return (await _first(db, 'sync_control', 'id = ?', [1]))?['actor_uid']
        as String?;
  }

  /// Is there anything in this khata? (Archived customers count too.)
  Future<bool> hasCustomers() async {
    final Database db = await _db.database;
    return (await db.query('customers', columns: ['id'], limit: 1)).isNotEmpty;
  }

  Future<bool> hasSetting(String key) async {
    final Database db = await _db.database;
    return await _first(db, 'app_settings', 'key = ?', [key]) != null;
  }

  Future<void> addSetting(String key, String value) async {
    final Database db = await _db.database;
    await db.insert('app_settings', {'key': key, 'value': value});
  }

  // -------------------------------------------------------------- outbox

  /// Turns waiting outbox lines into entry versions (the history), and
  /// returns what to send to Firestore. When not in a shop nothing is
  /// sent, but entry versions are still made, so history always works.
  ///
  /// Works in small parts: after a big khata arrives there can be many
  /// thousands of lines, and in one go every screen and every save would
  /// have to wait for the last one. [onPart] gets each part as soon as it
  /// is ready, so nothing done waits for the rest.
  Future<List<CloudWrite>> drainOutbox({
    required bool inShop,
    void Function(List<CloudWrite> part)? onPart,
  }) async {
    final Database db = await _db.database;
    final List<CloudWrite> writes = [];
    while (true) {
      final List<CloudWrite> part = [];
      if (!await _drainPart(db, part, inShop: inShop)) return writes;
      if (part.isNotEmpty) onPart?.call(part);
      writes.addAll(part);
    }
  }

  /// How many outbox lines are done before others get their turn. (Saving
  /// an entry takes several turns, so each must be very short.)
  static const int _partSize = 8;

  /// Does the oldest lines. False when there were none left.
  Future<bool> _drainPart(
    Database db,
    List<CloudWrite> writes, {
    required bool inShop,
  }) {
    return db.transaction((txn) async {
      final List<Map<String, Object?>> rows = await txn.query(
        'sync_outbox',
        orderBy: 'seq',
        limit: _partSize,
      );
      if (rows.isEmpty) return false;

      // Many lines for the same row (e.g. saved, then linked to its
      // promise) become one: the newest wins.
      final Map<String, Map<String, Object?>> latest = {};
      for (final Map<String, Object?> row in rows) {
        latest['${row['kind']}:${row['local_id'] ?? row['ref_uid']}'] = row;
      }

      for (final Map<String, Object?> row in latest.values) {
        final int? localId = row['local_id'] as int?;
        final String at = row['at'] as String;
        final String? actor = row['actor_uid'] as String?;
        switch (row['kind']) {
          case 'entry':
            final CloudWrite? write = await _makeVersion(
              txn,
              localId!,
              at: at,
              author: actor,
            );
            if (write != null && inShop) writes.add(write);
          case 'customer':
            if (!inShop) break;
            final CloudWrite? write = await _customerWrite(txn, localId!);
            if (write != null) writes.add(write);
          case 'promise':
            if (!inShop) break;
            final CloudWrite? write = await _promiseWrite(txn, localId!);
            if (write != null) writes.add(write);
          case 'customerDelete':
            if (!inShop) break;
            writes.add(
              CloudWrite(CloudCollections.customers, row['ref_uid'] as String, {
                'deleted': true,
                'updated_at': at,
                'updated_by': actor,
              }, merge: true),
            );
        }
      }
      await txn.delete(
        'sync_outbox',
        where: 'seq <= ?',
        whereArgs: [rows.last['seq']],
      );
      return true;
    });
  }

  /// Saves a new version of an entry if it really changed since its last
  /// version. Returns the version to send, or null.
  Future<CloudWrite?> _makeVersion(
    DatabaseExecutor txn,
    int entryId, {
    required String at,
    required String? author,
  }) async {
    final Map<String, Object?>? row = await _first(
      txn,
      'ledger_entries',
      'id = ?',
      [entryId],
    );
    if (row == null) return null; // deleted with its customer
    final String entryUid = row['uid'] as String;
    final String? customerUid = await _uidOf(
      txn,
      'customers',
      row['customer_id'] as int,
    );
    if (customerUid == null) return null;
    final Map<String, Object?> data = await _entryData(txn, row);
    final String dataJson = jsonEncode(data);

    final Map<String, Object?>? last = await _latestVersion(txn, entryUid);
    if (last != null && last['data'] == dataJson) return null; // no change

    // Keep versions in order even if the phone's clock went back.
    String versionAt = at;
    final String? lastAt = last?['at'] as String?;
    if (lastAt != null && versionAt.compareTo(lastAt) <= 0) {
      versionAt = DateTime.parse(
        lastAt,
      ).add(const Duration(milliseconds: 1)).toIso8601String();
    }

    final String versionUid = newUid();
    final Map<String, Object?> version = {
      'version_uid': versionUid,
      'entry_uid': entryUid,
      'customer_uid': customerUid,
      'author_uid': author,
      'at': versionAt,
      'data': dataJson,
      'prev_version_uid': last?['version_uid'],
      // Only marked "uploaded" once the cloud has confirmed it.
      'uploaded': 0,
    };
    await txn.insert('entry_versions', version);
    await txn.update(
      'ledger_entries',
      {'version_uid': versionUid},
      where: 'id = ?',
      whereArgs: [entryId],
    );
    return _versionWrite(version);
  }

  /// The shared fields of an entry, always in the same order (so two
  /// versions can be compared as text).
  Future<Map<String, Object?>> _entryData(
    DatabaseExecutor txn,
    Map<String, Object?> row,
  ) async {
    final int? promiseId = row['promise_id'] as int?;
    return {
      for (final String column in syncedEntryColumns) column: row[column],
      'promise_uid': promiseId == null
          ? null
          : await _uidOf(txn, 'payment_promises', promiseId),
    };
  }

  CloudWrite _versionWrite(Map<String, Object?> v) =>
      CloudWrite(CloudCollections.entryVersions, v['version_uid'] as String, {
        'entry_uid': v['entry_uid'],
        'customer_uid': v['customer_uid'],
        'author_uid': v['author_uid'],
        'at': v['at'],
        'data': jsonDecode(v['data'] as String),
        'prev_version_uid': v['prev_version_uid'],
      });

  Future<CloudWrite?> _customerWrite(DatabaseExecutor txn, int id) async {
    final Map<String, Object?>? row = await _first(txn, 'customers', 'id = ?', [
      id,
    ]);
    if (row == null) return null;
    return CloudWrite(CloudCollections.customers, row['uid'] as String, {
      for (final String column in syncedCustomerColumns) column: row[column],
      'created_by': row['created_by'],
      'updated_by': row['updated_by'],
      'updated_at': row['updated_at'],
      'deleted': false,
    });
  }

  Future<CloudWrite?> _promiseWrite(DatabaseExecutor txn, int id) async {
    final Map<String, Object?>? row = await _first(
      txn,
      'payment_promises',
      'id = ?',
      [id],
    );
    if (row == null) return null;
    final int? entryId = row['entry_id'] as int?;
    return CloudWrite(CloudCollections.promises, row['uid'] as String, {
      for (final String column in syncedPromiseColumns) column: row[column],
      'customer_uid': await _uidOf(txn, 'customers', row['customer_id'] as int),
      'entry_uid': entryId == null
          ? null
          : await _uidOf(txn, 'ledger_entries', entryId),
      'updated_by': row['updated_by'],
      'updated_at': row['updated_at'],
    });
  }

  // ------------------------------------------- uploading safely

  /// Everything of MINE that the cloud has not confirmed yet: used for
  /// the first upload and again at every start, so an upload that was
  /// cut off (app closed, phone off) simply continues. Every document
  /// has a fixed id, so sending one twice never makes a duplicate.
  ///
  /// Rows made before signing in are stamped as made by `me` first.
  /// Changes made by the other phone are never sent back: they are
  /// already in the cloud (and the rules only accept my own name).
  Future<List<CloudWrite>> unsentWrites(String me) async {
    final Database db = await _db.database;
    // Make the versions that are still waiting first.
    await drainOutbox(inShop: false);
    final String? confirmedUpTo = await meta(confirmedUpToKey);
    final List<CloudWrite> writes = [];
    await db.transaction((txn) async {
      await _setApplying(txn, true); // stamping is not a new change
      for (final String table in ['customers', 'ledger_entries']) {
        await txn.rawUpdate(
          'UPDATE $table SET created_by = COALESCE(created_by, ?), '
          'updated_by = COALESCE(updated_by, ?)',
          [me, me],
        );
      }
      await txn.rawUpdate(
        'UPDATE payment_promises SET updated_by = COALESCE(updated_by, ?)',
        [me],
      );
      await txn.rawUpdate(
        'UPDATE entry_versions SET author_uid = COALESCE(author_uid, ?)',
        [me],
      );
      // Rows from before sync existed have no "changed at" time yet: use
      // the time they were made (the cloud compares these times).
      for (final String table in ['customers', 'payment_promises']) {
        await txn.rawUpdate(
          'UPDATE $table SET updated_at = created_at WHERE updated_at IS NULL',
        );
      }
      await _setApplying(txn, false);

      // Customers and promises I changed after the last confirmed one.
      final String newer = confirmedUpTo == null ? '' : ' AND updated_at > ?';
      final List<Object?> args = [me, ?confirmedUpTo];
      for (final Map<String, Object?> row in await txn.query(
        'customers',
        columns: ['id'],
        where: 'updated_by = ?$newer',
        whereArgs: args,
        orderBy: 'id',
      )) {
        final CloudWrite? write = await _customerWrite(txn, row['id'] as int);
        if (write != null) writes.add(write);
      }
      for (final Map<String, Object?> row in await txn.query(
        'payment_promises',
        columns: ['id'],
        where: 'updated_by = ?$newer',
        whereArgs: args,
        orderBy: 'id',
      )) {
        final CloudWrite? write = await _promiseWrite(txn, row['id'] as int);
        if (write != null) writes.add(write);
      }
      // Entry versions: each one is kept until the cloud confirms it.
      for (final Map<String, Object?> row in await txn.query(
        'entry_versions',
        where: 'uploaded = 0 AND author_uid = ?',
        whereArgs: [me],
        orderBy: 'at, version_uid',
      )) {
        writes.add(_versionWrite(row));
      }
    });
    return writes;
  }

  /// The cloud confirmed these entry versions: never send them again.
  Future<void> markUploaded(Iterable<String> versionUids) async {
    final List<String> ids = versionUids.toList();
    if (ids.isEmpty) return;
    final Database db = await _db.database;
    await db.update(
      'entry_versions',
      {'uploaded': 1},
      where: 'version_uid IN (${List.filled(ids.length, '?').join(', ')})',
      whereArgs: ids,
    );
  }

  /// Every customer / promise change of mine up to this time (their
  /// `updated_at`) is confirmed by the cloud.
  static const String confirmedUpToKey = 'confirmedUpTo';

  Future<void> confirmUpTo(String updatedAt) async {
    final String? old = await meta(confirmedUpToKey);
    if (old == null || updatedAt.compareTo(old) > 0) {
      await setMeta(confirmedUpToKey, updatedAt);
    }
  }

  /// How many of my changes the cloud has not confirmed yet (kept on the
  /// phone, so the number survives closing the app). With `me` null (not
  /// signed in) everything made so far counts as waiting.
  Future<int> unsentCount(String? me) async {
    final Database db = await _db.database;
    final String? confirmedUpTo = me == null
        ? null
        : await meta(confirmedUpToKey);
    final String mine = me == null
        ? '1 = 1'
        : '(updated_by = ? OR updated_by IS NULL)';
    final String newer = confirmedUpTo == null
        ? ''
        : ' AND (updated_at IS NULL OR updated_at > ?)';
    final List<Object?> args = [?me, ?confirmedUpTo];
    int count = 0;
    for (final String table in ['customers', 'payment_promises']) {
      count +=
          Sqflite.firstIntValue(
            await db.rawQuery(
              'SELECT COUNT(*) FROM $table WHERE $mine$newer',
              args,
            ),
          ) ??
          0;
    }
    count +=
        Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM entry_versions WHERE uploaded = 0'
            '${me == null ? '' : ' AND (author_uid = ? OR author_uid IS NULL)'}',
            [?me],
          ),
        ) ??
        0;
    // Changes not yet turned into versions count too.
    count +=
        Sqflite.firstIntValue(
          await db.rawQuery(
            "SELECT COUNT(*) FROM sync_outbox WHERE kind = 'entry'",
          ),
        ) ??
        0;
    return count;
  }

  // ------------------------------------------- changes from the other phone

  /// Writes documents that came from Firestore into this phone's
  /// database, in one transaction. Each list holds (document id, data).
  /// [deletedCustomers]: known to be deleted in the cloud. Their entry
  /// history is still kept, in case the customer comes back.
  Future<ApplyResult> applyBatch({
    List<(String, Map<String, Object?>)> customers = const [],
    List<(String, Map<String, Object?>)> versions = const [],
    List<(String, Map<String, Object?>)> promises = const [],
    Set<String> deletedCustomers = const {},
  }) async {
    final Database db = await _db.database;
    final Set<int> changed = {};
    final Set<String> missing = {};
    bool isMissing(Object? uid) =>
        uid is String && !deletedCustomers.contains(uid);
    await db.transaction((txn) async {
      await _setApplying(txn, true);
      for (final (String uid, Map<String, Object?> doc) in customers) {
        final int? id = await _applyCustomer(txn, uid, doc);
        if (id != null) changed.add(id);
      }
      for (final (String uid, Map<String, Object?> doc) in promises) {
        final Object? result = await _applyPromise(txn, uid, doc);
        if (result is int) changed.add(result);
        if (isMissing(result)) missing.add(result as String);
      }
      for (final (String uid, Map<String, Object?> doc) in versions) {
        final Object? result = await _applyVersion(
          txn,
          uid,
          doc,
          customerDeleted: deletedCustomers.contains(doc['customer_uid']),
        );
        if (result is int) changed.add(result);
        if (isMissing(result)) missing.add(result as String);
      }
      for (final int id in changed) {
        if (await _first(txn, 'customers', 'id = ?', [id]) != null) {
          await refreshCustomerCache(txn, id);
        }
      }
      await _setApplying(txn, false);
    });

    // Promises kept? Reminders still needed? (Normal triggers are on
    // again here, so any promise outcome is shared too.)
    if (changed.isNotEmpty) {
      await db.transaction((txn) async {
        for (final int id in changed) {
          if (await _first(txn, 'customers', 'id = ?', [id]) == null) continue;
          await PromiseRepository.evaluatePending(
            txn,
            customerId: id,
            now: DateTime.now(),
          );
          await AutoReminderRepository.cancelUnneeded(txn, customerId: id);
        }
      });
    }
    return ApplyResult(changed, missing);
  }

  /// Returns the local id of a customer that changed, or null.
  Future<int?> _applyCustomer(
    DatabaseExecutor txn,
    String uid,
    Map<String, Object?> doc,
  ) async {
    final Map<String, Object?>? local = await _first(
      txn,
      'customers',
      'uid = ?',
      [uid],
    );
    if (doc['deleted'] == true) {
      if (local == null) return null;
      await txn.delete('customers', where: 'id = ?', whereArgs: [local['id']]);
      return null;
    }
    if (!_isNewer(doc['updated_at'], local?['updated_at'], local == null)) {
      return null;
    }
    final Map<String, Object?> values = {
      for (final String column in syncedCustomerColumns)
        if (doc.containsKey(column)) column: doc[column],
      'uid': uid,
      'created_by': doc['created_by'],
      'updated_by': doc['updated_by'],
      'updated_at': doc['updated_at'],
    };
    if (values['name'] == null || values['created_at'] == null) return null;
    if (local == null) {
      final int id = await txn.insert('customers', values);
      // Deleted here earlier and brought back on another phone (a restored
      // backup)? Their entries come back from the kept history.
      for (final Map<String, Object?> row in await txn.rawQuery(
        'SELECT DISTINCT entry_uid FROM entry_versions WHERE customer_uid = ?',
        [uid],
      )) {
        await writeLatestVersion(txn, row['entry_uid'] as String);
      }
      return id;
    }
    await txn.update(
      'customers',
      values,
      where: 'id = ?',
      whereArgs: [local['id']],
    );
    return local['id'] as int;
  }

  /// Returns the changed customer's local id, the uid of a missing
  /// customer, or null.
  Future<Object?> _applyVersion(
    DatabaseExecutor txn,
    String versionUid,
    Map<String, Object?> doc, {
    required bool customerDeleted,
  }) async {
    if (await _first(txn, 'entry_versions', 'version_uid = ?', [versionUid]) !=
        null) {
      return null; // already here
    }
    final String entryUid = doc['entry_uid'] as String;
    final String customerUid = doc['customer_uid'] as String;
    final int? customerId = await _idOf(txn, 'customers', customerUid);
    if (customerId == null && !customerDeleted) return customerUid;

    final Map<String, Object?> data = {
      for (final String column in syncedEntryColumns)
        column: (doc['data'] as Map?)?[column],
      'promise_uid': (doc['data'] as Map?)?['promise_uid'],
    };
    await txn.insert('entry_versions', {
      'version_uid': versionUid,
      'entry_uid': entryUid,
      'customer_uid': customerUid,
      'author_uid': doc['author_uid'],
      'at': doc['at'],
      'data': jsonEncode(data),
      'prev_version_uid': doc['prev_version_uid'],
      'uploaded': 1,
    });

    // Only the NEWEST version decides what the khata shows. If two
    // phones edited the same entry offline, both versions stay in the
    // history and the later one wins.
    final Map<String, Object?>? latest = await _latestVersion(txn, entryUid);
    if (latest?['version_uid'] != versionUid) return null;
    return writeLatestVersion(txn, entryUid);
  }

  /// Makes the khata row of an entry equal to its NEWEST version (adds the
  /// row if it is not there). Returns the customer's local id, or null if
  /// that customer is not on this phone.
  static Future<int?> writeLatestVersion(
    DatabaseExecutor txn,
    String entryUid,
  ) async {
    final Map<String, Object?>? latest = await _latestVersion(txn, entryUid);
    if (latest == null) return null;
    final int? customerId = await _idOf(
      txn,
      'customers',
      latest['customer_uid'] as String,
    );
    if (customerId == null) return null;
    final Map<String, Object?> data =
        jsonDecode(latest['data'] as String) as Map<String, Object?>;
    final String? promiseUid = data['promise_uid'] as String?;
    final Map<String, Object?> values = {
      for (final String column in syncedEntryColumns) column: data[column],
      'customer_id': customerId,
      'promise_id': promiseUid == null
          ? null
          : await _idOf(txn, 'payment_promises', promiseUid),
      'uid': entryUid,
      'version_uid': latest['version_uid'],
      'updated_by': latest['author_uid'],
      'updated_at': latest['at'],
    };
    final Map<String, Object?>? existing = await _first(
      txn,
      'ledger_entries',
      'uid = ?',
      [entryUid],
    );
    if (existing == null) {
      final Map<String, Object?>? first = await _first(
        txn,
        'entry_versions',
        'entry_uid = ?',
        [entryUid],
        orderBy: 'at, version_uid',
      );
      await txn.insert('ledger_entries', {
        ...values,
        'created_by': first?['author_uid'],
      });
    } else {
      await txn.update(
        'ledger_entries',
        values,
        where: 'id = ?',
        whereArgs: [existing['id']],
      );
      // An entry moved to another customer: refresh the old one too.
      final int oldCustomer = existing['customer_id'] as int;
      if (oldCustomer != customerId) {
        await refreshCustomerCache(txn, oldCustomer);
      }
    }
    return customerId;
  }

  Future<Object?> _applyPromise(
    DatabaseExecutor txn,
    String uid,
    Map<String, Object?> doc,
  ) async {
    final String? customerUid = doc['customer_uid'] as String?;
    if (customerUid == null) return null;
    final int? customerId = await _idOf(txn, 'customers', customerUid);
    if (customerId == null) return customerUid;

    final Map<String, Object?>? local = await _first(
      txn,
      'payment_promises',
      'uid = ?',
      [uid],
    );
    if (!_isNewer(doc['updated_at'], local?['updated_at'], local == null)) {
      return null;
    }
    final String? entryUid = doc['entry_uid'] as String?;
    final int? entryId = entryUid == null
        ? null
        : await _idOf(txn, 'ledger_entries', entryUid);
    final Map<String, Object?> values = {
      for (final String column in syncedPromiseColumns) column: doc[column],
      'customer_id': customerId,
      'entry_id': entryId,
      'uid': uid,
      'updated_by': doc['updated_by'],
      'updated_at': doc['updated_at'],
    };
    final int promiseId;
    if (local == null) {
      promiseId = await txn.insert('payment_promises', values);
    } else {
      promiseId = local['id'] as int;
      await txn.update(
        'payment_promises',
        values,
        where: 'id = ?',
        whereArgs: [promiseId],
      );
    }

    // This phone also reminds you of a pending promise (and stops
    // reminding once it is kept, broken or cancelled).
    final PaymentPromise promise = PaymentPromise.fromMap({
      ...values,
      'id': promiseId,
    });
    await ReminderRepository.cancelForPromise(txn, promiseId);
    if (promise.status == PromiseStatus.pending) {
      await ReminderRepository.createForPromise(txn, promise);
    }

    // The entry it came with may have arrived first: link them now.
    if (entryId != null) {
      final Map<String, Object?>? entry = await _first(
        txn,
        'ledger_entries',
        'id = ?',
        [entryId],
      );
      final Map<String, Object?>? version = entry == null
          ? null
          : await _latestVersion(txn, entry['uid'] as String);
      final Object? wanted = version == null
          ? null
          : (jsonDecode(version['data'] as String) as Map)['promise_uid'];
      if (wanted == uid && entry?['promise_id'] != promiseId) {
        await txn.update(
          'ledger_entries',
          {'promise_id': promiseId},
          where: 'id = ?',
          whereArgs: [entryId],
        );
      }
    }
    return customerId;
  }

  // ------------------------------------------------------------- history

  /// Every version of one entry, oldest first.
  Future<List<EntryVersion>> history(String entryUid) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'entry_versions',
      where: 'entry_uid = ?',
      whereArgs: [entryUid],
      orderBy: 'at, version_uid',
    );
    return rows.map(EntryVersion.fromRow).toList();
  }

  // ------------------------------------------------------------- helpers

  /// "Is the incoming change newer than what this phone has?"
  /// A row this phone doesn't have yet always counts as newer.
  bool _isNewer(Object? incoming, Object? local, bool isNew) {
    if (isNew) return true;
    if (incoming is! String) return false;
    if (local is! String) return true;
    return incoming.compareTo(local) > 0;
  }

  Future<void> _setApplying(DatabaseExecutor txn, bool on) =>
      txn.update('sync_control', {'applying': on ? 1 : 0}, where: 'id = 1');

  static Future<Map<String, Object?>?> _latestVersion(
    DatabaseExecutor txn,
    String entryUid,
  ) => _first(txn, 'entry_versions', 'entry_uid = ?', [
    entryUid,
  ], orderBy: 'at DESC, version_uid DESC');

  Future<String?> _uidOf(DatabaseExecutor txn, String table, int id) async =>
      (await _first(txn, table, 'id = ?', [id]))?['uid'] as String?;

  static Future<int?> _idOf(
    DatabaseExecutor txn,
    String table,
    String uid,
  ) async => (await _first(txn, table, 'uid = ?', [uid]))?['id'] as int?;

  static Future<Map<String, Object?>?> _first(
    DatabaseExecutor txn,
    String table,
    String where,
    List<Object?> args, {
    String? orderBy,
  }) async {
    final List<Map<String, Object?>> rows = await txn.query(
      table,
      where: where,
      whereArgs: args,
      orderBy: orderBy,
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }
}
