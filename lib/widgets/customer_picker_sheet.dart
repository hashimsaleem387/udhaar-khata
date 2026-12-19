import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../core/utils/pakistani_phone.dart';
import '../data/customer_repository.dart';
import '../models/customer.dart';
import '../services/customer_directory.dart';
import 'customer_avatar.dart';
import 'search_field.dart';

/// Opens a list of customers with a search box; returns the one you tap,
/// or null if you close it.
Future<Customer?> showCustomerPicker(BuildContext context) {
  return showModalBottomSheet<Customer>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => const _CustomerPickerSheet(),
  );
}

class _CustomerPickerSheet extends StatefulWidget {
  const _CustomerPickerSheet();

  @override
  State<_CustomerPickerSheet> createState() => _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends State<_CustomerPickerSheet> {
  List<Customer> _customers = [];
  String _query = '';
  bool _loading = true;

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
        _customers = all;
        _loading = false;
      });
    } catch (error) {
      debugPrint('Could not load customers: $error');
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Customer> shown = _customers
        .where((c) => matchesQuery(c, _query))
        .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Column(
        children: [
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
                    itemCount: shown.length,
                    itemBuilder: (context, index) {
                      final Customer c = shown[index];
                      final String? phone = c.phone;
                      return ListTile(
                        leading: CustomerAvatar(customer: c),
                        title: Text(c.name),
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
