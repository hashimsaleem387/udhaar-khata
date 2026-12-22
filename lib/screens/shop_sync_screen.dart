import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../data/sync_store.dart';
import '../services/file_share.dart';
import '../services/settings_controller.dart';
import '../services/sync/shop_sync.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/sync_status_icon.dart';

/// Settings → Shop & sync: sign in with Google, create the shared shop
/// (or join it with a code), see who is in it, and the sync status.
class ShopSyncScreen extends StatefulWidget {
  const ShopSyncScreen({super.key});

  @override
  State<ShopSyncScreen> createState() => _ShopSyncScreenState();
}

class _ShopSyncScreenState extends State<ShopSyncScreen> {
  final ShopSync _sync = ShopSync.instance;
  bool _busy = false;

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
    if (!mounted) return;
    setState(() {});
    // A one-time message from sync ("the owner said no", "you are in").
    final String? notice = _sync.takeNotice();
    if (notice != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  /// Runs a step with a spinner, and shows any problem in plain words.
  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_friendly(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendly(Object error) {
    final String text = '$error';
    if (error is ShopSyncException) return error.message;
    if (text.contains('TimeoutException') || text.contains('unavailable')) {
      return 'No internet. Connect once to set up sync, then it works '
          'offline too.';
    }
    if (text.contains('permission-denied')) {
      return 'Not allowed. Check the join code, or ask the owner to try '
          'again.';
    }
    return 'Something went wrong: $text';
  }

  Future<void> _createShop() async {
    final String name = SettingsController.instance.settings.shopName;
    await _run(() => _sync.createShop(name));
  }

  Future<void> _joinShop() async {
    final String? code = await _askCode();
    if (code == null || !mounted) return;
    bool keepLocal = false;
    final int localCount = await SyncStore.instance.localCustomerCount();
    if (localCount > 0 && mounted) {
      final bool? keep = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('This phone already has customers'),
          content: Text(
            'This phone has $localCount customers of its own.\n\n'
            '• Use the shop\'s khata: this phone shows only the shared '
            'khata (a copy of this phone\'s data is kept, just in case).\n'
            '• Add mine too: this phone\'s customers are added to the '
            'shop. Choose this only if they are NOT already in the shop.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Add mine too'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Use shop\'s khata'),
            ),
          ],
        ),
      );
      if (keep == null) return;
      keepLocal = keep;
    }
    await _run(() => _sync.joinShop(code, keepLocal: keepLocal));
  }

  /// Owner: let someone in, after checking it really is your brother.
  Future<void> _approve(JoinRequest request) async {
    final bool ok = await showConfirmDialog(
      context,
      title: 'Let ${request.name} in?',
      message:
          '${request.email ?? request.name} will see and change the whole '
          'khata. Only allow your brother or someone you trust.',
      confirmText: 'Allow',
    );
    if (ok) await _run(() => _sync.approve(request));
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
    if (ok) await _run(() => _sync.removeMember(member.uid));
  }

  /// Shares the backup saved before the first upload (e.g. to Drive).
  Future<void> _shareFirstBackup() async {
    final Uint8List? bytes = await SyncStore.instance.firstUploadBackup();
    if (bytes == null) return;
    await shareFile(
      bytes,
      fileName: SyncStore.backupJsonName,
      mimeType: 'application/json',
      text: 'Udhaar Khata backup (before the first upload)',
    );
  }

  Future<String?> _askCode() {
    final TextEditingController controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Join a shop'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          maxLength: 6,
          style: AppTextStyles.title.copyWith(letterSpacing: 6),
          textAlign: TextAlign.center,
          decoration: const InputDecoration(
            hintText: 'ABC123',
            helperText:
                'The code is on the other phone: Settings → Shop & sync',
            helperMaxLines: 2,
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final String code = controller.text.trim();
              if (code.length == 6) Navigator.pop(context, code);
            },
            child: const Text('Join'),
          ),
        ],
      ),
    );
  }

  Future<void> _rename() async {
    final TextEditingController controller = TextEditingController(
      text: _sync.myName ?? '',
    );
    final String? name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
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
    if (name != null) await _sync.rename(name);
  }

  Future<void> _signOut() async {
    final bool ok = await showConfirmDialog(
      context,
      title: 'Stop syncing?',
      message:
          'This phone stops syncing and signs out. The khata stays on this '
          'phone. You can sign in again any time.',
      confirmText: 'Stop syncing',
      isDanger: true,
    );
    if (ok) await _run(_sync.signOut);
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
              ? 'Firebase could not start. Check the internet and open the '
                    'app again.'
              : 'Sync works in the Android app.',
        ),
      ];
    } else if (!_sync.isSignedIn) {
      children = _signedOutView();
    } else if (!_sync.inShop) {
      children = _noShopView();
    } else {
      children = _inShopView();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Shop & sync'),
        actions: const [
          SyncStatusIcon(),
          SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: children,
          ),
          if (_busy)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x66000000),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _signedOutView() => [
    const _InfoCard(
      icon: Icons.groups_2_outlined,
      title: 'One khata on both phones',
      text:
          'Sign in with your Google account to share this khata with your '
          'brother. Both phones work without internet and update each '
          'other when the internet is back.',
    ),
    const SizedBox(height: AppSpacing.lg),
    FilledButton.icon(
      onPressed: _busy ? null : () => _run(() async => _sync.signIn()),
      icon: const Icon(Icons.login),
      label: const Text('Sign in with Google'),
    ),
  ];

  List<Widget> _noShopView() => [
    if (_sync.waitingForApproval) ...[
      const _InfoCard(
        icon: Icons.hourglass_top,
        title: 'Waiting for the owner',
        text:
            'Your request was sent. On the owner\'s phone: Settings → Shop & '
            'sync → Allow. This phone joins by itself as soon as it is '
            'allowed (even if you close the app).',
      ),
      const SizedBox(height: AppSpacing.md),
      TextButton(
        onPressed: _busy ? null : () => _run(_sync.cancelJoin),
        child: const Text('Cancel request'),
      ),
      const SizedBox(height: AppSpacing.lg),
    ],
    _InfoCard(
      icon: Icons.verified_user_outlined,
      title: 'Signed in as ${_sync.user?.email ?? ''}',
      text:
          'First phone (owner): create the shop. A backup is saved on the '
          'phone, then your khata is uploaded and you get a join code.\n'
          'Second phone: join with that code; the owner then taps Allow.',
    ),
    const SizedBox(height: AppSpacing.lg),
    FilledButton.icon(
      onPressed: _busy ? null : _createShop,
      icon: const Icon(Icons.add_business_outlined),
      label: Text(
        'Create "${SettingsController.instance.settings.shopName}"',
        overflow: TextOverflow.ellipsis,
      ),
    ),
    const SizedBox(height: AppSpacing.md),
    OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 56)),
      onPressed: _busy ? null : _joinShop,
      icon: const Icon(Icons.vpn_key_outlined),
      label: const Text('Join with a code'),
    ),
    const SizedBox(height: AppSpacing.md),
    TextButton(
      onPressed: _busy ? null : _signOut,
      child: const Text('Sign out'),
    ),
  ];

  List<Widget> _inShopView() {
    final String? code = _sync.joinCode;
    final DateTime? last = _sync.lastSyncedAt;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_sync.shopName ?? 'Shop', style: AppTextStyles.heading),
              const SizedBox(height: AppSpacing.xs),
              Text(_statusText(last), style: AppTextStyles.small),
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
                      onPressed: _busy ? null : () => _approve(request),
                      child: const Text('Allow'),
                    ),
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _run(() => _sync.refuse(request)),
                      child: const Text('Refuse'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
      if (code != null && _sync.isOwner) ...[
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
                  'On your brother\'s phone: Settings → Shop & sync → Sign '
                  'in → Join with a code. Then tap Allow here.',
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
                  [
                    if (member.role == 'owner') 'Owner',
                    ?member.email,
                  ].join(' · '),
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
                        onPressed: _busy ? null : () => _remove(member),
                      )
                    : null,
              ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      FutureBuilder<DateTime?>(
        future: SyncStore.instance.firstUploadBackupAt(),
        builder: (context, snap) {
          final DateTime? at = snap.data;
          if (at == null) return const SizedBox.shrink();
          return Card(
            child: ListTile(
              leading: Icon(Icons.save_outlined, color: AppColors.primary),
              title: const Text('Backup before the first upload'),
              subtitle: Text(
                'Saved on this phone · ${formatDate(at)} ${formatTime(at)}',
              ),
              trailing: IconButton(
                tooltip: 'Share the backup',
                icon: const Icon(Icons.share_outlined),
                onPressed: _shareFirstBackup,
              ),
            ),
          );
        },
      ),
      const SizedBox(height: AppSpacing.lg),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 56)),
        onPressed: _busy ? null : _sync.flushNow,
        icon: const Icon(Icons.sync),
        label: const Text('Sync now'),
      ),
      const SizedBox(height: AppSpacing.sm),
      TextButton(
        onPressed: _busy ? null : _signOut,
        style: TextButton.styleFrom(foregroundColor: AppColors.gave),
        child: const Text('Stop syncing & sign out'),
      ),
    ];
  }

  String _statusText(DateTime? last) {
    switch (_sync.status) {
      case SyncStatus.pending:
        final int n = _sync.waitingCount;
        return n > 0
            ? '$n ${n == 1 ? 'change' : 'changes'} saved on this phone, '
                  'sending when the internet is on.'
            : 'Saved on this phone. Will sync when the internet is on.';
      case SyncStatus.error:
        return 'Sync problem: ${_sync.lastError ?? 'unknown'}';
      case SyncStatus.synced:
      case SyncStatus.off:
        return last == null
            ? 'Synced'
            : 'All changes synced · ${formatTime(last)}';
    }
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
