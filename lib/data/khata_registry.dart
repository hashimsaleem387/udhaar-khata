import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../models/shop_info.dart';

/// Remembers which khatas are on this phone and which one is open.
///
/// Every shop has its OWN database file (one per account), so the
/// customers of two shops can never get mixed. One more file, the "phone
/// khata", is for someone who has not made a shop yet: it is the file the
/// app always used (`udhaar_khata.db`).
///
/// This list lives in its own small database, `udhaar_khata_shops.db`.
class KhataRegistry {
  KhataRegistry({this.factoryOverride, this.folderOverride});

  static final KhataRegistry instance = KhataRegistry();

  static const String fileName = 'udhaar_khata_shops.db';

  /// The file used before shops existed.
  static const String firstLocalFile = 'udhaar_khata.db';

  /// Only set by tests.
  final DatabaseFactory? factoryOverride;
  final String? folderOverride;

  Future<Database>? _opening;

  Future<Database> get _db => _opening ??= _open().catchError((Object error) {
    _opening = null;
    throw error;
  });

  Future<Database> _open() async {
    final DatabaseFactory factory =
        factoryOverride ?? (kIsWeb ? databaseFactoryFfiWeb : databaseFactory);
    final String path = kIsWeb
        ? fileName
        : join(folderOverride ?? await factory.getDatabasesPath(), fileName);
    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE shops (
              shop_id  TEXT NOT NULL,
              uid      TEXT NOT NULL,
              file     TEXT NOT NULL,
              info     TEXT NOT NULL,
              is_member INTEGER NOT NULL DEFAULT 1,
              PRIMARY KEY (shop_id, uid)
            )
          ''');
          await db.execute(
            'CREATE TABLE notes (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
        },
      ),
    );
  }

  Future<void> close() async {
    final Future<Database>? opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }

  // --------------------------------------------------------------- notes

  Future<String?> note(String key) async {
    final rows = await (await _db).query(
      'notes',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setNote(String key, String? value) async {
    final Database db = await _db;
    if (value == null) {
      await db.delete('notes', where: 'key = ?', whereArgs: [key]);
    } else {
      await db.insert('notes', {
        'key': key,
        'value': value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  // ------------------------------------------------------ the open khata

  static const String _activeShop = 'activeShop';
  static const String _activeUid = 'activeUid';
  static const String _localFile = 'localFile';

  /// The open shop and whose account it is, or null = the phone khata.
  Future<({String shopId, String uid})?> active() async {
    final String? shopId = await note(_activeShop);
    final String? uid = await note(_activeUid);
    return shopId == null || uid == null ? null : (shopId: shopId, uid: uid);
  }

  /// The database file to use now (also asked by the daily background job).
  Future<String> activeFile() async {
    final open = await active();
    if (open != null) {
      final String? file = await fileOf(open.shopId, open.uid);
      if (file != null) return file;
    }
    return localFile();
  }

  Future<void> openShop(String shopId, String uid) async {
    final Batch batch = (await _db).batch();
    for (final (String key, String value) in [
      (_activeShop, shopId),
      (_activeUid, uid),
    ]) {
      batch.insert('notes', {
        'key': key,
        'value': value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> openLocal() async {
    await (await _db).delete(
      'notes',
      where: 'key IN (?, ?)',
      whereArgs: [_activeShop, _activeUid],
    );
  }

  // ---------------------------------------------------- the phone khata

  /// The file of the khata that is not in any shop.
  Future<String> localFile() async => await note(_localFile) ?? firstLocalFile;

  /// The phone khata now lives in a shop. Its file is KEPT, untouched, as
  /// a safety copy; the phone khata starts again as a new, empty file.
  /// [movedFile] is the file that was moved: calling this twice for the
  /// same file changes nothing.
  Future<void> retireLocalFile(String movedFile, {DateTime? now}) async {
    if (await localFile() != movedFile) return;
    final int stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    await setNote('kept.$movedFile', '$stamp');
    await setNote(_localFile, 'udhaar_khata_phone_$stamp.db');
  }

  // --------------------------------------------------------------- shops

  /// The database file of a shop for this account, or null.
  Future<String?> fileOf(String shopId, String uid) async {
    final rows = await (await _db).query(
      'shops',
      columns: ['file'],
      where: 'shop_id = ? AND uid = ?',
      whereArgs: [shopId, uid],
    );
    return rows.isEmpty ? null : rows.first['file'] as String;
  }

  /// Adds a shop, or updates its details. The file never changes.
  /// [file] is only for adopting a file that already exists.
  Future<void> saveShop(String uid, ShopInfo info, {String? file}) async {
    await (await _db).rawInsert(
      'INSERT INTO shops (shop_id, uid, file, info, is_member) '
      'VALUES (?, ?, ?, ?, 1) '
      'ON CONFLICT(shop_id, uid) DO UPDATE SET '
      'info = excluded.info, is_member = 1',
      [
        info.id,
        uid,
        file ?? 'khata_${info.id}_$uid.db',
        jsonEncode(info.toJson()),
      ],
    );
  }

  /// No longer a member (removed by the owner).
  Future<void> markRemoved(String shopId, String uid) async {
    await (await _db).update(
      'shops',
      {'is_member': 0},
      where: 'shop_id = ? AND uid = ?',
      whereArgs: [shopId, uid],
    );
  }

  /// The account was deleted: forgets its shops and notes. Returns the
  /// khata files that belonged to it.
  Future<List<String>> forgetAccount(String uid) async {
    final Database db = await _db;
    final rows = await db.query(
      'shops',
      columns: ['file'],
      where: 'uid = ?',
      whereArgs: [uid],
    );
    await db.delete('shops', where: 'uid = ?', whereArgs: [uid]);
    await db.delete(
      'notes',
      where: 'key IN (?, ?)',
      whereArgs: ['creating.$uid', 'joining.$uid'],
    );
    return [for (final row in rows) row['file'] as String];
  }

  /// The shops of ONE account (never those of another account that used
  /// this phone).
  Future<List<ShopInfo>> shopsOf(String uid) async {
    final rows = await (await _db).query(
      'shops',
      where: 'uid = ? AND is_member = 1',
      whereArgs: [uid],
    );
    final List<ShopInfo> shops = [
      for (final row in rows)
        ShopInfo.fromJson(
          row['shop_id'] as String,
          jsonDecode(row['info'] as String) as Map<String, Object?>,
        ),
    ];
    return shops
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }
}
