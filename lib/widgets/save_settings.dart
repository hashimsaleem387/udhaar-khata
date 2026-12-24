import 'package:flutter/material.dart';

import '../models/app_settings.dart';
import '../services/settings_controller.dart';
import 'try_or_tell.dart';

/// Saves a setting that has no Save button (a switch or a choice). If it
/// can't be saved the switch stays as it was, and a message says why.
Future<bool> saveSettings(BuildContext context, AppSettings settings) =>
    tryOrTell(
      ScaffoldMessenger.of(context),
      () => SettingsController.instance.update(settings),
      problem: 'Could not save this setting. Please try again.',
    );
