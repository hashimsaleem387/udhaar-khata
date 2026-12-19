import 'package:flutter/foundation.dart';

/// A small "something in the database changed" signal.
///
/// With the bottom tabs, Home and Customers stay open side by side. When
/// one of them changes something (adds an entry, archives a customer...),
/// the repository calls `notify()`, and every screen listening reloads, so
/// no tab ever shows old numbers.
class DataChanges extends ChangeNotifier {
  DataChanges._();

  static final DataChanges instance = DataChanges._();

  /// Tell every listening screen to reload.
  void notify() => notifyListeners();
}
