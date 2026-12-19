import 'package:flutter/material.dart';

import '../core/utils/date_format.dart';

/// A settings row showing a time of day ("9:00 PM"). Tapping it opens the
/// clock picker. Times are passed as minutes after midnight (21:00 = 1260).
class TimeOfDayTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final int minutes;
  final ValueChanged<int> onChanged;

  const TimeOfDayTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.minutes,
    required this.onChanged,
  });

  Future<void> _pick(BuildContext context) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
    );
    if (picked != null) onChanged(picked.hour * 60 + picked.minute);
  }

  @override
  Widget build(BuildContext context) {
    final String? subtitle = this.subtitle;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: Text(
        formatTime(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60)),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      onTap: () => _pick(context),
    );
  }
}
