import 'package:flutter/material.dart';

import 'empty_state.dart';

/// A tab whose screen arrives in a later update (Reminders, Analytics).
/// Shows its name and what it will do, so the tab isn't just blank.
class ComingSoon extends StatelessWidget {
  final String title;
  final IconData icon;

  /// One or two lines about what the tab will do.
  final String description;

  const ComingSoon({
    super.key,
    required this.title,
    required this.icon,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: EmptyState(
        icon: icon,
        title: 'Coming in the next update',
        message: description,
      ),
    );
  }
}
