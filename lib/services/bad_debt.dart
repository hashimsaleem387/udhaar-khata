import '../core/utils/rupee_input.dart';
import '../core/utils/money_format.dart';
import '../models/ledger_entry.dart';

// "Settle as bad debt": money you have given up on is written off. The
// khata keeps the udhaar (as proof), the balance goes down, and
// Analytics counts it as a loss ("Written off").

/// Error for a part amount, or null when it is fine.
String? validateWriteOffRupees(String text, int balancePaisa) {
  final String? paisa = rupeeProblem(text);
  if (paisa != null) return paisa;
  final int? rupees = int.tryParse(text.trim());
  if (rupees == null || rupees <= 0) return 'Enter an amount more than 0';
  if (rupeesToPaisa(rupees) > balancePaisa) {
    return 'More than the balance (${formatMoney(balancePaisa)})';
  }
  return null;
}

/// The write-off entry. The reason goes in the note: "Bad debt: moved
/// away". Dated now.
LedgerEntry writeOffEntry({
  required int customerId,
  required int amountPaisa,
  required String reason,
  required DateTime now,
}) {
  final String why = reason.trim();
  return LedgerEntry(
    customerId: customerId,
    type: EntryType.writeOff,
    amountPaisa: amountPaisa,
    createdAt: now,
    note: why.isEmpty ? 'Bad debt' : 'Bad debt: $why',
  );
}
