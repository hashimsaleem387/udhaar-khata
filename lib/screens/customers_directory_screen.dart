import 'dart:async';

import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../data/customer_repository.dart';
import '../data/data_changes.dart';
import '../data/promise_repository.dart';
import '../models/customer.dart';
import '../models/scores.dart';
import '../services/analytics_loader.dart';
import '../services/customer_directory.dart';
import '../services/customer_status.dart';
import '../services/settings_controller.dart';
import '../widgets/privacy_eye_button.dart';
import '../widgets/contact_actions.dart';
import '../widgets/customer_tile.dart';
import '../widgets/empty_state.dart';
import '../widgets/search_field.dart';
import 'customer_detail_screen.dart';
import 'customer_form_screen.dart';

/// The Customers tab: every customer, with
/// - search by name or phone (waits 300 ms after the last key, so the
///   list doesn't jump on every letter)
/// - filter chips: All, Has dues, Overdue, Promise today, ...
/// - sorting: highest due, oldest due, name, recent activity
/// - swipe right to Call, swipe left for WhatsApp / SMS reminder
///
/// Tapping a row opens the same customer screen as on Home.
class CustomersDirectoryScreen extends StatefulWidget {
  /// Other screens can ask for a filter here, e.g. tapping
  /// "Customers on Udhaar" on Home opens this tab on "Has dues".
  final ValueNotifier<CustomerFilter?>? filterRequest;

  const CustomersDirectoryScreen({super.key, this.filterRequest});

  @override
  State<CustomersDirectoryScreen> createState() =>
      _CustomersDirectoryScreenState();
}

class _CustomersDirectoryScreenState extends State<CustomersDirectoryScreen> {
  /// Customers in the lists (not archived).
  List<Customer> _active = [];

  /// Archived customers, for the "Archived" chip.
  List<Customer> _archived = [];

  Set<int> _brokenPromiseIds = {};
  Set<int> _promiseTodayIds = {};

  /// Trust scores, filled in a moment after the list appears.
  Map<int, TrustScore> _trust = {};

  String _query = '';
  CustomerFilter _filter = CustomerFilter.all;
  DirectorySort _sort = DirectorySort.highestDue;

  /// Waits 300 ms after typing stops before searching.
  Timer? _searchTimer;

  bool _loading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
    // Reload when anything in the database changes, e.g. a payment
    // added from the Home tab.
    DataChanges.instance.addListener(_load);
    SettingsController.instance.addListener(_redraw);
    widget.filterRequest?.addListener(_applyRequestedFilter);
    _applyRequestedFilter();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    DataChanges.instance.removeListener(_load);
    SettingsController.instance.removeListener(_redraw);
    widget.filterRequest?.removeListener(_applyRequestedFilter);
    super.dispose();
  }

  void _redraw() => setState(() {});

  /// Takes a filter another screen asked for, then clears the request.
  void _applyRequestedFilter() {
    final ValueNotifier<CustomerFilter?>? request = widget.filterRequest;
    final CustomerFilter? wanted = request?.value;
    if (request == null || wanted == null) return;
    setState(() => _filter = wanted);
    request.value = null;
  }

  Future<void> _load() async {
    try {
      final CustomerRepository customers = CustomerRepository.instance;
      final PromiseRepository promises = PromiseRepository.instance;
      final List<Customer> active = await customers.getCustomers();
      final List<Customer> archived = await customers.getCustomers(
        archived: true,
      );
      final Set<int> broken = await promises.customerIdsWithBrokenPromise();
      final Set<int> today = await promises.customerIdsWithPendingOn(
        DateTime.now(),
      );
      if (!mounted) return;
      setState(() {
        _active = active;
        _archived = archived;
        _brokenPromiseIds = broken;
        _promiseTodayIds = today;
        _loading = false;
        _loadFailed = false;
      });
      // Scores take a little longer, so the list shows first.
      final Map<int, TrustScore> trust = await loadTrustScores();
      if (mounted) setState(() => _trust = trust);
    } catch (error, stack) {
      logError('Could not load directory', error, stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// Called on every key press; only searches after a 300 ms pause.
  void _onSearchChanged(String text) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = text);
    });
  }

  Future<void> _openCustomer(Customer customer) async {
    FocusScope.of(context).unfocus();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CustomerDetailScreen(customer: customer),
      ),
    );
    // No reload needed: changes there call DataChanges, which reloads.
  }

  Future<void> _openAddCustomer() async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (context) => const CustomerFormScreen()),
    );
  }

  /// Swipe left: choose WhatsApp or SMS.
  Future<void> _chooseReminder(Customer customer) async {
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'Remind ${customer.name}',
                style: AppTextStyles.bodyBold,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.chat_outlined),
              title: const Text('WhatsApp reminder'),
              onTap: () => Navigator.pop(context, 'whatsapp'),
            ),
            ListTile(
              leading: const Icon(Icons.sms_outlined),
              title: const Text('SMS reminder'),
              onTap: () => Navigator.pop(context, 'sms'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'whatsapp') {
      await sendWhatsAppReminder(context, customer);
    } else if (choice == 'sms') {
      await sendSmsReminder(context, customer);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customers'),
        actions: [const PrivacyEyeButton(), _buildSortMenu()],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              0,
            ),
            child: SearchField(
              hintText: 'Search by name or phone',
              onChanged: _onSearchChanged,
            ),
          ),
          _buildFilterChips(),
          Expanded(child: _buildList()),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        // Two "+" buttons (Home and here): give each its own tag.
        heroTag: 'directory_add',
        onPressed: _openAddCustomer,
        icon: const Icon(Icons.person_add),
        label: const Text('Add customer'),
      ),
    );
  }

  Widget _buildSortMenu() {
    return PopupMenuButton<DirectorySort>(
      icon: const Icon(Icons.sort),
      tooltip: 'Sort',
      initialValue: _sort,
      onSelected: (choice) => setState(() => _sort = choice),
      itemBuilder: (context) => [
        for (final DirectorySort option in DirectorySort.values)
          CheckedPopupMenuItem(
            value: option,
            checked: option == _sort,
            child: Text(option.label),
          ),
      ],
    );
  }

  /// A row of chips that scrolls sideways.
  Widget _buildFilterChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          for (final CustomerFilter filter in CustomerFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ChoiceChip(
                label: Text(filter.label),
                selected: filter == _filter,
                onSelected: (_) => setState(() => _filter = filter),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadFailed) {
      return const EmptyState(
        icon: Icons.error_outline,
        title: 'Could not load customers',
        message: 'Close the app and open it again.',
      );
    }

    final bool archivedView = _filter == CustomerFilter.archived;
    final List<Customer> source = archivedView ? _archived : _active;
    if (source.isEmpty) {
      return archivedView
          ? const EmptyState(
              icon: Icons.archive_outlined,
              title: 'No archived customers',
              message:
                  'Customers you archive are kept here, with their khata. '
                  'Open one to restore them.',
            )
          : EmptyState(
              icon: Icons.people_outline,
              title: 'No customers yet',
              message: 'Add your first customer to start their khata.',
              actionLabel: 'Add customer',
              actionIcon: Icons.person_add_alt_1,
              onAction: _openAddCustomer,
            );
    }

    final DateTime now = DateTime.now();
    final int graceDays = SettingsController.instance.settings.graceDays;
    final DirectoryContext filterInfo = DirectoryContext(
      now: now,
      graceDays: graceDays,
      brokenPromiseIds: _brokenPromiseIds,
      promiseTodayIds: _promiseTodayIds,
      trust: _trust,
    );
    final List<Customer> shown = directoryList(
      source,
      query: _query,
      filter: _filter,
      sort: _sort,
      context: filterInfo,
    );

    if (shown.isEmpty) {
      return EmptyState(
        icon: Icons.search_off,
        title: _query.trim().isEmpty
            ? 'Nobody under "${_filter.label}"'
            : 'No match for "${_query.trim()}"',
        message: _query.trim().isEmpty
            ? 'Good news, or try another filter.'
            : 'Check the spelling or the number, or try the "All" filter.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Text(
            '${shown.length} ${shown.length == 1 ? 'customer' : 'customers'}'
            ' · ${_sort.label} · swipe for Call / Remind',
            style: AppTextStyles.label,
          ),
        ),
        Expanded(
          // ListView.builder only builds the rows you can see (lazy).
          child: ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            // Room at the bottom so the "+" button doesn't hide a row.
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: shown.length,
            itemBuilder: (_, index) {
              final Customer customer = shown[index];
              return _buildSwipeRow(customer, now, graceDays);
            },
          ),
        ),
      ],
    );
  }

  /// One row that can be swiped. The row never really goes away:
  /// `confirmDismiss` runs the action and answers "don't remove".
  Widget _buildSwipeRow(Customer customer, DateTime now, int graceDays) {
    Widget swipeBackground(Color color, IconData icon, String text, bool left) {
      return Container(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
        ),
        alignment: left ? Alignment.centerLeft : Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(width: AppSpacing.sm),
            Text(
              text,
              style: AppTextStyles.bodyBold.copyWith(color: Colors.white),
            ),
          ],
        ),
      );
    }

    final Widget tile = CustomerTile(
      customer: customer,
      showStatusBadge: true,
      trust: _trust[customer.id],
      status: statusOf(
        customer,
        now: now,
        graceDays: graceDays,
        hasBrokenPromise: _brokenPromiseIds.contains(customer.id),
      ),
      onTap: () => _openCustomer(customer),
    );

    // Space around each card.
    Widget spaced(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: child,
    );

    // No phone = nothing to swipe to.
    if (customer.phone == null) return spaced(tile);

    return spaced(
      Dismissible(
        key: ValueKey('customer-${customer.id}'),
        background: swipeBackground(
          AppColors.primary,
          Icons.call,
          'Call',
          true,
        ),
        secondaryBackground: swipeBackground(
          AppColors.got,
          Icons.notifications_active_outlined,
          'Remind',
          false,
        ),
        confirmDismiss: (direction) async {
          if (direction == DismissDirection.startToEnd) {
            await callCustomer(context, customer);
          } else {
            await _chooseReminder(customer);
          }
          return false; // Keep the row.
        },
        child: tile,
      ),
    );
  }
}
