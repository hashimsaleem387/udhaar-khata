import '../core/utils/money_format.dart';
import '../models/entry_item.dart';
import '../models/ledger_entry.dart';

/// The short receipt sent to a customer after a new entry, so they have
/// proof and disputes end:
///   "Rs 1,200 udhaar add hua · New balance Rs 5,600 · Kohasar Mart"
///   "Rs 1,200 payment mili, shukriya · New balance Rs 4,400 · Kohasar Mart"
///
/// An itemized udhaar lists its items first, one per line:
///   "Ghee 2kg - Rs 1,000
///    Sugar 5kg - Rs 200
///    Rs 1,200 udhaar add hua · New balance Rs 5,600 · Kohasar Mart"
String receiptMessage({
  required EntryType type,
  required int amountPaisa,
  required int newBalancePaisa,
  required String shopName,
  List<EntryItem> items = const [],
}) {
  final String what = type == EntryType.paymentReceived
      ? '${formatMoney(amountPaisa)} payment mili, shukriya'
      : '${formatMoney(amountPaisa)} udhaar add hua';
  final String balance = newBalancePaisa < 0
      ? 'Advance ${formatMoney(-newBalancePaisa)}'
      : 'New balance ${formatMoney(newBalancePaisa)}';
  final String shop = shopName.trim();
  final String summary = shop.isEmpty
      ? '$what · $balance'
      : '$what · $balance · $shop';
  return [
    for (final EntryItem i in items) '${i.text} - ${formatMoney(i.pricePaisa)}',
    summary,
  ].join('\n');
}
