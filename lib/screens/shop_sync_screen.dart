import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/pakistani_phone.dart';
import '../models/shop_info.dart';
import '../services/file_share.dart';
import '../services/khata_mover.dart';
import '../services/sync/shop_sync.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/join_shop_dialog.dart';
import '../widgets/shop_logo.dart';
import '../widgets/sync_job.dart';
import '../widgets/sync_status_icon.dart';
import 'my_shops_screen.dart';
import 'shop_form_screen.dart';

/// Settings → Shop & staff: the open shop, its staff and join code, and
/// the sync status. The owner can also edit or delete the shop.
class ShopSyncScreen extends StatefulWidget {
  const ShopSyncScreen({super.key});

  @override
  State<ShopSyncScreen> createState() => _ShopSyncScreenState();
}

class _ShopSyncScreenState extends State<ShopSyncScreen>
    with SyncJob<ShopSyncScreen> {
  final ShopSync _sync = ShopSync.instance;
  final Future<Uint8List?> _backup = KhataMover.lastBackup();

  @override
  void initState() {
    super.initState();
    _sync.addListener(_refresh);
  }

  @override
  void dispose() {
    _sync.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Owner: let someone in, after checking who it is.
  Future<void> _approve(JoinRequest request) async {
    final bool ok = await showConfirmDialog(
      context,
      title: 'Let ${request.name} in?',
      message:
          '${request.email ?? request.name} will see and change the whole '
          'khata. Only allow someone you trust.',
      confirmText: 'Allow',
    );
    if (ok) await run(() => _sync.approve(request));
  }

  Future<void> _remove(ShopMember member) async {
    final bool ok = await showConfirmDialog(
      context,
      title: 'Remove ${member.name}?',
      message:
          '${member.name} will no longer see or change the khata. Entries '
          'already made stay, with their name.',
      confirmText: 'Remove',
      isDanger: true,
    );
    if (ok) await run(() => _sync.removeMember(member.uid));
  }

  /// Shares the backup saved before this phone's khata was moved.
  Future<void> _shareBackup() => run(() async {
    final Uint8List? bytes = await KhataMover.lastBackup();
    if (bytes == null) return;
    await shareFile(
      bytes,
      fileName: 'udhaar_khata_before_move.json',
      mimeType: 'application/json',
      text: 'Udhaar Khata backup (before moving into the shop)',
    );
  });

  Future<void> _delete() async {
    final String name = _sync.shopName ?? 'the shop';
    final bool ok = await showConfirmDialog(
      context,
      title: 'Delete $name?',
      message:
          'The shop closes for you and all staff, on every phone. You can '
          'bring it back from "My shops"; staff must then join again.',
      confirmText: 'Delete shop',
      isDanger: true,
    );
    if (ok) await run(_sync.deleteShop);
  }

  Future<void> _rename() async {
    final TextEditingController controller = TextEditingController(
      text: _sync.myName ?? '',
    );
    final String? name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true, // small phones, keyboard open
        title: const Text('Your name in the shop'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          maxLength: 20,
          decoration: const InputDecoration(
            helperText: 'Shown on entries, e.g. "added by Bhai"',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null) await run(() => _sync.rename(name));
  }

  Future<void> _signOut() async {
    if (await confirmSignOut(context)) await run(_sync.signOut);
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> children;
    if (!_sync.isSupported || !_sync.isReady) {
      children = [
        _InfoCard(
          icon: Icons.cloud_off_outlined,
          title: 'Sync is not available here',
          text: _sync.isSupported
              ? 'Sign-in could not start. Your khata still works on this '
                    'phone.'
              : 'Sync works in the Android app and on the web.',
        ),
        if (_sync.isSupported)
          OutlinedButton(
            onPressed: busy ? null : () => run(_sync.retryStart),
            child: const Text('Try again'),
          ),
      ];
    } else if (!_sync.inShop) {
      children = _noShopView();
    } else {
      children = _inShopView();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Shop & staff'),
        actions: const [
          SyncStatusIcon(),
          SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: withSpinner(
        ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: children,
        ),
      ),
    );
  }

  List<Widget> _noShopView() => [
    const _InfoCard(
      icon: Icons.groups_2_outlined,
      title: 'This khata is not in a shop',
      text:
          'Create a shop to keep the khata safe in the cloud, use it on more '
          'phones, and give your staff access. It keeps working without '
          'internet.',
    ),
    const SizedBox(height: AppSpacing.lg),
    FilledButton.icon(
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const MyShopsScreen()),
      ),
      icon: const Icon(Icons.store_outlined),
      label: const Text('My shops'),
    ),
  ];

  List<Widget> _inShopView() {
    final ShopInfo shop = _sync.shop!;
    final String code = shop.joinCode;
    final DateTime? last = _sync.lastSyncedAt;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              ShopLogo(shop: shop, radius: 24),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(shop.name, style: AppTextStyles.heading),
                    if (shop.phone.isNotEmpty || shop.city.isNotEmpty)
                      Text(
                        [
                          if (shop.city.isNotEmpty) shop.city,
                          if (shop.phone.isNotEmpty)
                            PakistaniPhone.display(shop.phone),
                        ].join(' · '),
                        style: AppTextStyles.small,
                      ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(_statusText(last), style: AppTextStyles.small),
                  ],
                ),
              ),
              if (_sync.isOwner)
                IconButton(
                  tooltip: 'Edit shop',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ShopFormScreen(shop: shop),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      // Owner: people asking to join.
      for (final JoinRequest request in _sync.joinRequests) ...[
        const SizedBox(height: AppSpacing.md),
        Card(
          color: AppColors.primaryLight,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${request.name} wants to join',
                  style: AppTextStyles.bodyBold,
                ),
                if (request.email != null)
                  Text(request.email!, style: AppTextStyles.small),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FilledButton(
                      onPressed: busy ? null : () => _approve(request),
                      child: const Text('Allow'),
                    ),
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => run(() => _sync.refuse(request)),
                      child: const Text('Refuse'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
      if (code.isNotEmpty && _sync.isOwner) ...[
        const SizedBox(height: AppSpacing.md),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Join code', style: AppTextStyles.label),
                const SizedBox(height: AppSpacing.xs),
                SelectableText(
                  code,
                  style: AppTextStyles.title.copyWith(letterSpacing: 6),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'On the staff member\'s phone: sign in → Join a shop with a '
                  'code. Then tap Allow here.',
                  style: AppTextStyles.small,
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: code));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Code copied')),
                        );
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy'),
                    ),
                    TextButton.icon(
                      onPressed: () => SharePlus.instance.share(
                        ShareParams(
                          text:
                              'Join ${_sync.shopName ?? 'our shop'} in Udhaar '
                              'Khata with this code: $code',
                        ),
                      ),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.md),
      Card(
        child: Column(
          children: [
            for (final ShopMember member in _sync.members)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppColors.primaryLight,
                  child: Text(
                    member.name.isEmpty ? '?' : member.name[0].toUpperCase(),
                    style: TextStyle(color: AppColors.primaryDark),
                  ),
                ),
                title: Text(
                  member.uid == _sync.user?.uid
                      ? '${member.name} (you)'
                      : member.name,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [member.roleLabel, ?member.email].join(' · '),
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: member.uid == _sync.user?.uid
                    ? IconButton(
                        tooltip: 'Change my name',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: _rename,
                      )
                    : _sync.isOwner
                    ? IconButton(
                        tooltip: 'Remove from shop',
                        icon: const Icon(Icons.person_remove_outlined),
                        onPressed: busy ? null : () => _remove(member),
                      )
                    : null,
              ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      FutureBuilder<Uint8List?>(
        future: _backup,
        builder: (context, snap) => snap.data == null
            ? const SizedBox.shrink()
            : Card(
                child: ListTile(
                  leading: Icon(Icons.save_outlined, color: AppColors.primary),
                  title: const Text('Backup of this phone\'s old khata'),
                  subtitle: const Text('Saved before it was moved'),
                  trailing: IconButton(
                    tooltip: 'Share the backup',
                    icon: const Icon(Icons.share_outlined),
                    onPressed: _shareBackup,
                  ),
                ),
              ),
      ),
      const SizedBox(height: AppSpacing.lg),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 56)),
        onPressed: busy ? null : () => run(_sync.syncNow),
        icon: const Icon(Icons.sync),
        label: const Text('Sync now'),
      ),
      const SizedBox(height: AppSpacing.sm),
      TextButton(
        onPressed: busy ? null : _signOut,
        style: TextButton.styleFrom(foregroundColor: AppColors.gave),
        child: const Text('Sign out'),
      ),
      if (_sync.isOwner)
        TextButton(
          onPressed: busy ? null : _delete,
          style: TextButton.styleFrom(foregroundColor: AppColors.gave),
          child: const Text('Delete shop'),
        ),
    ];
  }

  String _statusText(DateTime? last) {
    final String status = _sync.statusText;
    // "Synced · 3:41 PM"; otherwise the waiting number or the problem.
    if (status == 'Synced' && last != null) {
      return 'Synced · ${formatTime(last)}';
    }
    return status;
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;

  const _InfoCard({
    required this.icon,
    required this.title,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 40, color: AppColors.primary),
            const SizedBox(height: AppSpacing.sm),
            Text(title, style: AppTextStyles.heading),
            const SizedBox(height: AppSpacing.xs),
            Text(text, style: AppTextStyles.body),
          ],
        ),
      ),
    );
  }
}
