import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../core/utils/safe_log.dart';
import 'khata_registry.dart';
import 'schema.dart';

/// Opens the app's database on the phone (or in the browser on the web),
/// so everything works offline and survives closing the app.
///
/// Use the one shared copy: `AppDatabase.instance`.
/// Tests make their own copy with a test database factory and path.
class AppDatabase {
  AppDatabase({this.factoryOverride, this.pathOverride}) : _file = null;

  /// One fixed file (e.g. the phone khata while a shop is open).
  /// Close it when done.
  AppDatabase.file(String this._file)
    : factoryOverride = null,
      pathOverride = null;

  /// The one copy the app uses. It opens the khata that is open now (see
  /// [KhataRegistry]). To switch khata: change the registry, then
  /// [close]; the next use opens the new file.
  static final AppDatabase instance = AppDatabase();

  /// Null = whichever khata is open now.
  final String? _file;

  Future<String> _fileName() async =>
      _file ?? await KhataRegistry.instance.activeFile();

  /// Before an upgrade, the old database is copied to a file named after
  /// its version (e.g. "udhaar_khata_backup_v2.db"), so the data can be
  /// recovered even if something goes badly wrong.
  static String backupFileName(String file, int oldVersion) =>
      '${basenameWithoutExtension(file)}_backup_v$oldVersion.db';

  /// Only set by tests: a different database engine and file to use.
  final DatabaseFactory? factoryOverride;
  final String? pathOverride;

  /// The database while it is opening / once it is open.
  Future<Database>? _opening;

  /// Gives the open database, opening it the first time it is needed.
  Future<Database> get database async {
    final Future<Database> opening = _openOnce();
    final Database db = await opening;
    // Second safety net: if the database was closed under us (e.g. by
    // another part of the app in the same process), open it again
    // instead of failing every save. Checked at most every 2 seconds, so
    // busy screens stay fast.
    final DateTime now = DateTime.now();
    if (_checkedAt != null &&
        now.difference(_checkedAt!) < const Duration(seconds: 2) &&
        db.isOpen) {
      return db;
    }
    if (await _stillOpen(db)) {
      _checkedAt = now;
      return db;
    }
    _checkedAt = null;
    debugPrint('Database was closed; opening it again.');
    // Let sqflite forget the dead connection, so it really opens anew.
    try {
      await db.close();
    } catch (error, stack) {
      logError('Closing the dead database connection', error, stack);
    }
    if (identical(_opening, opening)) _opening = null;
    return _openOnce();
  }

  /// Opens the database the first time; later calls get the same one.
  Future<Database> _openOnce() {
    // `??=` means: only start opening it if we haven't already.
    return _opening ??= _open().catchError((Object error) {
      // Opening failed: forget it, so the next call tries again.
      _opening = null;
      throw error;
    });
  }

  DateTime? _checkedAt;

  /// A tiny query that fails if the connection was closed.
  static Future<bool> _stillOpen(Database db) async {
    if (!db.isOpen) return false;
    try {
      await db.rawQuery('SELECT 1');
      return true;
    } on DatabaseException catch (error) {
      if (error.isDatabaseClosedError()) return false;
      rethrow;
    }
  }

  /// Closes the database (used by tests and when restoring a backup).
  Future<void> close() async {
    final Future<Database>? opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }

  /// Deletes this database's file. Only for temporary files.
  Future<void> deleteFile() async {
    await close();
    await _databaseFactory.deleteDatabase(
      pathOverride ?? await _filePath(await _fileName()),
    );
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
    final String path = pathOverride ?? await _filePath(await _fileName());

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
    final String path = pathOverride ?? await _filePath(await _fileName());
    // Make sure the newest changes are in the main file.
    await (await database).rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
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
      final String path = await _siblingPath(name);
      if (!await _databaseFactory.databaseExists(path)) return null;
      return await _databaseFactory.readDatabaseBytes(path);
    } catch (error, stack) {
      logError('Read a kept file', error, stack);
      return null;
    }
  }

  /// Where a file called `name` goes: the database's own folder.
  Future<String> _siblingPath(String name) async {
    final String? testPath = pathOverride;
    return testPath == null ? _filePath(name) : join(dirname(testPath), name);
  }

  /// Reads the version of the database file at `path` without changing
  /// anything.
  static Future<int> peekVersion(DatabaseFactory factory, String path) async {
    // The web can't open a second connection (see below).
    if (kIsWeb) return versionInFile(await factory.readDatabaseBytes(path));
    final Database peek = await factory.openDatabase(
      path,
      // singleInstance: false = its OWN connection. Without this, sqflite
      // gives back the app's open connection, and closing the peek closed
      // the app's database too (then every save failed).
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      return await peek.getVersion();
    } finally {
      await peek.close();
    }
  }

  /// The version written in a database file: SQLite keeps it in bytes
  /// 60 to 63 of the file ("user version"). 0 if there is none.
  @visibleForTesting
  static int versionInFile(Uint8List bytes) =>
      bytes.length < 64 ? 0 : ByteData.sublistView(bytes, 60, 64).getUint32(0);

  /// If the saved database is older than this app version, copies it to
  /// a backup file BEFORE the upgrade runs.
  Future<void> _backupIfUpgrading(DatabaseFactory factory, String path) async {
    // Tests pass their own path; they don't need a backup file.
    if (pathOverride != null) return;
    try {
      if (!await factory.databaseExists(path)) return; // first install

      final int oldVersion = await peekVersion(factory, path);
      if (oldVersion == 0 || oldVersion >= schemaVersion) return;

      final Uint8List bytes = await factory.readDatabaseBytes(path);
      await factory.writeDatabaseBytes(
        await _filePath(backupFileName(path, oldVersion)),
        bytes,
      );
      debugPrint('Database v$oldVersion backed up before upgrading.');
    } catch (error, stack) {
      // A failed backup must not stop the app from opening. The upgrade
      // itself is still all-or-nothing, so no data can be half-changed.
      logError('Could not back up the database', error, stack);
    }
  }
}
