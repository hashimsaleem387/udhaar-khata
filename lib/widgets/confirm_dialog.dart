import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Shows a "Are you sure?" pop-up with Cancel and a confirm button.
///
/// Returns true only if the user pressed the confirm button.
/// Tapping outside the box or pressing Back counts as Cancel.
///
/// Set `isDanger: true` for actions that delete things: the confirm
/// button is then red.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmText,
  bool isDanger = false,
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        scrollable: true, // small phones, keyboard open
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            // `pop(false)` closes the pop-up and sends back "false".
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: isDanger ? AppColors.gave : AppColors.primary,
            ),
            child: Text(confirmText),
          ),
        ],
      );
    },
  );
  // `result` is null when the pop-up was closed another way.
  return result ?? false;
}
