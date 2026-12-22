import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/customer_search.dart';
import '../data/customer_repository.dart';
import '../data/data_changes.dart';
import '../data/promise_repository.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../services/backup_format.dart';
import '../services/customer_directory.dart';
import '../services/customer_status.dart';
import '../services/settings_controller.dart';
import '../widgets/privacy_eye_button.dart';
import '../widgets/backup_reminder_card.dart';
import '../widgets/customer_tile.dart';
import '../widgets/customers_on_udhaar_card.dart';
import '../widgets/empty_state.dart';
import '../widgets/home_greeting.dart';
import '../widgets/quick_add_sheet.dart';
import '../widgets/search_field.dart';
import '../widgets/total_outstanding_card.dart';
import '../widgets/sync_status_icon.dart';
import 'backup_screen.dart';
import 'customer_detail_screen.dart';
import 'customer_form_screen.dart';

/// The first screen:
/// - "Total Udhaar Outstanding" (hidden behind the eye) and the overdue part
/// - "Customers on Udhaar": how many owe, how many are overdue, promises today
/// - search box and the customer list, each row with a status dot and
///   its own eye
///
/// The cards scroll away with the list, so small phones still have room
/// for the customers.
class HomeScreen extends StatefulWidget {
  /// Opens the Customers tab with a filter (tapping the
  /// "Customers on Udhaar" card). Null in tests = the card does nothing.
  final void Function(CustomerFilter filter)? onOpenCustomers;

  const HomeScreen({super.key, this.onOpenCustomers});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// ALL customers loaded from the database (not filtered).
  List<Customer> _customers = [];

  /// Customers whose latest promise was broken (purple dot).
  Set<int> _brokenPromiseIds = {};

  /// Pending promises that fall on today.
  int _promisesDueToday = 0;

  /// What is typed in the search box.
  String _query = '';

  /// The chosen order. Starts with who owes the most.
  CustomerSort _sort = CustomerSort.highestBalance;

  /// True while we are still loading, to show a spinner.
  bool _loading = true;

  /// True if the database could not be read, to show a message.
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    // Load the saved customers once, when the screen opens.
    _loadCustomers();
    // Redraw when a setting changes (e.g. grace days).
    SettingsController.instance.addListener(_onSettingsChanged);
    // Reload when the database changes on another tab.
    DataChanges.instance.addListener(_loadCustomers);
  }

  @override
  void dispose() {
    SettingsController.instance.removeListener(_onSettingsChanged);
    DataChanges.instance.removeListener(_loadCustomers);
    super.dispose();
  }

  void _onSettingsChanged() => setState(() {});

  /// Reads customers and promise info, then redraws the screen.
  Future<void> _loadCustomers() async {
    try {
      // Three small reads: customers, broken promises, promises today.
      final List<Customer> customers = await CustomerRepository.instance
          .getCustomers();
      final Set<int> broken = await PromiseRepository.instance
          .customerIdsWithBrokenPromise();
      final int promisesToday = await PromiseRepository.instance.countPendingOn(
        DateTime.now(),
      );
      // The user may have left the screen while we were loading.
      if (!mounted) return;
      setState(() {
        _customers = customers;
        _brokenPromiseIds = broken;
        _promisesDueToday = promisesToday;
        _loading = false;
        _loadFailed = false;
      });
    } catch (error, stack) {
      // If the database can't be opened, show a message instead of
      // crashing. `debugPrint` writes the real error to the console.
      logError('Could not load customers', error, stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// Opens the empty form. If a customer was saved, reload the list.
  /// "Later" on the backup note: hidden until the app is opened again.
  bool _backupLater = false;

  /// Show the "Back up your khata" note? (Old or no backup, and there
  /// are customers to lose.)
  bool get _showBackupReminder {
    if (_backupLater) return false;
    final AppSettings s = SettingsController.instance.settings;
    return backupReminderDue(
      reminderDays: s.backupReminderDays,
      lastBackupAt: s.lastBackupAt,
      hasData: _customers.isNotEmpty,
      now: DateTime.now(),
    );
  }

  void _openBackup() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (context) => const BackupScreen()),
    );
  }

  /// Opens "Add customer". With [search], the name or number typed in
  /// the search box is filled in already.
  Future<void> _openAddCustomer([String search = '']) async {
    final prefill = newCustomerPrefill(search);
    final bool? saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => CustomerFormScreen(
          initialName: prefill.name,
          initialPhone: prefill.phone,
        ),
      ),
    );
    if (saved == true) await _loadCustomers();
  }

  /// Opens a customer's detail screen. They may add entries, edit or
  /// archive there, so always reload when coming back.
  Future<void> _openCustomer(Customer customer) async {
    // Hide the keyboard if the search box was open.
    FocusScope.of(context).unfocus();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CustomerDetailScreen(customer: customer),
      ),
    );
    await _loadCustomers();
  }

  @override
  Widget build(BuildContext context) {
    final int graceDays = SettingsController.instance.settings.graceDays;
    final DateTime now = DateTime.now();

    // The cards always count ALL customers, even while searching.
    final PortfolioSummary summary = PortfolioSummary.from(
      _customers,
      now: now,
      graceDays: graceDays,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Udhaar Khata'),
        actions: [
          const SyncStatusIcon(),
          const PrivacyEyeButton(),
          _buildSortMenu(),
        ],
      ),
      // CustomScrollView = one scrolling area made of pieces ("slivers"):
      // the cards and search box, then the list.
      body: CustomScrollView(
        // Scrolling the list hides the keyboard.
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              0,
            ),
            sliver: SliverList.list(
              children: [
                HomeGreeting(
                  shopName: SettingsController.instance.settings.shopName,
                  today: now,
                ),
                const SizedBox(height: AppSpacing.md),
                if (_showBackupReminder) ...[
                  BackupReminderCard(
                    lastBackupAt:
                        SettingsController.instance.settings.lastBackupAt,
                    onBackUp: _openBackup,
                    onLater: () => setState(() => _backupLater = true),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                TotalOutstandingCard(
                  totalPaisa: summary.totalOutstandingPaisa,
                  overduePaisa: summary.overduePaisa,
                ),
                const SizedBox(height: AppSpacing.sm),
                CustomersOnUdhaarCard(
                  customersOwing: summary.customersOwing,
                  overdueCustomers: summary.overdueCustomers,
                  promisesDueToday: _promisesDueToday,
                  onTap: widget.onOpenCustomers == null
                      ? null
                      : () => widget.onOpenCustomers!(CustomerFilter.hasDues),
                ),
                // Only show the search box once there are customers.
                if (_customers.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  SearchField(
                    hintText: 'Search customer by name',
                    onChanged: (text) => setState(() => _query = text),
                  ),
                ],
              ],
            ),
          ),
          ..._buildListSlivers(now, graceDays),
        ],
      ),
      // No customers yet: "Add customer". Otherwise "Quick add" (pick a
      // customer → amount → Udhaar / Payment); new customers are added
      // from the Customers tab.
      floatingActionButton: _customers.isEmpty
          ? FloatingActionButton.extended(
              // Two "+" buttons (Home and Customers): give each its own tag.
              heroTag: 'home_add',
              onPressed: _openAddCustomer,
              icon: const Icon(Icons.person_add),
              label: const Text('Add customer'),
            )
          : FloatingActionButton.extended(
              heroTag: 'home_add',
              onPressed: () => showQuickAdd(context),
              icon: const Icon(Icons.bolt),
              label: const Text('Quick add'),
            ),
    );
  }

  /// The sort button in the app bar. Tapping it shows the two choices,
  /// with a tick next to the current one.
  Widget _buildSortMenu() {
    return PopupMenuButton<CustomerSort>(
      icon: const Icon(Icons.sort),
      tooltip: 'Sort',
      initialValue: _sort,
      onSelected: (choice) => setState(() => _sort = choice),
      itemBuilder: (context) => [
        // One menu row for each value of the enum.
        for (final CustomerSort option in CustomerSort.values)
          CheckedPopupMenuItem(
            value: option,
            checked: option == _sort,
            child: Text(option.label),
          ),
      ],
    );
  }

  /// The part under the search box: spinner, a message, or the list.
  List<Widget> _buildListSlivers(DateTime now, int graceDays) {
    // A message that fills the rest of the screen.
    List<Widget> message(Widget child) => [
      SliverFillRemaining(hasScrollBody: false, child: child),
    ];

    if (_loading) {
      return message(const Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return message(
        const EmptyState(
          icon: Icons.error_outline,
          title: 'Could not load customers',
          message: 'Close the app and open it again.',
        ),
      );
    }
    if (_customers.isEmpty) {
      return message(
        EmptyState(
          icon: Icons.people_outline,
          title: 'No customers yet',
          message: 'Add your first customer to start their khata.',
          actionLabel: 'Add customer',
          actionIcon: Icons.person_add_alt_1,
          onAction: _openAddCustomer,
        ),
      );
    }

    // Filter by the search text and put in the chosen order.
    final List<Customer> shown = searchAndSortCustomers(
      _customers,
      query: _query,
      sort: _sort,
    );
    if (shown.isEmpty) {
      return message(
        EmptyState(
          icon: Icons.search_off,
          title: 'No customer named "${_query.trim()}"',
          message: 'Check the spelling, or add them as a new customer.',
          actionLabel: 'Add "${_query.trim()}"',
          actionIcon: Icons.person_add_alt_1,
          onAction: () => _openAddCustomer(_query),
        ),
      );
    }

    return [
      // e.g. "7 customers · Highest balance first"
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          0,
        ),
        sliver: SliverToBoxAdapter(
          child: Text(
            '${shown.length} '
            '${shown.length == 1 ? 'customer' : 'customers'} · ${_sort.label}',
            style: AppTextStyles.label,
          ),
        ),
      ),
      // Space at the bottom so the last row isn't hidden behind the
      // "Add customer" button.
      SliverPadding(
        padding: const EdgeInsets.only(bottom: 88),
        // SliverList.builder only builds the rows you can see (lazy),
        // so long lists stay fast.
        sliver: SliverList.builder(
          itemCount: shown.length,
          itemBuilder: (context, index) {
            final Customer customer = shown[index];
            return Padding(
              // Space around each card.
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: CustomerTile(
                customer: customer,
                status: statusOf(
                  customer,
                  now: now,
                  graceDays: graceDays,
                  hasBrokenPromise: _brokenPromiseIds.contains(customer.id),
                ),
                onTap: () => _openCustomer(customer),
              ),
            );
          },
        ),
      ),
    ];
  }
}
