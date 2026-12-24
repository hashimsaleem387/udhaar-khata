import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../data/customer_repository.dart';
import '../models/customer.dart';
import '../services/customer_directory.dart';
import '../services/settings_controller.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/search_field.dart';
import '../core/utils/save_problem.dart';
import '../widgets/load_failed.dart';

/// What to do with one setting for all the chosen customers.
enum _Change { keep, shopDefault, set }

/// Due-date and reminder settings for MANY customers at once: tick the
/// customers, choose what to change, and apply. Each customer's change is
/// written to the activity log. New due days apply to NEW udhaar.
class BulkDueSettingsScreen extends StatefulWidget {
  const BulkDueSettingsScreen({super.key});

  @override
  State<BulkDueSettingsScreen> createState() => _BulkDueSettingsScreenState();
}

class _BulkDueSettingsScreenState extends State<BulkDueSettingsScreen> {
  final _days = TextEditingController();
  final _monthDay = TextEditingController();
  List<Customer> _customers = [];
  final Set<int> _selected = {};
  String _query = '';
  bool _loading = true;
  bool _failed = false;
  bool _saving = false;

  _Change _daysChange = _Change.keep;
  _Change _monthChange = _Change.keep;

  /// Null = keep; true/false = turn reminders on/off.
  bool? _reminders;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _days.dispose();
    _monthDay.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final List<Customer> all = await CustomerRepository.instance
          .getCustomers();
      if (!mounted) return;
      setState(() {
        _customers = all;
        _loading = false;
        _failed = false;
      });
    } catch (error, stack) {
      logError('Could not load customers', error, stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// A number from the box, or null if it isn't between min and max.
  int? _read(TextEditingController box, int min, int max) {
    final int? n = int.tryParse(box.text.trim());
    return n == null || n < min || n > max ? null : n;
  }

  /// What can't be applied yet, or null when everything is fine.
  String? get _problem {
    if (_selected.isEmpty) return 'Tick at least one customer';
    if (_daysChange == _Change.keep &&
        _monthChange == _Change.keep &&
        _reminders == null) {
      return 'Choose something to change';
    }
    if (_daysChange == _Change.set && _read(_days, 1, 365) == null) {
      return 'Days to pay: 1 to 365';
    }
    if (_monthChange == _Change.set && _read(_monthDay, 1, 31) == null) {
      return 'Day of the month: 1 to 31';
    }
    return null;
  }

  Future<void> _apply() async {
    if (_saving || _problem != null) return;
    final bool sure = await showConfirmDialog(
      context,
      title: 'Change ${_selected.length} customers?',
      message: 'New due days apply to new udhaar. Old udhaar keeps its date.',
      confirmText: 'Apply',
    );
    if (!sure || !mounted) return;
    setState(() => _saving = true);

    int? Function()? pick(_Change change, int? value) => switch (change) {
      _Change.keep => null,
      _Change.shopDefault => () => null,
      _Change.set => () => value,
    };
    try {
      await CustomerRepository.instance.updateManyDueSettings(
        _selected.toList(),
        defaultDueDays: pick(_daysChange, _read(_days, 1, 365)),
        fixedMonthlyDueDay: pick(_monthChange, _read(_monthDay, 1, 31)),
        remindersEnabled: _reminders,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${_selected.length} customers updated')),
      );
      Navigator.pop(context);
    } catch (error, stack) {
      logError('Could not update customers', error, stack);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Customer> shown = _customers
        .where((c) => matchesQuery(c, _query))
        .toList();
    final String? problem = _problem;
    return Scaffold(
      appBar: AppBar(title: const Text('Due settings for many')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
          ? LoadFailed(title: 'Could not load customers', onRetry: _load)
          : ListView(
              children: [
                _buildChanges(),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  child: SearchField(
                    hintText: 'Search name or phone',
                    onChanged: (t) => setState(() => _query = t),
                  ),
                ),
                CheckboxListTile(
                  title: Text(
                    '${_selected.length} selected',
                    style: AppTextStyles.bodyBold,
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                  value:
                      shown.isNotEmpty &&
                      shown.every((c) => _selected.contains(c.id)),
                  onChanged: (on) => setState(() {
                    for (final Customer c in shown) {
                      on == true
                          ? _selected.add(c.id!)
                          : _selected.remove(c.id);
                    }
                  }),
                ),
                for (final Customer c in shown)
                  CheckboxListTile(
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(c.name),
                    subtitle: Text(_describe(c)),
                    value: _selected.contains(c.id),
                    onChanged: (on) => setState(() {
                      on == true
                          ? _selected.add(c.id!)
                          : _selected.remove(c.id);
                    }),
                  ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: ElevatedButton(
            onPressed: problem == null && !_saving ? _apply : null,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            child: Text(problem ?? 'Apply to ${_selected.length}'),
          ),
        ),
      ),
    );
  }

  /// "7 days · reminders on" for one customer's current settings.
  String _describe(Customer c) {
    final int shopDays =
        SettingsController.instance.settings.globalDefaultDueDays;
    final String days = c.fixedMonthlyDueDay != null
        ? 'Pays on day ${c.fixedMonthlyDueDay}'
        : c.defaultDueDays != null
        ? '${c.defaultDueDays} days'
        : '$shopDays days (shop default)';
    return '$days · reminders ${c.remindersEnabled ? 'on' : 'off'}';
  }

  Widget _buildChanges() {
    Widget changeRow(
      String title,
      _Change value,
      ValueChanged<_Change> onChanged,
      TextEditingController box,
      String boxLabel,
      String defaultLabel,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppTextStyles.label),
          const SizedBox(height: AppSpacing.xs),
          SegmentedButton<_Change>(
            segments: [
              const ButtonSegment(value: _Change.keep, label: Text('Keep')),
              ButtonSegment(
                value: _Change.shopDefault,
                label: Text(defaultLabel),
              ),
              const ButtonSegment(value: _Change.set, label: Text('Set')),
            ],
            selected: {value},
            onSelectionChanged: (s) => onChanged(s.first),
          ),
          if (value == _Change.set)
            TextField(
              controller: box,
              decoration: InputDecoration(labelText: boxLabel),
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
              onChanged: (_) => setState(() {}),
            ),
          const SizedBox(height: AppSpacing.md),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          changeRow(
            'Days to pay',
            _daysChange,
            (c) => setState(() => _daysChange = c),
            _days,
            'Days (1 to 365)',
            'Shop default',
          ),
          changeRow(
            'Pays on a day of the month',
            _monthChange,
            (c) => setState(() => _monthChange = c),
            _monthDay,
            'Day of the month (1 to 31)',
            'None',
          ),
          DropdownButtonFormField<bool?>(
            // Long choices end with "…" instead of running off the screen.
            isExpanded: true,
            initialValue: _reminders,
            decoration: const InputDecoration(labelText: 'Reminders'),
            items: const [
              DropdownMenuItem(value: null, child: Text('Keep')),
              DropdownMenuItem(value: true, child: Text('Turn on')),
              DropdownMenuItem(value: false, child: Text('Turn off')),
            ],
            onChanged: (v) => setState(() => _reminders = v),
          ),
        ],
      ),
    );
  }
}
