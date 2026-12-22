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
        final int waiting = sync.inShop ? sync.waitingCount : 0;
        final IconData icon = !sync.inShop
            ? Icons
                  .phone_android_outlined // saved on this phone
            : sync.status == SyncStatus.error
            ? Icons.cloud_off_outlined
            : waiting > 0
            ? Icons.cloud_upload_outlined
            : Icons.cloud_done_outlined;
        return IconButton(
          // "Saved on phone", "3 changes waiting", "Synced" or the problem.
          tooltip: sync.statusText,
          icon: Badge(
            isLabelVisible: waiting > 0,
            label: Text(waiting > 99 ? '99+' : '$waiting'),
            child: Icon(icon),
          ),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const ShopSyncScreen()),
          ),
        );
      },
    );
  }
}
