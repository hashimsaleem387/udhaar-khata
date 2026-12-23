import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Asks "why?" before something is changed, e.g. deleting an entry.
/// The reason goes into the activity log as proof.
///
/// Returns null if the person pressed Cancel, otherwise the reason
/// (an empty text when `required` is false and nothing was typed).
Future<String?> showReasonDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmText,
  bool required = false,
  bool isDanger = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _ReasonDialog(
      title: title,
      message: message,
      confirmText: confirmText,
      required: required,
      isDanger: isDanger,
    ),
  );
}

class _ReasonDialog extends StatefulWidget {
  final String title;
  final String message;
  final String confirmText;
  final bool required;
  final bool isDanger;

  const _ReasonDialog({
    required this.title,
    required this.message,
    required this.confirmText,
    required this.required,
    required this.isDanger,
  });

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final TextEditingController _reason = TextEditingController();

  /// Shown under the box when a required reason is missing.
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _confirm() {
    final String text = _reason.text.trim();
    if (widget.required && text.isEmpty) {
      setState(() => _error = 'Please write a reason');
      return;
    }
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true, // small phones, keyboard open
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          const SizedBox(height: 16),
          TextField(
            controller: _reason,
            autofocus: true,
            maxLength: 100,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: widget.required ? 'Reason *' : 'Reason (optional)',
              hintText: 'e.g. wrong customer',
              errorText: _error,
            ),
            onSubmitted: (_) => _confirm(),
          ),
        ],
      ),
      actions: [
        TextButton(
          // Closing with no value = cancelled.
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _confirm,
          style: TextButton.styleFrom(
            foregroundColor: widget.isDanger ? AppColors.gave : null,
          ),
          child: Text(widget.confirmText),
        ),
      ],
    );
  }
}
