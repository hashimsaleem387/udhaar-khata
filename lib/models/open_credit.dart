import '../core/utils/date_format.dart';

/// One udhaar that is still (partly) unpaid: when it is due, and how
/// much of it is left.
///
/// A short list of these is cached on each customer, so the home screen
/// can work out "overdue" and "due soon" without reading the whole ledger.
class OpenCredit {
  /// The day it should be paid back.
  final DateTime dueDate;

  /// How much of it is still unpaid, in paisa.
  final int remainingPaisa;

  const OpenCredit({required this.dueDate, required this.remainingPaisa});

  /// Saved inside the customer row as JSON: {"due":"2026-12-08","paisa":60000}
  Map<String, Object?> toJson() => {
    'due': toDateOnlyString(dueDate),
    'paisa': remainingPaisa,
  };

  factory OpenCredit.fromJson(Map<String, dynamic> json) => OpenCredit(
    dueDate: DateTime.parse(json['due'] as String),
    remainingPaisa: json['paisa'] as int,
  );
}
