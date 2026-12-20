import 'package:flutter/material.dart';

import '../screens/shop_sync_screen.dart';
import '../services/sync/shop_sync.dart';

/// A small cloud in the app bar that shows the sync state:
///   cloud with tick = everything synced
///   cloud with arrow = saved on the phone, waiting for internet
///   crossed cloud = sync is off or has a problem
/// Tapping it opens Shop & sync.
class SyncStatusIcon extends StatelessWidget {
  const SyncStatusIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final ShopSync sync = ShopSync.instance;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final (IconData icon, String tip) = switch (sync.status) {
          SyncStatus.synced => (Icons.cloud_done_outlined, 'All synced'),
          SyncStatus.pending => (
            Icons.cloud_upload_outlined,
            'Saved on phone, will sync when online',
          ),
          SyncStatus.error => (Icons.cloud_off_outlined, 'Sync problem'),
          SyncStatus.off => (Icons.cloud_off_outlined, 'Sync is off'),
        };
        return IconButton(
          tooltip: tip,
          icon: Icon(icon),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const ShopSyncScreen()),
          ),
        );
      },
    );
  }
}
