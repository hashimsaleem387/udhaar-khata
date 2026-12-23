import 'dart:convert';
import 'dart:typed_data';

import '../data/app_database.dart';
import '../data/backup_repository.dart';
import '../data/khata_merge.dart';
import '../data/khata_registry.dart';
import '../data/sync_store.dart';
import 'sync/shop_sync.dart';

/// Moves the phone's own khata into the open shop:
///   1. a backup is saved on the phone,
///   2. it is added to the shop, and the numbers are compared,
///   3. once uploaded, the shop is read back from the cloud and compared
///      again.
/// The old file is never deleted, whatever happens.
class KhataMover {
  KhataMover._();

  static final KhataRegistry _registry = KhataRegistry.instance;

  static const String _backupNote = 'backupBeforeMove';

  /// Runs [job] on the phone khata (only while a shop is open: otherwise
  /// that file is already in use as the open khata).
  static Future<T> _withPhoneKhata<T>(
    Future<T> Function(AppDatabase db, String file) job,
  ) async {
    final String file = await _registry.localFile();
    final AppDatabase db = AppDatabase.file(file);
    try {
      return await job(db, file);
    } finally {
      await db.close();
    }
  }

  static Future<KhataTotals> phoneTotals() =>
      _withPhoneKhata((db, _) async => khataTotals(await db.database));

  /// Saves the phone khata as a backup file in the app's own storage.
  static Future<void> backUp({DateTime? now}) =>
      _withPhoneKhata((db, file) async {
        final DateTime at = now ?? DateTime.now();
        final String json = await BackupRepository(db).exportJson(now: at);
        final String name =
            'udhaar_khata_before_move_${at.millisecondsSinceEpoch}.json';
        await db.writeFileNextToDatabase(
          name,
          Uint8List.fromList(utf8.encode(json)),
        );
        // Read it back: a backup that can't be read is no backup.
        final Uint8List? saved = await db.readFileNextToDatabase(name);
        if (saved == null || utf8.decode(saved) != json) {
          throw const ShopSyncException(
            'Could not save the backup, so nothing was moved.',
          );
        }
        await _registry.setNote(_backupNote, name);
      });

  /// The last backup made by [backUp], to share it. Null if none.
  static Future<Uint8List?> lastBackup() async {
    final String? name = await _registry.note(_backupNote);
    return name == null
        ? null
        : AppDatabase.instance.readFileNextToDatabase(name);
  }

  /// Backs up, then adds the phone khata to the open shop. Throws, with
  /// nothing changed, if the numbers don't match. Safe to run again.
  static Future<KhataMergeResult> move() async {
    await backUp();
    final (KhataSource source, String file) = await _withPhoneKhata(
      (db, file) async => (await KhataSource.read(db), file),
    );
    final KhataMergeResult result = await ShopSync.instance.addKhata(source);
    await _registry.retireLocalFile(file);
    return result;
  }

  /// Adds up the moved khata as it is IN THE CLOUD now, by downloading it
  /// into an empty temporary database, like a new phone would.
  static Future<KhataTotals> cloudTotals(KhataMergeResult moved) async {
    final AppDatabase temporary = AppDatabase.file(
      'udhaar_khata_cloud_check.db',
    );
    try {
      await temporary.deleteFile(); // left over from a cut-off check
      await ShopSync.instance.downloadInto(SyncStore(temporary));
      return await khataTotals(
        await temporary.database,
        customerUids: moved.customerUids,
        entryUids: moved.entryUids,
      );
    } finally {
      await temporary.deleteFile();
    }
  }
}
