import 'package:flutter/foundation.dart';

import '../core/utils/safe_log.dart';
import '../data/data_changes.dart';
import '../data/settings_repository.dart';
import '../models/app_settings.dart';

/// Holds the current settings for the whole app, and tells every screen
/// that listens when they change.
///
/// `ChangeNotifier` is built into Flutter: call `notifyListeners()` and
/// every widget listening (e.g. with `ListenableBuilder`) redraws.
class SettingsController extends ChangeNotifier {
  SettingsController(this._repository);

  static final SettingsController instance = SettingsController(
    SettingsRepository.instance,
  );

  final SettingsRepository _repository;

  AppSettings _settings = const AppSettings();

  /// The current settings (the defaults until `load` has run).
  AppSettings get settings => _settings;

  /// True when the saved settings could not be read. The defaults are in
  /// use then, and must never be saved over the real ones.
  bool _loadFailed = false;
  bool get loadFailed => _loadFailed;

  /// Reads the saved settings. Called once when the app starts.
  /// If the database can't be read, the defaults stay in use.
  Future<void> load() async {
    try {
      _settings = await _repository.load();
      _loadFailed = false;
    } catch (error, stack) {
      _loadFailed = true;
      logError('Could not load settings', error, stack);
    }
    notifyListeners();
  }

  /// Saves new settings and tells every listener.
  Future<void> update(AppSettings settings) async {
    if (_loadFailed) {
      // [settings] was made from the defaults. Show the real ones now
      // (if they can be read), and let the person choose again.
      await load();
      throw StateError('The saved settings were not loaded yet');
    }
    await _repository.save(settings);
    _settings = settings;
    notifyListeners();
    // Reminder rules or the digest time may have changed: plan again.
    DataChanges.instance.notify();
  }
}
