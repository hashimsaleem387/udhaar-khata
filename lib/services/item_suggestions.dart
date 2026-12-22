import '../models/entry_item.dart';

// Autocomplete for the item rows of an itemized udhaar.
//
// When you type "gh", the box offers things you wrote before, like
// "Ghee 2kg" and "Ghee 1kg", the most used first. Nothing is fixed: the
// list is simply every item text saved in the khata so far.

/// Every item text written before, most used first. The same text in
/// different capitals ("ghee 2kg" / "Ghee 2kg") counts once, and the
/// spelling used most recently is kept.
///
/// `lists` should be the item lists of past entries, NEWEST first.
List<String> rankItemTexts(Iterable<List<EntryItem>> lists) {
  // key = lower-case text. Value = (how it was written, how many times).
  final Map<String, ({String text, int count})> seen = {};
  for (final List<EntryItem> items in lists) {
    for (final EntryItem item in items) {
      final String text = item.text.trim();
      if (text.isEmpty) continue;
      final String key = text.toLowerCase();
      final old = seen[key];
      // The newest spelling wins, because the newest lists come first.
      seen[key] = (text: old?.text ?? text, count: (old?.count ?? 0) + 1);
    }
  }
  final List<({String text, int count})> all = seen.values.toList()
    ..sort((a, b) => b.count.compareTo(a.count));
  return [for (final e in all) e.text];
}

/// The suggestions for what has been typed so far: texts that START
/// with it come first, then texts with a WORD that starts with it
/// ("2kg" finds "Ghee 2kg"). At most `limit`. Nothing typed = nothing
/// offered (the list would only get in the way).
List<String> matchItemTexts(List<String> known, String typed, {int limit = 6}) {
  final String q = typed.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final List<String> starts = [];
  final List<String> words = [];
  for (final String text in known) {
    final String lower = text.toLowerCase();
    // Typed exactly what is there already: nothing to suggest.
    if (lower == q) continue;
    if (lower.startsWith(q)) {
      starts.add(text);
    } else if (lower.split(' ').any((w) => w.startsWith(q))) {
      words.add(text);
    }
  }
  return [...starts, ...words].take(limit).toList();
}
