import 'package:integration_test/integration_test.dart';

import '../test/double_tap_test.dart' as double_tap;

/// The same tests as in test/, on a real phone with its own SQLite.
/// Only as the separate test app:
///   `UDHAAR_E2E=1 flutter test integration_test/fixes_test.dart -d DEVICE`
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  double_tap.main();
}
