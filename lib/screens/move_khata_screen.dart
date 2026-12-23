import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/safe_log.dart';
import '../data/khata_merge.dart';
import '../data/sync_store.dart';
import '../services/khata_mover.dart';
import '../services/sync/shop_sync.dart';
import '../widgets/khata_compare_table.dart';
import '../services/sync/cloud_problem.dart';
import '../widgets/sync_job.dart';

/// "This phone already has a khata": move it into the open shop, or keep
/// it separate. Nothing happens until one is chosen, and a backup is
/// always saved first.
///
/// After moving, the numbers are shown side by side: before, in the shop,
/// and (once uploaded) read back from the cloud.
class MoveKhataScreen extends StatefulWidget {
  const MoveKhataScreen({super.key});

  @override
  State<MoveKhataScreen> createState() => _MoveKhataScreenState();
}

class _MoveKhataScreenState extends State<MoveKhataScreen>
    with SyncJob<MoveKhataScreen> {
  final ShopSync _sync = ShopSync.instance;

  KhataTotals? _phone;
  bool _shopIsEmpty = true;

  /// Set once the khata is in the shop.
  KhataMergeResult? _moved;
  KhataTotals? _cloud;
  bool _checkingCloud = false;
  String? _cloudProblem;

  bool get _cloudMatches => _cloud != null && _cloud == _moved?.after;

  @override
  void initState() {
    super.initState();
    _sync.addListener(_onSync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _count());
  }

  @override
  void dispose() {
    _sync.removeListener(_onSync);
    super.dispose();
  }

  Future<void> _count() => run(() async {
    final KhataTotals phone = await KhataMover.phoneTotals();
    final bool empty = !await SyncStore.instance.hasCustomers();
    if (!mounted) return;
    setState(() {
      _phone = phone;
      _shopIsEmpty = empty;
    });
  });

  void _onSync() {
    if (!mounted) return;
    setState(() {});
    if (_moved != null && _cloud == null && _cloudProblem == null) {
      unawaited(_checkCloud());
    }
  }

  /// When everything is uploaded: read it back and compare.
  Future<void> _checkCloud() async {
    final KhataMergeResult? moved = _moved;
    if (moved == null || _checkingCloud) return;
    if (_sync.waitingCount > 0 || _sync.status != SyncStatus.synced) return;
    setState(() {
      _checkingCloud = true;
      _cloudProblem = null;
    });
    try {
      final KhataTotals cloud = await KhataMover.cloudTotals(moved);
      if (mounted) setState(() => _cloud = cloud);
    } catch (error, stack) {
      logError('Cloud check failed', error, stack);
      final String problem = await explainCloudError(error);
      if (mounted) setState(() => _cloudProblem = problem);
    } finally {
      if (mounted) setState(() => _checkingCloud = false);
    }
  }

  Future<void> _move() => run(() async {
    final KhataMergeResult result = await KhataMover.move();
    if (mounted) setState(() => _moved = result);
    // A moment later, when the upload was counted, the check starts.
  });

  Future<void> _keepSeparate() => run(() async {
    await KhataMover.backUp();
    await _sync.moveAnswered(moved: false);
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Your khata on this phone'),
        automaticallyImplyLeading: false,
      ),
      body: withSpinner(
        ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: _moved == null ? _question() : _result(_moved!),
        ),
      ),
    );
  }

  List<Widget> _question() {
    final String shop = _sync.shop?.name ?? 'this shop';
    final KhataTotals? phone = _phone;
    // My own new shop: moving is what most people want. In a shop that
    // already has a khata, keeping it separate is the safe choice.
    final bool suggestMove = _sync.isOwner && _shopIsEmpty;
    final Widget move = _button(
      suggestMove ? 'Yes, move it' : 'Add it to $shop',
      _move,
      filled: suggestMove,
    );
    final Widget keep = _button(
      suggestMove ? 'No, start with an empty shop' : 'Keep it separate',
      _keepSeparate,
      filled: !suggestMove,
    );
    return [
      Text(
        suggestMove
            ? 'Move this khata into your new shop?'
            : 'This phone has its own khata',
        style: AppTextStyles.title,
      ),
      const SizedBox(height: AppSpacing.sm),
      Text(
        suggestMove
            ? 'This phone already has a khata. It can go into "$shop", with '
                  'all customers, entries and history.'
            : 'It is NOT part of "$shop". If you add it, everyone in the '
                  'shop will see these customers.',
        style: AppTextStyles.body,
      ),
      const SizedBox(height: AppSpacing.md),
      if (phone != null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: KhataCompareTable(columns: {'On this phone': phone}),
          ),
        ),
      const SizedBox(height: AppSpacing.md),
      Text(
        'A backup is saved on this phone first. The old khata stays on this '
        'phone either way.',
        style: AppTextStyles.small,
      ),
      const SizedBox(height: AppSpacing.lg),
      if (suggestMove) ...[move, keep] else ...[keep, move],
    ];
  }

  Widget _button(String text, VoidCallback onPressed, {required bool filled}) {
    final VoidCallback? action = busy || _phone == null ? null : onPressed;
    const Size size = Size(48, 56);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: filled
          ? FilledButton(
              onPressed: action,
              style: FilledButton.styleFrom(minimumSize: size),
              child: Text(text, textAlign: TextAlign.center),
            )
          : OutlinedButton(
              onPressed: action,
              style: OutlinedButton.styleFrom(minimumSize: size),
              child: Text(text, textAlign: TextAlign.center),
            ),
    );
  }

  List<Widget> _result(KhataMergeResult moved) {
    final String cloudText;
    if (_cloudMatches) {
      cloudText = 'Everything is in the cloud, and the numbers match.';
    } else if (_cloud != null) {
      cloudText =
          'The cloud shows other numbers. Your old khata is safe on this '
          'phone. Please check again in a minute.';
    } else if (_cloudProblem != null) {
      cloudText = '$_cloudProblem The upload goes on by itself.';
    } else if (_checkingCloud) {
      cloudText = 'Reading it back from the cloud to compare…';
    } else if (_sync.status == SyncStatus.error) {
      cloudText = _sync.statusText;
    } else {
      cloudText = _sync.waitingCount == 0
          ? 'Uploading…'
          : 'Uploading: ${_sync.waitingCount} left. You can already use '
                'the khata.';
    }
    final bool matches = moved.after == moved.before;
    return [
      Icon(
        matches ? Icons.check_circle_outline : Icons.info_outline,
        size: 56,
        color: matches ? AppColors.got : AppColors.dueSoon,
      ),
      const SizedBox(height: AppSpacing.sm),
      Text(
        matches
            ? 'Your khata is in the shop'
            : 'Added. ${moved.keptNewer} newer changes in the shop were kept.',
        style: AppTextStyles.title,
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: AppSpacing.md),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: KhataCompareTable(
            columns: {
              'Before': moved.before,
              'In shop': moved.after,
              'In cloud': _cloud,
            },
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Text(cloudText, style: AppTextStyles.body, textAlign: TextAlign.center),
      if (_cloudProblem != null || (_cloud != null && !_cloudMatches))
        TextButton(
          onPressed: _checkingCloud ? null : _checkCloud,
          child: const Text('Check again'),
        ),
      const SizedBox(height: AppSpacing.lg),
      _button(
        'Open my khata',
        () => _sync.moveAnswered(moved: true),
        filled: true,
      ),
    ];
  }
}
