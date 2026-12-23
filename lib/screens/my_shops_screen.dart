import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/shop_info.dart';
import '../services/sync/shop_sync.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/join_shop_dialog.dart';
import '../widgets/shop_logo.dart';
import '../widgets/sync_job.dart';
import 'shop_form_screen.dart';
import 'sign_in_screen.dart';

/// All shops of this account: open one, create one, or join one.
class MyShopsScreen extends StatefulWidget {
  /// True when shown at app start because no shop is open yet.
  final bool isFirstScreen;

  const MyShopsScreen({super.key, this.isFirstScreen = false});

  @override
  State<MyShopsScreen> createState() => _MyShopsScreenState();
}

class _MyShopsScreenState extends State<MyShopsScreen>
    with SyncJob<MyShopsScreen> {
  final ShopSync _sync = ShopSync.instance;

  @override
  void initState() {
    super.initState();
    _sync.addListener(_redraw);
    // The list may have changed on another phone.
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync.refreshShops());
  }

  @override
  void dispose() {
    _sync.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  void _create() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ShopFormScreen()),
    );
  }

  Future<void> _join() async {
    final String? code = await askJoinCode(context);
    if (code != null && mounted) await run(() => _sync.joinShop(code));
  }

  Future<void> _restore(ShopInfo shop) async {
    final bool ok = await showConfirmDialog(
      context,
      title: 'Bring back ${shop.name}?',
      message: 'Its khata opens again. Staff must join again with the code.',
      confirmText: 'Bring back',
    );
    if (ok) await run(() => _sync.restoreShop(shop));
  }

  Future<void> _signOut() async {
    if (await confirmSignOut(context)) await run(_sync.signOut);
  }

  Future<void> _deleteAccount() async {
    final int owned = [
      ..._sync.shops,
      ..._sync.deletedShops,
    ].where((s) => s.isOwner).length;
    final bool ok = await showConfirmDialog(
      context,
      title: 'Delete your account?',
      message:
          'This erases your sign-in'
          '${owned == 0 ? '' : ' and your ${owned == 1 ? 'shop' : '$owned shops'} with the whole khata, for your staff too'}. '
          'It can NOT be undone. If you want to keep a copy, first make one '
          'in Settings → Backup & restore.\n\n'
          'In other people\'s shops, entries you made stay in their khata.',
      confirmText: 'Delete for good',
      isDanger: true,
    );
    if (ok && mounted) await run(_sync.deleteAccount);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My shops'),
        automaticallyImplyLeading: !widget.isFirstScreen,
      ),
      body: withSpinner(
        ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: _sync.isSignedIn ? _signedIn() : _signedOut(),
        ),
      ),
    );
  }

  List<Widget> _signedOut() => [
    Text(
      'Sign in to keep this khata safe in the cloud, use it on more phones, '
      'and give your staff access.',
      style: AppTextStyles.body,
    ),
    const SizedBox(height: AppSpacing.lg),
    const SignInButtons(),
  ];

  List<Widget> _signedIn() {
    final List<ShopInfo> shops = _sync.shops;
    const SizedBox gap = SizedBox(height: AppSpacing.md);
    return [
      if (_sync.shopsUnknown) ...[
        Card(
          child: ListTile(
            leading: const Icon(Icons.cloud_off_outlined),
            title: const Text('Some of your shops may be missing here'),
            subtitle: Text(_sync.shopsProblem ?? 'Please try again.'),
            trailing: IconButton(
              tooltip: 'Try again',
              icon: const Icon(Icons.refresh),
              onPressed: busy ? null : () => run(_sync.afterSignIn),
            ),
          ),
        ),
        gap,
      ],
      if (_sync.isFindingShops) ...[
        Text('Looking for your shops…', style: AppTextStyles.small),
        const SizedBox(height: AppSpacing.sm),
        const LinearProgressIndicator(),
        gap,
      ],
      if (shops.isEmpty) ...[
        Text('Welcome!', style: AppTextStyles.title),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Create your shop. If you work in someone else\'s shop, join it '
          'with their code.',
          style: AppTextStyles.body,
        ),
        gap,
      ],
      for (final ShopInfo shop in shops)
        Card(
          child: ListTile(
            leading: ShopLogo(shop: shop),
            title: Text(shop.name, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [shop.roleLabel, if (shop.city.isNotEmpty) shop.city].join(' · '),
              overflow: TextOverflow.ellipsis,
            ),
            trailing: shop.id == _sync.shopId
                ? Icon(
                    Icons.check_circle,
                    color: AppColors.primary,
                    semanticLabel: 'Open now',
                  )
                : const Icon(Icons.chevron_right),
            onTap: busy || shop.id == _sync.shopId
                ? null
                : () => run(() => _sync.openShop(shop)),
          ),
        ),
      if (_sync.phoneHasKhata && _sync.inShop)
        Card(
          child: ListTile(
            leading: Icon(
              Icons.phone_android_outlined,
              color: AppColors.primary,
            ),
            title: const Text('Khata on this phone'),
            subtitle: const Text(
              'Not in any shop. Tap to add it to this shop.',
            ),
            onTap: busy
                ? null
                : () => run(() async {
                    final NavigatorState navigator = Navigator.of(context);
                    await _sync.askMoveAgain();
                    navigator.popUntil((route) => route.isFirst);
                  }),
          ),
        ),
      if (_sync.waitingForApproval) ...[
        gap,
        Card(
          color: AppColors.primaryLight,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Waiting for the owner', style: AppTextStyles.bodyBold),
                Text(
                  'Ask them to open Settings → Shop & staff and tap Allow. '
                  'The shop then opens here by itself.',
                  style: AppTextStyles.small,
                ),
                TextButton(
                  onPressed: busy ? null : () => run(_sync.cancelJoin),
                  child: const Text('Cancel request'),
                ),
              ],
            ),
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.lg),
      FilledButton.icon(
        // Not before we know the shops this account has already.
        onPressed: busy || (shops.isEmpty && _sync.isFindingShops)
            ? null
            : _create,
        icon: const Icon(Icons.add_business_outlined),
        label: Text(shops.isEmpty ? 'Create my shop' : 'Create another shop'),
        style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
      ),
      const SizedBox(height: AppSpacing.sm),
      OutlinedButton.icon(
        onPressed: busy ? null : _join,
        icon: const Icon(Icons.vpn_key_outlined),
        label: const Text('Join a shop with a code'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 56)),
      ),
      for (final ShopInfo shop in _sync.deletedShops) ...[
        gap,
        ListTile(
          leading: const Icon(Icons.delete_outline),
          title: Text(shop.name, overflow: TextOverflow.ellipsis),
          subtitle: const Text('Deleted'),
          trailing: TextButton(
            onPressed: busy ? null : () => _restore(shop),
            child: const Text('Bring back'),
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.lg),
      Text(
        'Signed in as ${_sync.user?.email ?? _sync.user?.phoneNumber ?? ''}',
        style: AppTextStyles.small,
        textAlign: TextAlign.center,
      ),
      TextButton(
        onPressed: busy ? null : _signOut,
        style: TextButton.styleFrom(foregroundColor: AppColors.gave),
        child: const Text('Sign out'),
      ),
      TextButton(
        onPressed: busy ? null : _deleteAccount,
        style: TextButton.styleFrom(foregroundColor: AppColors.gave),
        child: const Text('Delete my account'),
      ),
    ];
  }
}
