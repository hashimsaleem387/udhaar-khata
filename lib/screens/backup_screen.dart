import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../data/backup_repository.dart';
import '../data/data_changes.dart';
import '../data/khata_merge.dart';
import '../data/schema.dart';
import '../models/app_settings.dart';
import '../services/backup_format.dart';
import '../services/file_share.dart';
import '../services/privacy_controller.dart';
import '../services/settings_controller.dart';
import '../services/sync/shop_sync.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/khata_compare_table.dart';
import '../widgets/save_settings.dart';
import '../core/utils/save_problem.dart';

/// Backup and restore.
/// - Back up: every customer, entry, promise, reminder and setting goes
///   into one file, which you share to Google Drive, WhatsApp (to
///   yourself), email...
/// - Restore: pick such a file; it is checked first, then it REPLACES
///   everything on this phone (after keeping a copy of the old data).
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;

  static const Map<int, String> _reminderChoices = {
    7: 'Every 7 days',
    14: 'Every 14 days',
    30: 'Every 30 days',
    0: 'Never',
  };

  void _show(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _backUp() async {
    if (_busy) return;
    // The file has every amount: fingerprint/PIN first when that is on.
    if (!await PrivacyController.instance.confirmBeforeSharing()) return;
    setState(() => _busy = true);
    try {
      final DateTime now = DateTime.now();
      final String json = await BackupRepository.instance.exportJson(now: now);
      final bool shared = await shareFile(
        Uint8List.fromList(utf8.encode(json)),
        fileName: backupFileName(now),
        mimeType: 'application/json',
        text: 'Udhaar Khata backup ${formatDate(now)}',
      );
      if (shared) {
        final AppSettings s = SettingsController.instance.settings;
        await SettingsController.instance.update(
          s.copyWith(lastBackupAt: () => now),
        );
        if (mounted) _show('Backup made. Keep the file somewhere safe.');
      }
    } catch (error, stack) {
      logError('Backup failed', error, stack);
      if (mounted) {
        _show(
          saveProblem(error, 'Could not make the backup. Please try again.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    // In a shop, only the owner may bring a whole khata in.
    final bool inShop = ShopSync.instance.shop != null;
    if (inShop && !ShopSync.instance.isOwner) {
      _show('Only the shop owner can restore a backup.');
      return;
    }
    setState(() => _busy = true);
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        dialogTitle: 'Choose a backup file',
      );
      if (file == null) return; // cancelled
      final String text = utf8.decode(await file.readAsBytes());
      final BackupSummary backup = decodeBackup(
        text,
        currentSchemaVersion: schemaVersion,
      );
      if (inShop) {
        await _addToShop(KhataSource(backup));
        return;
      }
      final now = await BackupRepository.instance.currentCounts();
      if (!mounted) return;
      final bool sure = await showConfirmDialog(
        context,
        title: 'Replace everything?',
        message:
            '${backup.description}.\n\n'
            'This will REPLACE all data on this phone '
            '(${now.customers} customers, ${now.entries} entries). '
            'A copy of the current data is kept on the phone first.',
        confirmText: 'Replace',
        isDanger: true,
      );
      if (!sure) return;
      await BackupRepository.instance.restore(backup);
      // Settings came from the backup too; everything else reloads.
      await SettingsController.instance.load();
      DataChanges.instance.notify();
      if (mounted) _show('Restored: ${backup.description}');
    } on BackupException catch (error) {
      if (mounted) _show(error.message);
    } on ShopSyncException catch (error) {
      if (mounted) _show(error.message);
    } on KhataMismatchException catch (error) {
      if (mounted) _show('$error');
    } catch (error, stack) {
      logError('Restore failed', error, stack);
      if (mounted) {
        _show(
          saveProblem(
            error,
            'Could not restore. Nothing was changed on this phone.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// In a shop, a backup is ADDED: what is already there stays, and
  /// nothing is added twice.
  Future<void> _addToShop(KhataSource source) async {
    if (!mounted) return;
    final String shop = ShopSync.instance.shopName ?? 'the shop';
    final bool sure = await showConfirmDialog(
      context,
      title: 'Add this backup to $shop?',
      message:
          '${source.tables.description}.\n\n'
          'Customers and entries that are missing in the shop are added. '
          'Nothing is added twice, and newer changes in the shop stay.',
      confirmText: 'Add',
    );
    if (!sure) return;
    final KhataMergeResult result = await ShopSync.instance.addKhata(source);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true, // small phones, keyboard open
        title: const Text('Backup restored'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              KhataCompareTable(
                columns: {'In backup': result.before, 'In shop': result.after},
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'New: ${result.newCustomers} customers, '
                '${result.newEntries} entries.'
                '${result.keptNewer > 0 ? ' ${result.keptNewer} newer '
                          'changes in the shop were kept.' : ''}',
                style: AppTextStyles.small,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsController.instance,
      builder: (context, _) {
        final AppSettings s = SettingsController.instance.settings;
        final DateTime? last = s.lastBackupAt;
        return Scaffold(
          appBar: AppBar(title: const Text('Backup & restore')),
          body: ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              if (_busy) const LinearProgressIndicator(),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Back up', style: AppTextStyles.bodyBold),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        last == null
                            ? 'Last backup: never'
                            : 'Last backup: ${formatDateTime(last)}',
                        style: AppTextStyles.body.copyWith(
                          color: last == null ? AppColors.gave : null,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Makes one file with all customers, entries, promises, '
                        'reminders and settings. Save it to Google Drive or '
                        'send it to yourself. Keep it private: it has every '
                        'amount.',
                        style: AppTextStyles.small,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      FilledButton.icon(
                        onPressed: _busy ? null : _backUp,
                        icon: const Icon(Icons.cloud_upload_outlined),
                        label: const Text('Back up now'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      DropdownButtonFormField<int>(
                        // Long choices end with "…" instead of running off the screen.
                        isExpanded: true,
                        initialValue:
                            _reminderChoices.containsKey(s.backupReminderDays)
                            ? s.backupReminderDays
                            : 7,
                        decoration: const InputDecoration(
                          labelText: 'Remind me to back up',
                        ),
                        items: [
                          for (final MapEntry<int, String> c
                              in _reminderChoices.entries)
                            DropdownMenuItem(
                              value: c.key,
                              child: Text(c.value),
                            ),
                        ],
                        onChanged: (days) {
                          if (days == null) return;
                          saveSettings(
                            context,
                            s.copyWith(backupReminderDays: days),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Restore', style: AppTextStyles.bodyBold),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        ShopSync.instance.shop != null
                            ? 'Choose a backup file. It is checked first; '
                                  'then what is missing is added to the shop. '
                                  'Nothing is added twice.'
                            : 'Choose a backup file. It is checked first; '
                                  'then it replaces everything on this phone. '
                                  'Use it to go back to an older backup.',
                        style: AppTextStyles.small,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _restore,
                        icon: const Icon(Icons.restore),
                        label: const Text('Restore from a file'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          foregroundColor: AppColors.gave,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
