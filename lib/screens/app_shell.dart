import 'package:flutter/material.dart';

import '../services/customer_directory.dart';
import 'analytics_screen.dart';
import 'customers_directory_screen.dart';
import 'home_screen.dart';
import 'reminders_screen.dart';
import 'settings_screen.dart';

/// The frame around the whole app: the bottom bar with
/// Home · Customers · Reminders · Analytics · Settings.
///
/// An IndexedStack keeps every opened tab alive, so switching tabs keeps your
/// place (search text, scroll position) instead of starting over.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const int _homeTab = 0;
  static const int _customersTab = 1;

  int _tab = _homeTab;

  /// Tabs opened so far. The others are not built (and read nothing)
  /// until they are needed, so the app opens faster.
  final Set<int> _opened = {_homeTab};

  /// Lets Home ask the Customers tab to show one filter.
  final ValueNotifier<CustomerFilter?> _filterRequest = ValueNotifier(null);

  @override
  void dispose() {
    _filterRequest.dispose();
    super.dispose();
  }

  /// Jumps to the Customers tab with a filter already chosen.
  void _openCustomers(CustomerFilter filter) {
    _filterRequest.value = filter;
    _show(_customersTab);
  }

  void _show(int tab) => setState(() {
    _tab = tab;
    _opened.add(tab);
  });

  @override
  Widget build(BuildContext context) {
    // The Android back button on another tab goes back to Home first,
    // instead of closing the app.
    return PopScope(
      canPop: _tab == _homeTab,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _tab = _homeTab);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [
            // HeroMode: only the tab on screen takes part in the "flying
            // avatar" animation. (Home and Customers both show the same
            // customer; two flying circles with one name would clash.)
            for (final (int i, Widget tab) in [
              HomeScreen(onOpenCustomers: _openCustomers),
              CustomersDirectoryScreen(filterRequest: _filterRequest),
              const RemindersScreen(),
              const AnalyticsScreen(),
              const SettingsScreen(),
            ].indexed)
              // TickerMode: a hidden tab knows it is hidden.
              if (_opened.contains(i))
                TickerMode(
                  enabled: i == _tab,
                  child: HeroMode(enabled: i == _tab, child: tab),
                )
              else
                const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _show,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline),
              selectedIcon: Icon(Icons.people),
              label: 'Customers',
            ),
            NavigationDestination(
              icon: Icon(Icons.notifications_outlined),
              selectedIcon: Icon(Icons.notifications),
              label: 'Reminders',
            ),
            NavigationDestination(
              icon: Icon(Icons.insights_outlined),
              selectedIcon: Icon(Icons.insights),
              label: 'Analytics',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
