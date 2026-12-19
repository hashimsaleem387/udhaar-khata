import 'package:sqflite/sqflite.dart';

import '../models/reminder_template.dart';
import 'app_database.dart';
import 'data_changes.dart';

/// Loads, adds, edits and deletes the reminder message templates.
///
/// Deleting a template does not touch reminders made from it: they keep
/// their finished text (the database clears only their template link).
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

  /// Saves a new template and returns its id.
  Future<int> addTemplate(ReminderTemplate template) async {
    final Database db = await _db.database;
    final int id = await db.insert('reminder_templates', template.toMap());
    DataChanges.instance.notify();
    return id;
  }

  /// Saves changes to a template (the app's own ones can be edited too).
  Future<void> updateTemplate(ReminderTemplate template) async {
    final Database db = await _db.database;
    await db.update(
      'reminder_templates',
      template.toMap(),
      where: 'id = ?',
      whereArgs: [template.id],
    );
    DataChanges.instance.notify();
  }

  Future<void> deleteTemplate(int id) async {
    final Database db = await _db.database;
    await db.delete('reminder_templates', where: 'id = ?', whereArgs: [id]);
    DataChanges.instance.notify();
  }
}
