import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/pakistani_phone.dart';
import '../models/app_settings.dart';
import '../services/settings_controller.dart';
import '../services/sync/shop_sync.dart';
import '../core/utils/save_problem.dart';

/// Your shop's name, phone and payment details. They fill the
/// {shop_name}, {shop_phone} and {payment_info} parts of reminders.
class ShopDetailsScreen extends StatefulWidget {
  const ShopDetailsScreen({super.key});

  @override
  State<ShopDetailsScreen> createState() => _ShopDetailsScreenState();
}

class _ShopDetailsScreenState extends State<ShopDetailsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _payment;
  bool _saving = false;

  /// In a shop, the name and phone are the shop's (the same on every
  /// phone): the owner changes them in Shop & staff.
  final bool _inShop = ShopSync.instance.inShop;

  @override
  void initState() {
    super.initState();
    final AppSettings s = SettingsController.instance.settings;
    _name = TextEditingController(text: s.shopName);
    _phone = TextEditingController(
      text: s.shopPhone.isEmpty ? '' : PakistaniPhone.display(s.shopPhone),
    );
    _payment = TextEditingController(text: s.paymentInfo);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _payment.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final String phone = _phone.text.trim();
    final AppSettings updated = SettingsController.instance.settings.copyWith(
      shopName: _name.text.trim(),
      // Saved like customer phones ("+923001234567"); a landline that
      // can't be read is kept as typed.
      shopPhone: phone.isEmpty ? '' : PakistaniPhone.normalize(phone) ?? phone,
      paymentInfo: _payment.text.trim(),
    );
    try {
      await SettingsController.instance.update(updated);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Shop details saved')));
      Navigator.pop(context);
    } catch (error, stack) {
      logError('Could not save shop details', error, stack);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Shop details')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            TextFormField(
              controller: _name,
              enabled: !_inShop,
              decoration: const InputDecoration(labelText: 'Shop name'),
              textCapitalization: TextCapitalization.words,
              validator: (v) =>
                  (v?.trim().isEmpty ?? true) ? 'Enter the shop name' : null,
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _phone,
              enabled: !_inShop,
              decoration: const InputDecoration(
                labelText: 'Shop phone (optional)',
                hintText: '0300 1234567',
              ),
              keyboardType: TextInputType.phone,
            ),
            if (_inShop) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'The owner changes the name and phone in Settings → Shop & '
                'staff.',
                style: AppTextStyles.small,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _payment,
              decoration: const InputDecoration(
                labelText: 'Payment details (optional)',
                hintText: 'Easypaisa 0300 1234567 · account title',
              ),
              maxLines: 2,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Used in reminder messages. Empty details are simply left out '
              'of the message.',
              style: AppTextStyles.small,
            ),
            const SizedBox(height: AppSpacing.lg),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
