import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/pakistani_phone.dart';
import '../models/shop_info.dart';
import '../services/sync/shop_sync.dart';
import '../widgets/shop_logo.dart';
import '../widgets/sync_job.dart';
import '../core/utils/safe_log.dart';

/// Makes a new shop, or changes the details of [shop] (owner only).
class ShopFormScreen extends StatefulWidget {
  final ShopInfo? shop;

  const ShopFormScreen({super.key, this.shop});

  @override
  State<ShopFormScreen> createState() => _ShopFormScreenState();
}

class _ShopFormScreenState extends State<ShopFormScreen>
    with SyncJob<ShopFormScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _owner;
  late final TextEditingController _phone;
  late final TextEditingController _city;
  late String _logo;

  bool get _isNew => widget.shop == null;

  @override
  void initState() {
    super.initState();
    final ShopInfo? s = widget.shop;
    _name = TextEditingController(text: s?.name ?? '');
    _owner = TextEditingController(
      text: s?.ownerName ?? ShopSync.instance.user?.displayName ?? '',
    );
    _phone = TextEditingController(
      text: s == null || s.phone.isEmpty ? '' : PakistaniPhone.display(s.phone),
    );
    _city = TextEditingController(text: s?.city ?? '');
    _logo = s?.logo ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _owner.dispose();
    _phone.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _pickLogo() => run(() async {
    final PlatformFile? file = await FilePicker.pickFile(
      dialogTitle: 'Choose a logo',
      type: FileType.image,
    );
    if (file == null) return;
    final String logo;
    try {
      logo = await smallLogo(await file.readAsBytes());
    } catch (error, stack) {
      logError('Shop logo', error, stack);
      throw const ShopSyncException(
        'This picture can\'t be used. Please choose another one.',
      );
    }
    if (mounted) setState(() => _logo = logo);
  });

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final ShopInfo details = (widget.shop ?? const ShopInfo(id: '', name: ''))
        .copyWith(
          name: _name.text.trim(),
          ownerName: _owner.text.trim(),
          phone: PakistaniPhone.normalize(_phone.text)!,
          city: _city.text.trim(),
          logo: _logo,
        );
    final NavigatorState navigator = Navigator.of(context);
    final bool ok = await run(
      () => _isNew
          ? ShopSync.instance.createShop(details)
          : ShopSync.instance.updateShop(details),
    );
    // A new shop opens by itself (and closes this screen).
    if (ok && !_isNew && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    String? required(String? v, String message) =>
        (v?.trim().isEmpty ?? true) ? message : null;
    const SizedBox gap = SizedBox(height: AppSpacing.md);
    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'Create a shop' : 'Edit shop')),
      body: withSpinner(
        Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              Center(
                child: ShopLogo(
                  shop: ShopInfo(id: '', name: _name.text, logo: _logo),
                  radius: 40,
                ),
              ),
              Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: busy ? null : _pickLogo,
                      icon: const Icon(Icons.image_outlined),
                      label: Text(
                        _logo.isEmpty ? 'Add a logo (optional)' : 'Change logo',
                      ),
                    ),
                    if (_logo.isNotEmpty)
                      TextButton(
                        onPressed: () => setState(() => _logo = ''),
                        child: const Text('Remove'),
                      ),
                  ],
                ),
              ),
              gap,
              TextFormField(
                key: const Key('shop-name'),
                controller: _name,
                maxLength: 60,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Shop name',
                  counterText: '',
                ),
                validator: (v) => required(v, 'Enter the shop name'),
              ),
              gap,
              TextFormField(
                key: const Key('shop-owner'),
                controller: _owner,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Owner name',
                  counterText: '',
                ),
                validator: (v) => required(v, 'Enter the owner\'s name'),
              ),
              gap,
              TextFormField(
                key: const Key('shop-phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Shop phone',
                  hintText: '0300 1234567',
                ),
                validator: (v) => PakistaniPhone.isValid(v ?? '')
                    ? null
                    : 'Enter a mobile number like 0300 1234567',
              ),
              gap,
              TextFormField(
                key: const Key('shop-city'),
                controller: _city,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'City',
                  counterText: '',
                ),
                validator: (v) => required(v, 'Enter the city'),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'The shop name and phone are used in reminder messages.',
                style: AppTextStyles.small,
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: busy ? null : _save,
                style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
                child: Text(_isNew ? 'Create shop' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Makes any picture small enough to keep with the shop's details: at
/// most 160 dots wide, as text. (So no paid file storage is needed.)
Future<String> smallLogo(Uint8List picture) async {
  const int mostLetters = 140000; // the cloud accepts 150,000
  for (final int width in [160, 96]) {
    final ui.Codec codec = await ui.instantiateImageCodec(
      picture,
      targetWidth: width,
    );
    final ui.Image image = (await codec.getNextFrame()).image;
    final ByteData? png = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    image.dispose();
    codec.dispose();
    if (png == null) continue;
    final String text = base64Encode(png.buffer.asUint8List());
    if (text.length <= mostLetters) return text;
  }
  throw const FormatException('The picture is too big');
}
