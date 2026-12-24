import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../data/customer_repository.dart';
import '../data/ledger_repository.dart';
import '../data/promise_repository.dart';
import '../data/reload_on_change.dart';
import '../data/reminder_repository.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import '../models/payment_promise.dart';
import '../services/analytics_loader.dart';
import '../services/bad_debt.dart';
import '../services/customer_status.dart';
import '../services/file_share.dart';
import '../services/ledger_timeline.dart';
import '../services/pdf_export.dart';
import '../services/privacy_controller.dart';
import '../services/scoring_service.dart';
import '../services/settings_controller.dart';
import '../widgets/privacy_eye_button.dart';
import '../widgets/bad_debt_dialog.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/contact_actions.dart';
import '../widgets/customer_header.dart';
import '../widgets/empty_state.dart';
import '../widgets/entry_details_sheet.dart';
import '../widgets/ledger_entry_tile.dart';
import '../widgets/masked_amount.dart';
import '../widgets/reason_dialog.dart';
import 'customer_analytics_screen.dart';
import 'customer_form_screen.dart';
import 'customer_settings_screen.dart';
import 'entry_form_screen.dart';
import 'promise_form_screen.dart';
import 'reminder_history_screen.dart';
import '../widgets/try_or_tell.dart';
import '../core/utils/save_problem.dart';
import '../widgets/load_failed.dart';

/// One customer's khata (ledger):
/// - header: name, phone, status, balance behind the eye, how long the
///   oldest udhaar has been waiting, their next promise, when they were
///   last reminded, and their trust score (tap it for the reasons)
/// - action row: Call · WhatsApp · SMS · Reminders · Settings
/// - timeline: entries grouped by day, newest first, with the balance
///   after each one; tap an entry to edit or delete it (with a reason)
/// - bottom: the two big buttons "Udhaar Diya" and "Payment Mili"
/// - app bar: Share statement (PDF), Edit details, and Archive (or
///   Restore when archived)
class CustomerDetailScreen extends StatefulWidget {
  final Customer customer;

  const CustomerDetailScreen({super.key, required this.customer});

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen>
    with ReloadOnChange<CustomerDetailScreen> {
  /// The customer as shown right now (changes after an edit or a new
  /// entry, because the balance changes).
  late Customer _customer;

  /// The timeline: days, newest first.
  List<TimelineDay> _timeline = [];

  /// Their soonest pending promise, or null.
  PaymentPromise? _nextPromise;

  /// True if their latest promise was broken (purple status).
  bool _brokePromise = false;

  /// When they were last sent a reminder ("Last reminded 3 days ago").
  DateTime? _lastReminded;

  /// Their trust and loyalty scores (loaded just after the rest).
  CustomerScores? _scores;

  /// True while the statement PDF is being made.
  bool _sharing = false;

  bool _loading = true;
  bool _loadFailed = false;

  /// All of this customer's amounts share one privacy id (one eye).
  String get _privacyId => PrivacyController.customerId(_customer.id!);

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    _loadData();
  }

  /// After every change: an entry saved here, on another screen, or on
  /// the other phone.
  @override
  Future<void> reload() => _loadData();

  /// Reads the customer (for the new balance), entries and promises.
  Future<void> _loadData() async {
    final int id = _customer.id!;
    try {
      final Customer? fresh = await CustomerRepository.instance.getCustomer(id);
      final List<LedgerEntry> entries = await LedgerRepository.instance
          .getEntries(id);
      final PromiseRepository promises = PromiseRepository.instance;
      final PaymentPromise? next = await promises.nextPendingFor(id);
      final Set<int> broken = await promises.customerIdsWithBrokenPromise();
      final DateTime? lastReminded = await ReminderRepository.instance
          .lastSentFor(id);
      if (!mounted) return;
      setState(() {
        if (fresh != null) _customer = fresh;
        _timeline = buildTimeline(entries);
        _nextPromise = next;
        _brokePromise = broken.contains(id);
        _lastReminded = lastReminded;
        _loading = false;
        _loadFailed = false;
      });
      await _loadScores();
    } catch (error, stack) {
      logError('Could not load customer', error, stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// The trust score is extra information: if it fails, the khata still
  /// works and the trust line is simply not shown.
  Future<void> _loadScores() async {
    try {
      final CustomerScores? scores = await loadScoresOf(_customer.id!);
      if (mounted) setState(() => _scores = scores);
    } catch (error, stack) {
      logError('Could not load scores', error, stack);
    }
  }

  /// Makes the statement PDF and opens the share sheet (WhatsApp, etc.).
  /// It shows every amount, so the fingerprint/PIN is asked first when
  /// that setting is on.
  Future<void> _shareStatement() async {
    if (_sharing) return;
    if (!await PrivacyController.instance.confirmBeforeSharing()) return;
    setState(() => _sharing = true);
    try {
      final DateTime now = DateTime.now();
      final List<LedgerEntry> entries = await LedgerRepository.instance
          .getEntries(_customer.id!);
      final bytes = await statementPdf(
        customer: _customer,
        entries: entries,
        settings: SettingsController.instance.settings,
        now: now,
      );
      await sharePdf(
        bytes,
        'statement_${fileSlug(_customer.name)}_${toDateOnlyString(now)}.pdf',
        text: 'Statement for ${_customer.name}',
      );
    } catch (error, stack) {
      logError('Could not share the statement', error, stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not make the PDF. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  /// Opens the screen with the scores and reasons; reloads if the
  /// credit limit was changed there.
  Future<void> _openAnalytics() =>
      _openAndReload(CustomerAnalyticsScreen(customer: _customer));

  /// Opens a screen. What is saved there shows here by itself when this
  /// screen is back (ReloadOnChange).
  Future<void> _openAndReload(Widget screen) => Navigator.push<bool>(
    context,
    MaterialPageRoute(builder: (context) => screen),
  );

  /// Asks first, then archives the customer. Archiving hides them from
  /// the lists but KEEPS their khata, so nothing is lost.
  Future<void> _archive() async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Archive customer?',
      message:
          '${_customer.name} will be hidden from your lists. '
          'Their khata is kept, and you can bring them back from '
          'Customers → Archived.',
      confirmText: 'Archive',
      isDanger: true,
    );
    if (!confirmed) return;

    if (!mounted) return;
    // The SnackBar belongs to the whole app, so it stays visible on the
    // list after we go back.
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await tryOrTell(messenger, () async {
      await CustomerRepository.instance.archiveCustomer(_customer.id!);
      messenger.showSnackBar(
        SnackBar(content: Text('${_customer.name} archived')),
      );
      if (mounted) Navigator.pop(context);
    }, problem: 'Could not archive. Nothing was changed.');
  }

  /// Brings an archived customer back into the lists.
  /// "Settle as bad debt": writes off the whole balance or part of it,
  /// with a reason. It is a normal entry, so it can be deleted (Undo).
  Future<void> _settleBadDebt() async {
    final BadDebtChoice? choice = await showBadDebtDialog(
      context,
      customerName: _customer.name,
      balancePaisa: _customer.balancePaisa,
    );
    if (choice == null) return;
    try {
      final LedgerEntry entry = writeOffEntry(
        customerId: _customer.id!,
        amountPaisa: choice.amountPaisa,
        reason: choice.reason,
        now: DateTime.now(),
      );
      final int id = await LedgerRepository.instance.addEntry(entry);
      HapticFeedback.mediumImpact();
      await _loadData();
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Written off'
            '${PrivacyController.instance.moneyIfShown(choice.amountPaisa, ": ")}',
          ),
          // Closes by itself after a few seconds (with Undo it would
          // otherwise stay until tapped).
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => tryOrTell(messenger, () async {
              await LedgerRepository.instance.deleteEntry(
                entry.withId(id),
                reason: 'Undo bad debt',
              );
              await _loadData();
            }, problem: 'Could not undo. The write-off is still there.'),
          ),
        ),
      );
    } catch (error, stack) {
      logError('Could not write off', error, stack);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  Future<void> _restore() async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await tryOrTell(messenger, () async {
      await CustomerRepository.instance.unarchiveCustomer(_customer.id!);
      messenger.showSnackBar(
        SnackBar(content: Text('${_customer.name} restored')),
      );
      await _loadData();
    }, problem: 'Could not restore. Nothing was changed.');
  }

  /// Opens the udhaar/payment form for a new entry.
  Future<void> _addEntry(EntryType type) =>
      _openAndReload(EntryFormScreen(customer: _customer, type: type));

  /// Opens "New promise" ("Customer kab dega?") for this customer.
  Future<void> _addPromise() =>
      _openAndReload(PromiseFormScreen(customer: _customer));

  /// Shows Move / Cancel for the pending promise.
  Future<void> _showPromiseActions(PaymentPromise promise) async {
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'Promise for ${formatDateTime(promise.promisedAt)}',
                style: AppTextStyles.bodyBold,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.event_repeat),
              title: const Text('Move to a new time'),
              subtitle: const Text('Counted as rescheduled'),
              onTap: () => Navigator.pop(context, 'move'),
            ),
            ListTile(
              leading: Icon(Icons.cancel_outlined, color: AppColors.gave),
              title: const Text('Cancel promise'),
              onTap: () => Navigator.pop(context, 'cancel'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'move') {
      await _openAndReload(
        PromiseFormScreen(customer: _customer, existing: promise),
      );
    } else if (choice == 'cancel') {
      final bool confirmed = await showConfirmDialog(
        context,
        title: 'Cancel promise?',
        message: 'Its reminders are removed too.',
        confirmText: 'Cancel promise',
        isDanger: true,
      );
      if (!confirmed || !mounted) return;
      await tryOrTell(
        ScaffoldMessenger.of(context),
        () async {
          await PromiseRepository.instance.cancel(promise);
          await _loadData();
        },
        problem: 'Could not cancel the promise. It is still there.',
      );
    }
  }

  /// Shows one entry: items, who added it, its history, Edit / Delete.
  Future<void> _showEntryActions(LedgerEntry entry) async {
    final EntryAction? choice = await showEntryDetails(
      context,
      entry: entry,
      privacyId: _privacyId,
      canEdit: !_customer.isArchived,
    );
    if (!mounted) return;
    if (choice == EntryAction.edit) {
      await _openAndReload(
        EntryFormScreen(customer: _customer, type: entry.type, entry: entry),
      );
    } else if (choice == EntryAction.delete) {
      await _deleteEntry(entry);
    }
  }

  /// Asks why, then hides one entry (e.g. typed by mistake).
  /// An "Undo" button on the message brings it straight back.
  Future<void> _deleteEntry(LedgerEntry entry) async {
    final String? reason = await showReasonDialog(
      context,
      title: 'Delete entry?',
      message:
          '${entry.type.label} of ${formatMoney(entry.amountPaisa.abs())} on '
          '${formatDate(entry.createdAt)}. It is removed from the khata '
          '(a copy stays in the activity log).',
      confirmText: 'Delete',
      isDanger: true,
    );
    if (reason == null || !mounted) return; // Cancelled.

    final LedgerRepository repo = LedgerRepository.instance;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await tryOrTell(messenger, () async {
      await repo.deleteEntry(entry, reason: reason.isEmpty ? null : reason);
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Entry deleted'),
          // Closes by itself after a few seconds (with Undo it would
          // otherwise stay until tapped).
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => tryOrTell(messenger, () async {
              await repo.restoreEntry(entry);
              await _loadData();
            }, problem: 'Could not undo. The entry is still deleted.'),
          ),
        ),
      );
      await _loadData();
    }, problem: 'Could not delete. The entry is still there.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_customer.name),
        actions: [
          const PrivacyEyeButton(),
          IconButton(
            icon: _sharing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'Share statement (PDF)',
            onPressed: _sharing ? null : _shareStatement,
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Edit name and phone',
            onPressed: () =>
                _openAndReload(CustomerFormScreen(customer: _customer)),
          ),
          if (_customer.isArchived)
            IconButton(
              icon: const Icon(Icons.unarchive_outlined),
              tooltip: 'Restore',
              onPressed: _restore,
            )
          else
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (choice) =>
                  choice == 'badDebt' ? _settleBadDebt() : _archive(),
              itemBuilder: (context) => [
                if (_customer.owesMoney)
                  const PopupMenuItem(
                    value: 'badDebt',
                    child: ListTile(
                      leading: Icon(Icons.money_off_outlined),
                      title: Text('Settle as bad debt'),
                    ),
                  ),
                const PopupMenuItem(
                  value: 'archive',
                  child: ListTile(
                    leading: Icon(Icons.archive_outlined),
                    title: Text('Archive'),
                  ),
                ),
              ],
            ),
        ],
      ),
      // One scrolling area: the header scrolls away with the timeline,
      // so short phones still see plenty of entries.
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _buildHeader()),
          ..._buildTimeline(),
        ],
      ),
      // The two big buttons stay at the bottom, easy to reach with a thumb.
      // Archived customers must be restored before adding entries.
      bottomNavigationBar: _customer.isArchived ? null : _buildEntryButtons(),
    );
  }

  /// "Udhaar Diya" (red) and "Payment Mili" (green).
  Widget _buildEntryButtons() {
    Widget bigButton(String text, IconData icon, Color color, EntryType type) {
      return Expanded(
        child: ElevatedButton.icon(
          onPressed: () => _addEntry(type),
          icon: Icon(icon),
          label: Text(text),
          style: ElevatedButton.styleFrom(
            backgroundColor: color,
            foregroundColor: AppColors.onMoney,
            minimumSize: const Size.fromHeight(56),
          ),
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            bigButton(
              'Udhaar Diya',
              Icons.arrow_upward,
              AppColors.gave,
              EntryType.creditGiven,
            ),
            const SizedBox(width: AppSpacing.sm),
            bigButton(
              'Payment Mili',
              Icons.arrow_downward,
              AppColors.got,
              EntryType.paymentReceived,
            ),
          ],
        ),
      ),
    );
  }

  /// The card at the top.
  Widget _buildHeader() {
    final CustomerStatus status = statusOf(
      _customer,
      now: DateTime.now(),
      graceDays: SettingsController.instance.settings.graceDays,
      hasBrokenPromise: _brokePromise,
    );
    return Card(
      margin: const EdgeInsets.all(AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_customer.isArchived) _buildArchivedNote(),
            _buildNameAndBalance(status),
            ..._buildFacts(),
            const SizedBox(height: AppSpacing.sm),
            _buildActionRow(),
          ],
        ),
      ),
    );
  }

  Widget _buildArchivedNote() {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          const Icon(Icons.archive_outlined, size: 18),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              'Archived: hidden from your lists',
              style: AppTextStyles.small,
            ),
          ),
          TextButton(onPressed: _restore, child: const Text('Restore')),
        ],
      ),
    );
  }

  /// Avatar, name, phone, status badges, and the balance.
  Widget _buildNameAndBalance(CustomerStatus status) {
    return CustomerSummary(
      customer: _customer,
      status: status,
      privacyId: _privacyId,
      trust: _scores?.trust,
      onTrustTap: _openAnalytics,
    );
  }

  /// Short lines under the name: due since, next promise, over limit.
  List<Widget> _buildFacts() {
    final DateTime now = DateTime.now();
    final DateTime? oldest = _customer.oldestUnpaidAt;
    final PaymentPromise? promise = _nextPromise;
    final int? limit = _customer.creditLimitPaisa;

    /// One line: a small icon, then any widgets (text, masked amount).
    Widget fact(IconData icon, List<Widget> parts, {Color? color}) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color ?? AppColors.textSecondary),
            const SizedBox(width: AppSpacing.sm),
            // Wrap: with big text, the parts go onto a second line
            // instead of running off the edge.
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: parts,
              ),
            ),
          ],
        ),
      );
    }

    Widget text(String words, {Color? color}) =>
        Text(words, style: AppTextStyles.small.copyWith(color: color));

    final List<Widget> facts = [];
    if (_customer.owesMoney && oldest != null) {
      final int days = daysBetween(oldest, now);
      facts.add(
        fact(Icons.hourglass_bottom, [
          text(
            days == 0
                ? 'Oldest udhaar given today'
                : 'Due since $days ${days == 1 ? 'day' : 'days'} '
                      '(oldest udhaar ${formatDate(oldest)})',
          ),
        ]),
      );
    }
    if (promise != null) {
      // The amount follows the eye: "Promised [hidden] on 22 Dec 2026".
      // Tap it to move or cancel the promise.
      facts.add(
        _TapArea(
          onTap: _customer.isArchived
              ? null
              : () => _showPromiseActions(promise),
          child: fact(Icons.handshake_outlined, [
            Text('Promised ', style: AppTextStyles.small),
            MaskedAmount(
              amountPaisa: promise.amountPaisa,
              id: _privacyId,
              style: AppTextStyles.small,
            ),
            text(' on ${formatDateTime(promise.promisedAt)}'),
            if (!_customer.isArchived) const Icon(Icons.more_horiz, size: 18),
          ]),
        ),
      );
    } else if (_customer.owesMoney && !_customer.isArchived && !_loading) {
      // No promise yet: one tap to note when they will pay.
      facts.add(
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _addPromise,
            icon: const Icon(Icons.handshake_outlined, size: 18),
            label: const Text('Customer kab dega? Add a promise'),
          ),
        ),
      );
    }
    final DateTime? lastReminded = _lastReminded;
    if (lastReminded != null) {
      // Helps avoid reminding the same person too often.
      facts.add(
        fact(Icons.notifications_none, [
          text('Last reminded ${formatRelativeDay(lastReminded, now)}'),
        ]),
      );
    }
    final CustomerScores? scores = _scores;
    if (scores != null) {
      // "Trust B · 72 · Champions · why?" Tap for the full breakdown.
      facts.add(
        _TapArea(
          onTap: _openAnalytics,
          child: fact(Icons.insights_outlined, [
            text(
              scores.trust.isNew
                  ? 'New customer: not enough history yet · see why'
                  : 'Trust ${scores.trust.label} · ${scores.trust.score}'
                        ' · ${scores.segment.label} · see why',
              color: AppColors.primary,
            ),
          ], color: AppColors.primary),
        ),
      );
    }
    // Who added this customer (shared shop): "Added by Bhai · 12 Dec".
    final String addedBy = byWho(_customer.createdBy);
    if (addedBy.isNotEmpty) {
      facts.add(
        fact(Icons.person_outline, [
          text('Added $addedBy · ${formatDate(_customer.createdAt)}'),
        ]),
      );
    }
    if (_customer.isOverLimit && limit != null) {
      facts.add(
        // The limit hides with the other amounts.
        fact(Icons.warning_amber, [
          text('Over the credit limit of ', color: AppColors.gave),
          MaskedAmount(
            amountPaisa: limit,
            id: _privacyId,
            style: AppTextStyles.small.copyWith(color: AppColors.gave),
          ),
        ], color: AppColors.gave),
      );
    }
    return facts;
  }

  /// Call · WhatsApp · SMS · Settings, as icons with a label.
  Widget _buildActionRow() {
    final bool hasPhone = _customer.phone != null;

    StripAction action(IconData icon, String label, VoidCallback? onPressed) =>
        StripAction(icon, label, onPressed);

    return ActionStrip(
      actions: [
        action(
          Icons.call_outlined,
          'Call',
          hasPhone ? () => callCustomer(context, _customer) : null,
        ),
        // After a reminder, reload so "Last reminded" is up to date.
        action(
          Icons.chat_outlined,
          'WhatsApp',
          hasPhone
              ? () async {
                  await sendWhatsAppReminder(context, _customer);
                  await _loadData();
                }
              : null,
        ),
        action(
          Icons.sms_outlined,
          'SMS',
          hasPhone
              ? () async {
                  await sendSmsReminder(context, _customer);
                  await _loadData();
                }
              : null,
        ),
        action(Icons.history, 'Reminders', () async {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (context) => ReminderHistoryScreen(customer: _customer),
            ),
          );
          await _loadData();
        }),
        action(
          Icons.tune,
          'Settings',
          () => _openAndReload(CustomerSettingsScreen(customer: _customer)),
        ),
      ],
    );
  }

  /// The part under the header: spinner, message, or the timeline.
  List<Widget> _buildTimeline() {
    // A message that fills the rest of the screen.
    List<Widget> message(Widget child) => [
      SliverFillRemaining(hasScrollBody: false, child: child),
    ];

    if (_loading) {
      return message(const Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return message(
        LoadFailed(title: 'Could not load history', onRetry: _loadData),
      );
    }
    if (_timeline.isEmpty) {
      return message(
        const EmptyState(
          icon: Icons.receipt_long,
          title: 'No entries yet',
          message: 'Use the buttons below to add udhaar or a payment.',
        ),
      );
    }

    final DateTime now = DateTime.now();
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        sliver: SliverToBoxAdapter(
          child: Text(
            'History · tap an entry for details',
            style: AppTextStyles.label,
          ),
        ),
      ),
      // One piece per day: the day heading, then its entries.
      for (final TimelineDay day in _timeline)
        SliverList.list(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                0,
              ),
              child: Text(
                timelineDayLabel(day.day, now),
                style: AppTextStyles.bodyBold.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            // The day's entries in one rounded card, with thin lines
            // between them.
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                0,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                  border: AppColors.isDark
                      ? Border.all(color: AppColors.border)
                      : null,
                  boxShadow: AppColors.cardShadow,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(
                      children: [
                        for (int i = 0; i < day.rows.length; i++) ...[
                          if (i > 0) const Divider(indent: 64),
                          LedgerEntryTile(
                            entry: day.rows[i].entry,
                            balanceAfterPaisa: day.rows[i].balanceAfterPaisa,
                            privacyId: _privacyId,
                            onTap: () => _showEntryActions(day.rows[i].entry),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.md)),
    ];
  }
}

/// A tappable line that is at least 48 px tall, so it is easy to hit
/// with a thumb even though its text is small.
class _TapArea extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget child;

  const _TapArea({required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Align(alignment: Alignment.centerLeft, child: child),
      ),
    );
  }
}
