import 'dart:convert';
import '../core/utils/safe_log.dart';

/// One line of an itemized udhaar: what you typed ("Ghee 2kg") and its
/// price. The quantity is part of the text on purpose: some things are
/// sold by count, some by kg, so the shopkeeper writes it the way they
/// say it.
class EntryItem {
  /// Product and quantity together, e.g. "Sugar 5kg" or "Eggs 12".
  final String text;

  /// Price of this line in paisa (Rs 1 = 100).
  final int pricePaisa;

  const EntryItem({required this.text, required this.pricePaisa});

  Map<String, Object?> toJson() => {'t': text, 'p': pricePaisa};

  factory EntryItem.fromJson(Map<String, dynamic> json) => EntryItem(
    text: (json['t'] as String?) ?? '',
    pricePaisa: (json['p'] as num?)?.toInt() ?? 0,
  );

  /// A list saved as JSON text, or null for an entry without items.
  static String? encodeList(List<EntryItem> items) =>
      items.isEmpty ? null : jsonEncode([for (final i in items) i.toJson()]);

  /// The list back from JSON text. Bad or missing text = no items.
  static List<EntryItem> decodeList(Object? json) {
    if (json is! String || json.isEmpty) return const [];
    try {
      return [
        for (final Object? item in jsonDecode(json) as List)
          EntryItem.fromJson(item as Map<String, dynamic>),
      ];
    } catch (error, stack) {
      logError('Read the items of an entry', error, stack);
      return const [];
    }
  }

  /// The prices added up, in paisa.
  static int totalOf(List<EntryItem> items) =>
      items.fold(0, (sum, i) => sum + i.pricePaisa);

  /// Short one-line list: "Ghee 2kg, Sugar 5kg, Eggs 12".
  static String namesOf(List<EntryItem> items) =>
      items.map((i) => i.text).join(', ');

  @override
  bool operator ==(Object other) =>
      other is EntryItem &&
      other.text == text &&
      other.pricePaisa == pricePaisa;

  @override
  int get hashCode => Object.hash(text, pricePaisa);
}
