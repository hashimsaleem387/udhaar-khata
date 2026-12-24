import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/utils/rupee_input.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../data/customer_repository.dart';
import '../models/customer.dart';
import '../models/scores.dart';
import '../services/analytics_loader.dart';
import '../services/customer_metrics.dart';
import '../services/privacy_controller.dart';
import '../services/scoring_service.dart';
import '../widgets/privacy_eye_button.dart';
import '../widgets/empty_state.dart';
import '../widgets/masked_amount.dart';
import '../widgets/trust_badge.dart';
import '../core/utils/save_problem.dart';
import '../widgets/load_failed.dart';

/// One customer's analytics: trust and loyalty scores with the reasons,
/// their group, a suggested credit limit, and their payment numbers.
class CustomerAnalyticsScreen extends StatefulWidget {
  final Customer customer;

  const CustomerAnalyticsScreen({super.key, required this.customer});

  @override
  State<CustomerAnalyticsScreen> createState() =>
      _CustomerAnalyticsScreenState();
}

class _CustomerAnalyticsScreenState extends State<CustomerAnalyticsScreen> {
  late Customer _customer;
  CustomerScores? _scores;
  bool _loading = true;
  bool _failed = false;

  /// True once the credit limit was changed here, so the khata reloads.
  bool _changed = false;

  String get _privacyId => PrivacyController.customerId(_customer.id!);

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    _load();
  }

  Future<void> _load() async {
    try {
      final CustomerScores? scores = await loadScoresOf(_customer.id!);
      final Customer? fresh = await CustomerRepository.instance.getCustomer(
        _customer.id!,
      );
      if (!mounted) return;
      setState(() {
        if (fresh != null) _customer = fresh;
        _scores = scores;
        _loading = false;
        _failed = false;
      });
    } catch (error, stack) {
      logError('Could not load customer analytics', error, stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _setLimit(int? paisa) async {
    try {
      await CustomerRepository.instance.updateCustomer(
        _customer.copyWith(creditLimitPaisa: () => paisa),
      );
      _changed = true;
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            paisa == null
                ? 'Credit limit removed'
                : 'Credit limit set'
                      '${PrivacyController.instance.moneyIfShown(paisa, " to ")}',
          ),
        ),
      );
    } catch (error, stack) {
      logError('Could not save the limit', error, stack);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  /// "Edit" on the suggestion: type your own limit (empty = no limit).
  Future<void> _editLimit(int? suggested) async {
    final TextEditingController controller = TextEditingController(
      text: suggested == null ? '' : '${suggested ~/ 100}',
    );
    final String? typed = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true, // small phones, keyboard open
        title: const Text('Credit limit'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: const [RupeeInputFormatter()],
          decoration: const InputDecoration(
            prefixText: "Rs ",
            helperText: 'Leave empty for no limit',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (typed == null) return;
    final int? rupees = wholeRupees(typed);
    await _setLimit(
      rupees == null || rupees == 0 ? null : rupeesToPaisa(rupees),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      // Tell the khata screen to reload if the limit changed.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_customer.name),
          actions: const [PrivacyEyeButton()],
        ),
        body: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return LoadFailed(title: 'Could not load the scores', onRetry: _load);
    }
    final CustomerScores? scores = _scores;
    if (scores == null) {
      return const EmptyState(
        icon: Icons.insights_outlined,
        title: 'No analytics yet',
        message: 'Add some udhaar and payments first.',
      );
    }
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        _ScoreCard(
          title: 'Trust score',
          subtitle: 'Will they pay back on time?',
          score: scores.trust.score,
          badge: TrustBadge(trust: scores.trust),
          caption: scores.trust.isNew
              ? 'Not enough history'
              : scores.trust.tier!.label,
          factors: scores.trust.factors,
          color: TrustBadge.colorOf(scores.trust.tier),
        ),
        const SizedBox(height: AppSpacing.md),
        _ScoreCard(
          title: 'Loyalty score',
          subtitle: 'How valuable is this customer to the shop?',
          score: scores.loyalty.score,
          caption: scores.loyalty.isNew ? 'Not enough history' : null,
          factors: scores.loyalty.factors,
          color: AppColors.primary,
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          child: ListTile(
            leading: const Icon(Icons.groups_2_outlined),
            title: Text('Group: ${scores.segment.label}'),
            subtitle: Text(scores.segment.advice),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _buildLimitCard(scores),
        const SizedBox(height: AppSpacing.md),
        _buildNumbers(scores.metrics),
      ],
    );
  }

  /// Current limit, the suggestion, and buttons to use or change it.
  Widget _buildLimitCard(CustomerScores scores) {
    final int? limit = _customer.creditLimitPaisa;
    final int? suggested = scores.suggestedLimitPaisa;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Credit limit', style: AppTextStyles.bodyBold),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Text('Now: ', style: AppTextStyles.small),
                if (limit == null)
                  Text('no limit', style: AppTextStyles.small)
                else
                  MaskedAmount(
                    amountPaisa: limit,
                    id: _privacyId,
                    style: AppTextStyles.small,
                  ),
              ],
            ),
            Row(
              children: [
                Text('Suggested: ', style: AppTextStyles.small),
                if (suggested == null)
                  Text('after 3 udhaar entries', style: AppTextStyles.small)
                else if (suggested == 0)
                  Text(
                    'Stop giving credit',
                    style: AppTextStyles.bodyBold.copyWith(
                      color: AppColors.gave,
                    ),
                  )
                else
                  MaskedAmount(
                    amountPaisa: suggested,
                    id: _privacyId,
                    style: AppTextStyles.bodyBold,
                  ),
              ],
            ),
            Text(
              'Average monthly payment (last 3 months) × '
              '${scores.trust.tier == null ? '-' : tierLimitFactor(scores.trust.tier!)} '
              'for tier ${scores.trust.tier?.letter ?? '-'}. Only a suggestion.',
              style: AppTextStyles.small,
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                if (suggested != null && suggested > 0 && suggested != limit)
                  FilledButton(
                    onPressed: () => _setLimit(suggested),
                    child: const Text('Use suggestion'),
                  ),
                OutlinedButton(
                  onPressed: () => _editLimit(suggested ?? limit),
                  child: const Text('Edit'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// D3: the customer's payment numbers.
  Widget _buildNumbers(CustomerMetrics m) {
    final DateTime? lastPayment = m.lastPaymentAt;
    final double? days = m.avgDaysToPay;
    final double? onTime = m.onTimeRate;
    final double? kept = m.promiseKeptRate;
    final double? use = m.limitUse;

    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppTextStyles.body)),
          value,
        ],
      ),
    );
    Widget text(String value, {Color? color}) =>
        Text(value, style: AppTextStyles.bodyBold.copyWith(color: color));
    Widget money(int paisa) => MaskedAmount(
      amountPaisa: paisa,
      id: _privacyId,
      style: AppTextStyles.bodyBold,
    );
    String percent(double? rate) =>
        rate == null ? '-' : '${(rate * 100).round()}%';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Numbers', style: AppTextStyles.bodyBold)),
                // One eye for every amount on this screen.
                MaskedAmount(
                  amountPaisa: m.balancePaisa,
                  id: _privacyId,
                  prefix: 'Balance ',
                  style: AppTextStyles.small,
                ),
              ],
            ),
            row(
              'Balance trend (30 days)',
              m.balanceRising
                  ? text('↑ Rising', color: AppColors.gave)
                  : m.balancePaisa < m.balance30DaysAgoPaisa
                  ? text('↓ Falling', color: AppColors.got)
                  : text('→ Same'),
            ),
            row(
              'Oldest unpaid udhaar',
              text(
                m.oldestUnpaidDays == null
                    ? 'None'
                    : '${m.oldestUnpaidDays} days',
              ),
            ),
            row('Lifetime udhaar', money(m.lifetimeCreditPaisa)),
            row('Lifetime paid', money(m.lifetimePaidPaisa)),
            if (m.writtenOffPaisa > 0)
              row('Written off', money(m.writtenOffPaisa)),
            row('Highest balance ever', money(m.maxBalancePaisa)),
            row(
              'Average days to pay',
              text(days == null ? '-' : '${days.round()} days'),
            ),
            row('Paid on time', text(percent(onTime))),
            row(
              'Promises kept',
              text(
                kept == null
                    ? 'No promises yet'
                    : '${percent(kept)} of ${m.promisesResolved}',
              ),
            ),
            row(
              'Broken promises',
              text(
                '${m.brokenPromises}',
                color: m.brokenPromises > 0 ? AppColors.gave : null,
              ),
            ),
            row('Promises moved', text('${m.rescheduleCount}')),
            row(
              'Last payment',
              text(
                lastPayment == null
                    ? 'Never'
                    : '${formatDate(lastPayment)} '
                          '(${m.daysSinceLastPayment} days ago)',
              ),
            ),
            row(
              'Payments per month',
              text(m.paymentsPerMonth.toStringAsFixed(1)),
            ),
            row(
              'Credit limit used',
              text(
                use == null ? 'No limit' : '${(use * 100).round()}%',
                color: use != null && use > 1 ? AppColors.gave : null,
              ),
            ),
            row('Customer for', text('${m.tenureDays} days')),
          ],
        ),
      ),
    );
  }
}

/// A score out of 100 with a bar, and the "why": each factor's points.
class _ScoreCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final int score;
  final Widget? badge;
  final String? caption;
  final List<ScoreFactor> factors;
  final Color color;

  const _ScoreCard({
    required this.title,
    required this.subtitle,
    required this.score,
    this.badge,
    this.caption,
    required this.factors,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final String? caption = this.caption;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppTextStyles.bodyBold),
                      Text(subtitle, style: AppTextStyles.small),
                    ],
                  ),
                ),
                Text(
                  '$score',
                  style: AppTextStyles.amountLarge.copyWith(color: color),
                ),
                Text(' / 100', style: AppTextStyles.small),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: score / 100,
                minHeight: 8,
                color: color,
                backgroundColor: AppColors.segmentBg,
              ),
            ),
            if (badge != null || caption != null) ...[
              const SizedBox(height: AppSpacing.sm),
              // Wrap: the caption moves under the badge if needed.
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ?badge,
                  if (badge != null) const SizedBox(width: AppSpacing.sm),
                  if (caption != null)
                    Text(caption, style: AppTextStyles.small),
                ],
              ),
            ],
            const Divider(height: AppSpacing.lg),
            Text('Why this score', style: AppTextStyles.label),
            for (final ScoreFactor f in factors)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(f.label, style: AppTextStyles.body),
                          Text(f.detail, style: AppTextStyles.small),
                        ],
                      ),
                    ),
                    Text(
                      f.isPenalty
                          ? '${f.points}'
                          : '${f.points} / ${f.maxPoints}',
                      style: AppTextStyles.bodyBold.copyWith(
                        color: f.isPenalty ? AppColors.gave : null,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
