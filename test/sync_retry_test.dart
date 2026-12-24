import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/services/sync/sync_retry.dart';

/// After a sync problem the app tries again by itself, without being
/// opened again. (Against a server: integration_test/network_test.dart.)
void main() {
  testWidgets('tries again after 5 s, 15 s, 1 min, then every 5 min', (
    tester,
  ) async {
    int tries = 0;
    late final SyncRetry retry;
    retry = SyncRetry(() async {
      tries++;
      retry.failed(); // still broken
    });
    retry.failed();
    retry.failed(); // several listeners fail together: ONE new try
    retry.failed();
    await tester.pump(const Duration(seconds: 4));
    expect(tries, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(tries, 1);
    await tester.pump(const Duration(seconds: 15));
    expect(tries, 2);
    await tester.pump(const Duration(minutes: 1));
    expect(tries, 3);
    for (int i = 4; i < 7; i++) {
      await tester.pump(const Duration(minutes: 5));
      expect(tries, i, reason: 'never gives up');
    }
    retry.worked();
  });

  testWidgets('once it works: no more tries, and quick again next time', (
    tester,
  ) async {
    int tries = 0;
    final SyncRetry retry = SyncRetry(() async => tries++);
    retry.failed();
    await tester.pump(const Duration(seconds: 5));
    retry.failed();
    retry.worked();
    expect(retry.isWaiting, isFalse);
    await tester.pump(const Duration(minutes: 10));
    expect(tries, 1);
    retry.failed();
    await tester.pump(const Duration(seconds: 5));
    expect(tries, 2);
  });
}
