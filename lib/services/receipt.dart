import '../core/utils/money_format.dart';
import '../models/ledger_entry.dart';

/// The short receipt sent to a customer after a new entry, so they have
/// proof and disputes end:
///   "Rs 1,200 udhaar add hua · New balance Rs 5,600 · Kohasar Mart"
///   "Rs 1,200 payment mili, shukriya · New balance Rs 4,400 · Kohasar Mart"
String receiptMessage({
  required EntryType type,
  required int amountPaisa,
  required int newBalancePaisa,
  required String shopName,
}) {
  final String what = type == EntryType.paymentReceived
      ? '${formatMoney(amountPaisa)} payment mili, shukriya'
      : '${formatMoney(amountPaisa)} udhaar add hua';
  final String balance = newBalancePaisa < 0
      ? 'Advance ${formatMoney(-newBalancePaisa)}'
      : 'New balance ${formatMoney(newBalancePaisa)}';
  final String shop = shopName.trim();
  return shop.isEmpty ? '$what · $balance' : '$what · $balance · $shop';
}
