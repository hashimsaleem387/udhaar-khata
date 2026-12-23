import 'package:flutter/material.dart';

import '../core/theme/app_text_styles.dart';
import '../services/sync/shop_sync.dart';
import 'confirm_dialog.dart';

/// Asks for the 6-letter join code. Null if cancelled.
Future<String?> askJoinCode(BuildContext context) {
  String code = '';
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true, // small phones, keyboard open
      title: const Text('Join a shop'),
      content: TextField(
        onChanged: (text) => code = text.trim(),
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        maxLength: 6,
        style: AppTextStyles.title.copyWith(letterSpacing: 6),
        textAlign: TextAlign.center,
        decoration: const InputDecoration(
          hintText: 'ABC234',
          helperText: 'The owner finds it in Settings → Shop & staff',
          helperMaxLines: 2,
          counterText: '',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (code.length == 6) Navigator.pop(context, code);
          },
          child: const Text('Join'),
        ),
      ],
    ),
  );
}

/// "Sign out?", with a warning when changes are still waiting to be sent.
Future<bool> confirmSignOut(BuildContext context) {
  final int waiting = ShopSync.instance.inShop
      ? ShopSync.instance.waitingCount
      : 0;
  return showConfirmDialog(
    context,
    title: 'Sign out?',
    message: waiting > 0
        ? '$waiting changes are NOT in the cloud yet. They stay on this '
              'phone and are sent when you sign in here again. Better: '
              'connect to the internet and wait for "Synced" first.'
        : 'The shop\'s khata closes on this phone. Sign in again to open it.',
    confirmText: 'Sign out',
    isDanger: true,
  );
}
