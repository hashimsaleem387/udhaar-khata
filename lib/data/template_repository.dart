import 'package:sqflite/sqflite.dart';

import '../models/reminder_template.dart';
import 'app_database.dart';

/// Loads the reminder message templates.
/// (Adding, editing and deleting them comes with the Reminders Center.)
class TemplateRepository {
  TemplateRepository(this._db);

  static final TemplateRepository instance = TemplateRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// All templates, grouped by language, then friendly -> firm -> final.
  Future<List<ReminderTemplate>> getTemplates() async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'reminder_templates',
      orderBy: 'language, id',
    );
    return rows.map(ReminderTemplate.fromMap).toList();
  }
}
