import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/utils/rupee_input.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/money_format.dart';
import '../data/customer_repository.dart';
import '../data/promise_repository.dart';
import '../data/reminder_batch_repository.dart';
import '../data/reminder_repository.dart';
import '../data/template_repository.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/message_language.dart';
import '../models/reminder.dart';
import '../models/reminder_channel.dart';
import '../models/reminder_item.dart';
import '../models/reminder_template.dart';
import '../services/bulk_sources.dart';
import '../services/customer_directory.dart';
import '../services/privacy_controller.dart';
import '../services/reminder_messages.dart';
import '../services/settings_controller.dart';
import '../widgets/privacy_eye_button.dart';
import '../widgets/bulk_customer_tile.dart';
import '../widgets/empty_state.dart';
import '../widgets/masked_amount.dart';
import 'send_queue_screen.dart';
import '../core/utils/save_problem.dart';
import '../widgets/load_failed.dart';

/// Bulk reminders: pick a list (e.g. "Overdue only"), untick anyone you
/// don't want, choose the tone, language and WhatsApp/SMS, check each
/// message, then send them one by one with the send queue.
///
/// Analytics can open it with a ready list ("Remind all in this list"):
/// then `presetTitle` names the list and `presetIds` are its customers.
class BulkReminderScreen extends StatefulWidget {
  final String? presetTitle;
  final List<int>? presetIds;

  const BulkReminderScreen({super.key, this.presetTitle, this.presetIds});

  @override
  State<BulkReminderScreen> createState() => _BulkReminderScreenState();
}

class _BulkReminderScreenState extends State<BulkReminderScreen> {
  final _amountController = TextEditingController(text: '5000');

  // Loaded once.
  List<Customer> _all = [];
  List<ReminderTemplate> _templates = [];
  Map<int, DateTime> _lastSent = {};
  DirectoryContext _context = DirectoryContext(
    now: DateTime.now(),
    graceDays: 1,
  );
  bool _loading = true;
  bool _failed = false;

  // Your choices.
  BulkSource _source = BulkSource.overdue;
  TemplateTone _tone = TemplateTone.friendly;

  /// Null = each customer's own language.
  MessageLanguage? _language;
  ReminderChannel _channel = ReminderChannel.whatsapp;
  bool _showPreviews = false;
  Set<int> _selected = {};
  bool _starting = false;

  /// The ready list from Analytics. Null after "Other list".
  List<int>? _presetIds;

  @override
  void initState() {
    super.initState();
    _presetIds = widget.presetIds;
    _load();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final DateTime now = DateTime.now();
      final PromiseRepository promises = PromiseRepository.instance;
      final List<Customer> all = await CustomerRepository.instance
          .getCustomers();
      final DirectoryContext context = DirectoryContext(
        now: now,
        graceDays: SettingsController.instance.settings.graceDays,
        brokenPromiseIds: await promises.customerIdsWithBrokenPromise(),
        promiseTodayIds: await promises.customerIdsWithPendingOn(now),
      );
      final List<ReminderTemplate> templates = await TemplateRepository.instance
          .getTemplates();
      final Map<int, DateTime> lastSent = await ReminderRepository.instance
          .lastSentTimes();
      if (!mounted) return;
      setState(() {
        _all = all;
        _context = context;
        _templates = templates;
        _lastSent = lastSent;
        _loading = false;
        _failed = false;
      });
      _selectAll();
    } catch (error, stack) {
      logError('Could not load bulk list', error, stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  int get _minAmountPaisa =>
      rupeesToPaisa(wholeRupees(_amountController.text) ?? 0);

  /// The customers in the chosen list (or in the ready list, in its
  /// order, leaving out anyone who has paid up since).
  List<Customer> get _candidates {
    final List<int>? preset = _presetIds;
    if (preset == null) {
      return bulkCandidates(
        _all,
        _source,
        _context,
        minAmountPaisa: _minAmountPaisa,
      );
    }
    final Map<int, Customer> byId = {for (final Customer c in _all) c.id!: c};
    return [
      for (final int id in preset)
        if (byId[id] case final Customer c when c.owesMoney) c,
    ];
  }

  /// What the run is called in History.
  String get _sourceLabel {
    if (_presetIds != null) return widget.presetTitle ?? 'Analytics list';
    return _source == BulkSource.amountAbove
        ? 'Owes more than ${formatMoney(_minAmountPaisa)}'
        : _source.label;
  }

  /// Ticks everyone in the list who has a phone (the default).
  void _selectAll() {
    setState(() {
      _selected = {
        for (final Customer c in _candidates)
          if (c.phone != null) c.id!,
      };
    });
  }

  void _selectNone() => setState(() => _selected = {});

  String _messageFor(Customer customer, AppSettings settings, DateTime now) {
    return customerMessage(customer, settings, _templateFor(customer), now);
  }

  ReminderTemplate? _templateFor(Customer customer) =>
      pickTemplate(_templates, _language ?? customer.messageLanguage, _tone);

  /// Saves the run, then opens the send queue.
  Future<void> _start(List<Customer> chosen) async {
    if (_starting || chosen.isEmpty) return;
    setState(() => _starting = true);
    final AppSettings settings = SettingsController.instance.settings;
    final DateTime now = DateTime.now();
    try {
      final ReminderBatchRepository batches = ReminderBatchRepository.instance;
      final String source = _sourceLabel;
      final int batchId = await batches.createBatch(
        source: source,
        channel: _channel,
        reminders: [
          for (final Customer c in chosen)
            Reminder(
              customerId: c.id!,
              scheduledAt: now,
              channel: _channel,
              templateId: _templateFor(c)?.id,
              renderedMessage: _messageFor(c, settings, now),
              kind: ReminderKind.bulk,
            ),
        ],
      );
      final List<ReminderItem> items = await batches.openItems(batchId);
      if (!mounted) return;
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (context) =>
              SendQueueScreen(title: 'Bulk: $source', items: items),
        ),
      );
    } catch (error, stack) {
      logError('Could not start bulk reminders', error, stack);
      if (!mounted) return;
      setState(() => _starting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saveProblem(error, 'Could not start. Please try again.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Bulk reminders')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_failed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Bulk reminders')),
        body: LoadFailed(title: 'Could not load customers', onRetry: _load),
      );
    }
    final List<Customer> candidates = _candidates;
    final List<Customer> chosen = [
      for (final Customer c in candidates)
        if (_selected.contains(c.id) && c.phone != null) c,
    ];
    final ({int count, int totalPaisa}) totals = selectionTotals(
      chosen,
      _selected,
    );
    final AppSettings settings = SettingsController.instance.settings;
    final DateTime now = DateTime.now();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bulk reminders'),
        actions: const [PrivacyEyeButton()],
      ),
      body: ListView(
        children: [
          _buildChoices(),
          const Divider(),
          _buildSelectionBar(candidates, totals),
          if (candidates.isEmpty)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: EmptyState(
                icon: Icons.people_outline,
                title: 'Nobody in this list',
                message: 'Choose another list above.',
              ),
            ),
          for (final Customer c in candidates)
            BulkCustomerTile(
              customer: c,
              selected: _selected.contains(c.id),
              lastReminded: _lastSent[c.id],
              preview: _showPreviews ? _messageFor(c, settings, now) : null,
              onChanged: (on) => setState(() {
                on ? _selected.add(c.id!) : _selected.remove(c.id);
              }),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: ElevatedButton.icon(
            onPressed: chosen.isEmpty || _starting
                ? null
                : () => _start(chosen),
            icon: const Icon(Icons.send),
            label: Text('Start sending (${chosen.length})'),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
          ),
        ),
      ),
    );
  }

  /// List, amount, tone, language, channel and "show messages".
  Widget _buildChoices() {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_presetIds != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.insights_outlined),
              title: Text(_sourceLabel),
              subtitle: const Text('From Analytics'),
              trailing: TextButton(
                onPressed: () {
                  _presetIds = null;
                  _selectAll();
                },
                child: const Text('Other list'),
              ),
            )
          else
            DropdownButtonFormField<BulkSource>(
              // Long choices end with "…" instead of running off the screen.
              isExpanded: true,
              initialValue: _source,
              decoration: const InputDecoration(labelText: 'Who'),
              items: [
                for (final BulkSource s in BulkSource.values)
                  DropdownMenuItem(value: s, child: Text(s.label)),
              ],
              onChanged: (s) {
                if (s == null) return;
                _source = s;
                _selectAll();
              },
            ),
          if (_presetIds == null && _source == BulkSource.amountAbove) ...[
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _amountController,
              decoration: const InputDecoration(
                labelText: 'Owes more than',
                prefixText: 'Rs ',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: const [RupeeInputFormatter()],
              onChanged: (_) => _selectAll(),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text('Tone', style: AppTextStyles.label),
          const SizedBox(height: AppSpacing.xs),
          SegmentedButton<TemplateTone>(
            segments: [
              for (final TemplateTone t in TemplateTone.values)
                ButtonSegment(value: t, label: Text(t.label)),
            ],
            selected: {_tone},
            onSelectionChanged: (s) => setState(() => _tone = s.first),
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<MessageLanguage?>(
            // Long choices end with "…" instead of running off the screen.
            isExpanded: true,
            initialValue: _language,
            decoration: const InputDecoration(labelText: 'Language'),
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text("Each customer's own language"),
              ),
              for (final MessageLanguage l in MessageLanguage.values)
                DropdownMenuItem(value: l, child: Text(l.label)),
            ],
            onChanged: (l) => setState(() => _language = l),
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<ReminderChannel>(
            segments: [
              for (final ReminderChannel c in ReminderChannel.values)
                ButtonSegment(value: c, label: Text(c.label)),
            ],
            selected: {_channel},
            onSelectionChanged: (s) => setState(() => _channel = s.first),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show each message'),
            value: _showPreviews,
            onChanged: (on) => setState(() => _showPreviews = on),
          ),
        ],
      ),
    );
  }

  /// "Select all / none" and "23 selected · Rs 112,000".
  Widget _buildSelectionBar(
    List<Customer> candidates,
    ({int count, int totalPaisa}) totals,
  ) {
    final bool allSelected =
        totals.count > 0 &&
        totals.count == candidates.where((c) => c.phone != null).length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      child: Row(
        children: [
          Checkbox(
            value: allSelected,
            onChanged: (on) => on == true ? _selectAll() : _selectNone(),
          ),
          Flexible(
            child: Text(
              '${totals.count} selected · ',
              style: AppTextStyles.bodyBold,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: MaskedAmount(
              amountPaisa: totals.totalPaisa,
              id: PrivacyController.remindersId,
              style: AppTextStyles.bodyBold,
            ),
          ),
        ],
      ),
    );
  }
}
