import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../data/data_changes.dart';
import '../models/app_settings.dart';
import '../models/scores.dart';
import '../services/action_lists.dart';
import '../services/analytics_loader.dart';
import '../services/analytics_period.dart';
import '../services/analytics_service.dart';
import '../services/csv_export.dart';
import '../services/file_share.dart';
import '../services/insights_service.dart';
import '../services/pdf_export.dart';
import '../services/privacy_controller.dart';
import '../services/settings_controller.dart';
import '../widgets/privacy_eye_button.dart';
import '../widgets/analytics/action_lists_card.dart';
import '../widgets/analytics/aging_card.dart';
import '../widgets/analytics/insights_card.dart';
import '../widgets/analytics/overview_card.dart';
import '../widgets/analytics/segment_grid.dart';
import '../widgets/analytics/trend_chart.dart';
import '../widgets/empty_state.dart';
import 'analytics_customers_screen.dart';

/// What the export menu can make.
enum _Export { pdf, summaryCsv, customersCsv }

/// The Analytics tab: a date range at the top, then insights, the big
/// numbers, how old the udhaar is, the monthly trend, "what to do
/// today" lists and the customer groups. Export as PDF or CSV.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  AnalyticsPeriod _choice = AnalyticsPeriod.thisMonth;
  DateTimeRange? _customRange;

  AnalyticsReport? _report;
  bool _loading = true;
  bool _failed = false;
  bool _exporting = false;

  /// Counts loads, so an older, slower load can't overwrite a newer one.
  int _loadNumber = 0;

  @override
  void initState() {
    super.initState();
    _load();
    DataChanges.instance.addListener(_load);
  }

  @override
  void dispose() {
    DataChanges.instance.removeListener(_load);
    super.dispose();
  }

  Period get _period => periodFor(
    _choice,
    DateTime.now(),
    customStart: _customRange?.start,
    customEnd: _customRange?.end,
  );

  Future<void> _load() async {
    final int number = ++_loadNumber;
    try {
      final AnalyticsReport report = await loadAnalyticsReport(_period);
      if (!mounted || number != _loadNumber) return;
      setState(() {
        _report = report;
        _loading = false;
        _failed = false;
      });
    } catch (error, stack) {
      logError('Could not load analytics', error, stack);
      if (!mounted || number != _loadNumber) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _choose(AnalyticsPeriod choice) async {
    if (choice == AnalyticsPeriod.custom) {
      final DateTime now = DateTime.now();
      final DateTimeRange? range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: now,
        initialDateRange:
            _customRange ??
            DateTimeRange(start: DateTime(now.year, now.month), end: now),
      );
      if (range == null) return;
      _customRange = range;
    }
    setState(() {
      _choice = choice;
      _loading = true;
    });
    await _load();
  }

  void _openList(
    String title,
    List<int> ids, {
    Map<int, String> details = const {},
  }) {
    final AnalyticsReport? report = _report;
    if (report == null) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => AnalyticsCustomersScreen(
          title: title,
          customerIds: ids,
          report: report,
          details: details,
        ),
      ),
    );
  }

  /// Makes the file and opens the share sheet. Files show every amount,
  /// so the fingerprint/PIN is asked first when that setting is on.
  Future<void> _export(_Export what) async {
    final AnalyticsReport? report = _report;
    if (report == null || _exporting) return;
    if (!await PrivacyController.instance.confirmBeforeSharing()) return;
    setState(() => _exporting = true);
    final AppSettings settings = SettingsController.instance.settings;
    final String day = toDateOnlyString(report.now);
    try {
      switch (what) {
        case _Export.pdf:
          await sharePdf(
            await analyticsPdf(report: report, settings: settings),
            'analytics_$day.pdf',
          );
        case _Export.summaryCsv:
          await shareCsv(
            summaryCsv(report, shopName: settings.shopName),
            'analytics_summary_$day.csv',
          );
        case _Export.customersCsv:
          await shareCsv(customersCsv(report), 'customers_$day.csv');
      }
    } catch (error, stack) {
      logError('Could not export', error, stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not make the file. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Analytics'),
        actions: [
          const PrivacyEyeButton(),
          PopupMenuButton<_Export>(
            tooltip: 'Export',
            enabled: _report != null && !_exporting,
            icon: _exporting
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share),
            onSelected: _export,
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _Export.pdf,
                child: ListTile(
                  leading: Icon(Icons.picture_as_pdf_outlined),
                  title: Text('Report (PDF)'),
                ),
              ),
              PopupMenuItem(
                value: _Export.summaryCsv,
                child: ListTile(
                  leading: Icon(Icons.table_chart_outlined),
                  title: Text('Summary (CSV)'),
                ),
              ),
              PopupMenuItem(
                value: _Export.customersCsv,
                child: ListTile(
                  leading: Icon(Icons.people_outline),
                  title: Text('Customer list (CSV)'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPeriodChips(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  /// This month · Last month · 3 months · 6 months · Custom.
  Widget _buildPeriodChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Row(
        children: [
          for (final AnalyticsPeriod p in AnalyticsPeriod.values)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ChoiceChip(
                label: Text(p.label),
                selected: p == _choice,
                onSelected: (_) => _choose(p),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final AnalyticsReport? report = _report;
    if (_loading && report == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_failed || report == null) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const EmptyState(
            icon: Icons.error_outline,
            title: 'Could not work out the numbers',
          ),
          TextButton(onPressed: _load, child: const Text('Try again')),
        ],
      );
    }
    if (report.customers.isEmpty) {
      return const EmptyState(
        icon: Icons.insights_outlined,
        title: 'No customers yet',
        message: 'Add customers and their udhaar to see analytics here.',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(report.period.label, style: AppTextStyles.label),
              ),
              if (_loading)
                const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          InsightsCard(
            insights: report.insights,
            onOpen: (Insight i) => _openList('Insight', i.customerIds),
          ),
          const SizedBox(height: AppSpacing.sm),
          OverviewCard(report: report),
          const SizedBox(height: AppSpacing.sm),
          AgingCard(
            aging: report.aging,
            onOpen: (AgingTotal a) =>
                _openList('Unpaid ${a.bucket.label}', _byBalance(report, a)),
          ),
          const SizedBox(height: AppSpacing.sm),
          TrendCard(months: report.trend),
          const SizedBox(height: AppSpacing.sm),
          ActionListsCard(
            lists: report.actionLists,
            onOpen: (ActionList list) => _openList(
              list.kind.title,
              list.customerIds,
              details: {
                for (final ActionItem i in list.items) i.customerId: i.detail,
              },
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SegmentGrid(
            segments: report.segments,
            onOpen: (CustomerSegment s) =>
                _openList(s.label, report.segments[s] ?? const []),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Scores are simple rules, not a judgement of the person. '
            'Open a customer to see exactly why they got their score.',
            style: AppTextStyles.small,
          ),
        ],
      ),
    );
  }

  /// A bucket's customers, biggest balance first.
  List<int> _byBalance(AnalyticsReport report, AgingTotal a) {
    int balance(int id) => report.scores[id]?.metrics.balancePaisa ?? 0;
    return a.customerIds.toList()
      ..sort((x, y) => balance(y).compareTo(balance(x)));
  }
}
