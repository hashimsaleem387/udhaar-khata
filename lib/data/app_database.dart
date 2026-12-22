import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'schema.dart';

/// Opens the app's database on the phone (or in the browser on the web),
/// so everything works offline and survives closing the app.
///
/// Use the one shared copy: `AppDatabase.instance`.
/// Tests make their own copy with a test database factory and path.
class AppDatabase {
  AppDatabase({this.factoryOverride, this.pathOverride});

  /// The one copy the app uses.
  static final AppDatabase instance = AppDatabase();

  /// File name of the database.
  static const String fileName = 'udhaar_khata.db';

  /// Before an upgrade, the old database is copied to a file named after
  /// its version (e.g. "udhaar_khata_backup_v2.db"), so the data can be
  /// recovered even if something goes badly wrong.
  static String backupFileName(int oldVersion) =>
      'udhaar_khata_backup_v$oldVersion.db';

  /// Only set by tests: a different database engine and file to use.
  final DatabaseFactory? factoryOverride;
  final String? pathOverride;

  /// The database while it is opening / once it is open.
  Future<Database>? _opening;

  /// Gives the open database, opening it the first time it is needed.
  Future<Database> get database {
    // `??=` means: only start opening it if we haven't already.
    return _opening ??= _open().catchError((Object error) {
      // Opening failed: forget it, so the next call tries again.
      _opening = null;
      throw error;
    });
  }

  /// Closes the database (used by tests and when restoring a backup).
  Future<void> close() async {
    final Future<Database>? opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }

  /// Which "engine" to use: SQLite in WebAssembly on the web, the normal
  /// sqflite on Android/iOS, or the one a test passed in.
  DatabaseFactory get _databaseFactory =>
      factoryOverride ?? (kIsWeb ? databaseFactoryFfiWeb : databaseFactory);

  Future<String> _filePath(String name) async {
    // On the web there are no folders: the name is enough.
    if (kIsWeb) return name;
    return join(await _databaseFactory.getDatabasesPath(), name);
  }

  Future<Database> _open() async {
    final DatabaseFactory factory = _databaseFactory;
    final String path = pathOverride ?? await _filePath(fileName);

    await _backupIfUpgrading(factory, path);

    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        // SQLite only checks the links between tables (and deletes linked
        // rows) when this is ON. It must be set every time it opens.
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: createSchema,
        onUpgrade: upgradeSchema,
      ),
    );
  }

  /// The copy kept just before a restore replaces everything.
  static const String beforeRestoreFileName = 'udhaar_khata_before_restore.db';

  /// Copies the whole database file to `name` (next to it). Used before
  /// a restore, so the old data can still be recovered if needed.
  Future<void> saveCopyAs(String name) async {
    final DatabaseFactory factory = _databaseFactory;
    final String? testPath = pathOverride;
    final String path = testPath ?? await _filePath(fileName);
    final Uint8List bytes = await factory.readDatabaseBytes(path);
    await factory.writeDatabaseBytes(await _siblingPath(name), bytes);
  }

  /// Saves any file (e.g. a backup) in the app's own storage, next to
  /// the database. Other apps can't see it, and it stays until the app
  /// is uninstalled.
  Future<void> writeFileNextToDatabase(String name, Uint8List bytes) async =>
      _databaseFactory.writeDatabaseBytes(await _siblingPath(name), bytes);

  /// Reads a file saved by [writeFileNextToDatabase] (null if missing).
  Future<Uint8List?> readFileNextToDatabase(String name) async {
    try {
      return await _databaseFactory.readDatabaseBytes(await _siblingPath(name));
    } catch (_) {
      return null;
    }
  }

  /// Where a file called `name` goes: the database's own folder.
  Future<String> _siblingPath(String name) async {
    final String? testPath = pathOverride;
    return testPath == null ? _filePath(name) : join(dirname(testPath), name);
  }

  /// If the saved database is older than this app version, copies it to
  /// a backup file BEFORE the upgrade runs.
  Future<void> _backupIfUpgrading(DatabaseFactory factory, String path) async {
    // Tests pass their own path; they don't need a backup file.
    if (pathOverride != null) return;
    try {
      if (!await factory.databaseExists(path)) return; // first install

      // Peek at the version without changing anything.
      final Database peek = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: true),
      );
      final int oldVersion = await peek.getVersion();
      await peek.close();
      if (oldVersion == 0 || oldVersion >= schemaVersion) return;

      final Uint8List bytes = await factory.readDatabaseBytes(path);
      await factory.writeDatabaseBytes(
        await _filePath(backupFileName(oldVersion)),
        bytes,
      );
      debugPrint('Database v$oldVersion backed up before upgrading.');
    } catch (error) {
      // A failed backup must not stop the app from opening. The upgrade
      // itself is still all-or-nothing, so no data can be half-changed.
      debugPrint('Could not back up the database: $error');
    }
  }
}
