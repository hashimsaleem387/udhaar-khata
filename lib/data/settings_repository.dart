import 'package:sqflite/sqflite.dart';

import '../models/app_settings.dart';
import 'app_database.dart';

/// Loads and saves the shop's settings (the `app_settings` table).
class SettingsRepository {
  SettingsRepository(this._db);

  static final SettingsRepository instance = SettingsRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// Loads the settings. Anything never saved uses its default.
  Future<AppSettings> load() async => loadFrom(await _db.database);

  /// The same, but inside an open transaction (used by other repositories).
  static Future<AppSettings> loadFrom(DatabaseExecutor db) async {
    final List<Map<String, Object?>> rows = await db.query('app_settings');
    return AppSettings.fromMap({
      for (final Map<String, Object?> row in rows)
        row['key'] as String: row['value'] as String,
    });
  }

  /// Saves every setting. "Replace" overwrites a key that already exists.
  Future<void> save(AppSettings settings) async {
    final Database db = await _db.database;
    // A batch sends all the rows to the database in one go.
    final Batch batch = db.batch();
    settings.toMap().forEach((key, value) {
      batch.insert('app_settings', {
        'key': key,
        'value': value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    await batch.commit(noResult: true);
  }
}
