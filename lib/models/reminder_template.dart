import 'message_language.dart';

/// How strong a reminder sounds. Overdue reminders get stronger
/// step by step: friendly -> firm -> final.
enum TemplateTone {
  friendly,
  firm,

  /// The last reminder. (Named `finalNotice` because `final` is a
  /// reserved word in Dart.)
  finalNotice;

  String get label {
    switch (this) {
      case TemplateTone.friendly:
        return 'Friendly';
      case TemplateTone.firm:
        return 'Firm';
      case TemplateTone.finalNotice:
        return 'Final';
    }
  }
}

/// A reminder message with blanks, e.g. "Assalam o Alaikum {name}...".
/// The blanks (placeholders) are filled in for each customer.
class ReminderTemplate {
  final int? id;

  /// A short name you choose, e.g. "Roman Urdu · Friendly".
  final String name;

  final MessageLanguage language;
  final TemplateTone tone;

  /// The message with placeholders like {name} and {amount}.
  final String body;

  /// True for the templates the app comes with.
  final bool isDefault;

  const ReminderTemplate({
    this.id,
    required this.name,
    required this.language,
    required this.tone,
    required this.body,
    this.isDefault = false,
  });

  Map<String, Object?> toMap() {
    return {
      'name': name,
      'language': language.name,
      'tone': tone.name,
      'body': body,
      'is_default': isDefault ? 1 : 0,
    };
  }

  factory ReminderTemplate.fromMap(Map<String, Object?> row) {
    return ReminderTemplate(
      id: row['id'] as int,
      name: row['name'] as String,
      language: MessageLanguage.values.byName(row['language'] as String),
      tone: TemplateTone.values.byName(row['tone'] as String),
      body: row['body'] as String,
      isDefault: row['is_default'] == 1,
    );
  }
}
