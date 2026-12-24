import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/pakistani_phone.dart';
import '../data/customer_repository.dart';
import '../models/customer.dart';
import '../screens/customer_form_screen.dart';
import '../services/customer_directory.dart';
import '../services/quick_amount.dart';
import 'customer_avatar.dart';
import 'search_field.dart';
import 'load_failed.dart';

/// Opens a list of customers with a search box; returns the one you tap,
/// or null if you close it. With `recentFirst`, the customers with the
/// latest entries come first (Quick add); otherwise A to Z.
///
/// With `allowAddNew`, the list starts with "+ Add new customer", and a
/// search that finds nobody offers "Add 'Asif' as new customer". The
/// new customer is saved and returned like a tapped one.
Future<Customer?> showCustomerPicker(
  BuildContext context, {
  bool recentFirst = false,
  bool allowAddNew = false,
  String? title,
}) {
  return showModalBottomSheet<Customer>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _CustomerPickerSheet(
      recentFirst: recentFirst,
      allowAddNew: allowAddNew,
      title: title,
    ),
  );
}

class _CustomerPickerSheet extends StatefulWidget {
  final bool recentFirst;
  final bool allowAddNew;
  final String? title;

  const _CustomerPickerSheet({
    required this.recentFirst,
    required this.allowAddNew,
    this.title,
  });

  @override
  State<_CustomerPickerSheet> createState() => _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends State<_CustomerPickerSheet> {
  List<Customer> _customers = [];
  String _query = '';
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final List<Customer> all = await CustomerRepository.instance
          .getCustomers();
      if (!mounted) return;
      setState(() {
        _customers = widget.recentFirst ? sortRecentFirst(all) : all;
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

  /// Opens the Add customer form (filled in from the search) and, once
  /// saved, closes the picker with the new customer.
  Future<void> _addNew(String search) async {
    final prefill = newCustomerPrefill(search);
    final Customer? created = await Navigator.push<Customer>(
      context,
      MaterialPageRoute(
        builder: (context) => CustomerFormScreen(
          initialName: prefill.name,
          initialPhone: prefill.phone,
          returnNewCustomer: true,
        ),
      ),
    );
    if (created == null || !mounted) return;
    Navigator.pop(context, created);
  }

  @override
  Widget build(BuildContext context) {
    final List<Customer> shown = _customers
        .where((c) => matchesQuery(c, _query))
        .toList();
    final String typed = _query.trim();
    // "Add 'Asif' as new customer" when the search finds nobody.
    final bool offerTyped =
        widget.allowAddNew && !_loading && typed.isNotEmpty && shown.isEmpty;
    // The extra rows at the top of the list.
    final List<Widget> top = [
      if (widget.allowAddNew && !offerTyped)
        _AddRow(text: 'Add new customer', onTap: () => _addNew(typed)),
      if (offerTyped)
        _AddRow(
          text: "Add '$typed' as new customer",
          onTap: () => _addNew(typed),
        ),
    ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Column(
        children: [
          if (widget.title != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(widget.title!, style: AppTextStyles.heading),
            ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: SearchField(
              hintText: 'Search name or phone',
              onChanged: (text) => setState(() => _query = text),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: top.length + shown.length + (_failed ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index < top.length) return top[index];
                      if (_failed) {
                        return LoadFailed(
                          title: 'Could not load customers',
                          onRetry: _load,
                        );
                      }
                      final Customer c = shown[index - top.length];
                      final String? phone = c.phone;
                      return ListTile(
                        leading: CustomerAvatar(customer: c),
                        title: Text(
                          c.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          phone == null
                              ? 'No phone'
                              : PakistaniPhone.display(phone),
                        ),
                        onTap: () => Navigator.pop(context, c),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// "+ Add new customer" (or "Add 'Asif' as new customer").
class _AddRow extends StatelessWidget {
  final String text;
  final VoidCallback onTap;

  const _AddRow({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: AppColors.primaryLight,
        child: Icon(Icons.person_add_alt_1, color: AppColors.primary),
      ),
      title: Text(
        text,
        style: AppTextStyles.bodyBold.copyWith(color: AppColors.primary),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: onTap,
    );
  }
}

/// Most recent entry first; customers with no entries last, A to Z.
List<Customer> sortRecentFirst(List<Customer> all) => recentFirst(
  all,
  lastActivity: (c) => c.lastActivityAt,
  name: (c) => c.name,
);
