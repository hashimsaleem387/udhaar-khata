import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../data/customer_repository.dart';
import '../data/promise_repository.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/entry_item.dart';
import '../models/ledger_entry.dart';
import '../models/scores.dart';
import '../services/analytics_loader.dart';
import '../services/credit_warning.dart';
import '../services/receipt.dart';
import '../services/reminder_sender.dart';
import '../services/settings_controller.dart';
import 'confirm_dialog.dart';

// Steps shared by the entry form and Quick add, so both behave the same.

/// Before new udhaar: shows the warning (broken promises, over the
/// limit, trust tier D or E) if there is one. It never blocks: the
/// person picks "Save anyway" or "Cancel". True = go ahead and save.
Future<bool> confirmCreditWarning(
  BuildContext context,
  Customer customer,
  int amountPaisa,
) async {
  final int broken = await PromiseRepository.instance.countBroken(customer.id!);
  // The trust score is extra: if it can't be worked out, it is left out.
  final TrustScore? trust = (await loadTrustScores())[customer.id];
  final String? warning = creditWarningFor(
    customer,
    newAmountPaisa: amountPaisa,
    brokenPromises: broken,
    now: DateTime.now(),
    trust: trust,
  );
  if (warning == null) return true;
  if (!context.mounted) return false;
  return showConfirmDialog(
    context,
    title: 'Udhaar dene se pehle',
    message: warning,
    confirmText: 'Save anyway',
    isDanger: true,
  );
}

/// When "Send a receipt after every entry" is on: opens WhatsApp/SMS
/// with "Rs 1,200 udhaar add hua · New balance Rs 5,600", so the
/// customer has proof. The entry is already saved, so a problem here is
/// only logged.
Future<void> sendReceiptIfWanted(
  Customer customer,
  EntryType type,
  int amountPaisa, {
  List<EntryItem> items = const [],
}) async {
  final AppSettings settings = SettingsController.instance.settings;
  final String? phone = customer.phone;
  if (!settings.shareReceiptAfterEntry || phone == null) return;
  try {
    final Customer? fresh = await CustomerRepository.instance.getCustomer(
      customer.id!,
    );
    if (fresh == null) return;
    await ReminderSender.forChannel(fresh.preferredChannel).send(
      phone: phone,
      message: receiptMessage(
        type: type,
        amountPaisa: amountPaisa,
        newBalancePaisa: fresh.balancePaisa,
        shopName: settings.shopName,
        items: items,
      ),
    );
  } catch (error, stack) {
    logError('Could not send the receipt', error, stack);
  }
}
