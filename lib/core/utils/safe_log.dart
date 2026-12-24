import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// Writes a real error and where it happened to the log (adb logcat /
/// flutter run), WITHOUT the customer's data: database errors can contain
/// the values being saved (names, phone numbers), and a failed call or
/// WhatsApp the number and the message, so those are cut out.
///
///   logError('Add customer', error, stack);
void logError(String where, Object error, [StackTrace? stack]) {
  debugPrint('ERROR in $where: ${describeError(error)}');
  if (stack != null) {
    // The first lines are enough to find the place in the code.
    debugPrint(stack.toString().split('\n').take(12).join('\n'));
  }
}

/// The error in words, with any saved values removed.
String describeError(Object error) {
  if (error is DatabaseException) {
    return 'DatabaseException(code ${error.getResultCode()}, '
        '${_withoutValues(error.toString())})';
  }
  return '${error.runtimeType}: ${_withoutValues(error.toString())}';
}

/// Cuts "args [Ali, 0300...]", quoted text, links (wa.me/..., tel:,
/// sms:), emails and phone numbers out of a message.
String _withoutValues(String text) => text
    .replaceAll(
      RegExp(r'\b(https?|whatsapp|intent|tel|sms|smsto):\S+'),
      '(link)',
    )
    .replaceAll(RegExp(r'\S+@\S+\.\S+'), '(email)')
    .replaceAll(RegExp(r'\+?\d(?:[\s-]?\d){8,}'), '(number)')
    .replaceAll(RegExp(r'args \[.*?\]', dotAll: true), 'args [...]')
    .replaceAll(RegExp(r"'[^']*'"), "'…'")
    .replaceAll(RegExp(r'"[^"]*"'), '"…"');
