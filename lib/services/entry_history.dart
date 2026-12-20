import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../models/entry_item.dart';
import '../models/entry_version.dart';

/// One step in an entry's history, ready to show:
/// "Edited by Bhai · 21 Dec, 7:05 PM" + "Amount: Rs 500 → Rs 600".
class HistoryStep {
  final EntryVersion version;

  /// "Added", "Edited", "Deleted" or "Restored".
  final String action;

  /// What changed, one line each ("Note: (none) → Atta 10kg").
  final List<String> changes;

  const HistoryStep(this.version, this.action, this.changes);
}

/// Compares each version with the one before it. Oldest first.
List<HistoryStep> describeHistory(List<EntryVersion> versions) {
  final List<HistoryStep> steps = [];
  EntryVersion? before;
  for (final EntryVersion v in versions) {
    if (before == null) {
      steps.add(
        HistoryStep(v, v.isDeleted ? 'Added (deleted)' : 'Added', [
          '${v.type.label} ${formatMoney(v.amountPaisa.abs())}',
          if (v.items.isNotEmpty) '${v.items.length} items',
          if ((v.note ?? '').isNotEmpty) 'Note: ${v.note}',
        ]),
      );
    } else {
      final String action = !before.isDeleted && v.isDeleted
          ? 'Deleted'
          : before.isDeleted && !v.isDeleted
          ? 'Restored'
          : 'Edited';
      steps.add(HistoryStep(v, action, _changes(before, v)));
    }
    before = v;
  }
  return steps;
}

List<String> _changes(EntryVersion a, EntryVersion b) {
  String text(String? value) =>
      (value == null || value.isEmpty) ? '(none)' : value;
  String day(DateTime? value) => value == null ? '(none)' : formatDate(value);

  final List<String> lines = [];
  if (a.type != b.type) lines.add('Type: ${a.type.label} → ${b.type.label}');
  if (a.amountPaisa != b.amountPaisa) {
    lines.add(
      'Amount: ${formatMoney(a.amountPaisa.abs())} → '
      '${formatMoney(b.amountPaisa.abs())}',
    );
  }
  if (a.note != b.note) lines.add('Note: ${text(a.note)} → ${text(b.note)}');
  final DateTime? aDate = a.createdAt;
  final DateTime? bDate = b.createdAt;
  if (aDate != null && bDate != null && !aDate.isAtSameMomentAs(bDate)) {
    lines.add('Date: ${formatDateTime(aDate)} → ${formatDateTime(bDate)}');
  }
  if (a.dueDate != b.dueDate) {
    lines.add('Due: ${day(a.dueDate)} → ${day(b.dueDate)}');
  }
  final List<EntryItem> aItems = a.items;
  final List<EntryItem> bItems = b.items;
  if (!_sameItems(aItems, bItems)) {
    lines.add('Items: ${_itemsText(aItems)} → ${_itemsText(bItems)}');
  }
  final String? reason = b.editReason;
  if (reason != null && reason.isNotEmpty && reason != a.editReason) {
    lines.add('Reason: $reason');
  }
  return lines;
}

bool _sameItems(List<EntryItem> a, List<EntryItem> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _itemsText(List<EntryItem> items) => items.isEmpty
    ? '(none)'
    : items.map((i) => '${i.text} ${formatMoney(i.pricePaisa)}').join(', ');
