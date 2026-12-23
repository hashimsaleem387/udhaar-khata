import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/pakistani_phone.dart';
import '../services/sync/shop_sync.dart';
import '../widgets/sync_job.dart';

/// The first screen for someone who is not signed in.
class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CircleAvatar(
                  radius: 44,
                  backgroundColor: AppColors.primaryLight,
                  child: Icon(
                    Icons.menu_book_outlined,
                    size: 44,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Udhaar Khata',
                  style: AppTextStyles.title,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Your shop\'s udhaar, safe and on every phone. Sign in once '
                  'with internet; after that it also works offline.',
                  style: AppTextStyles.body,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xl),
                const SignInButtons(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Sign in with Google", and the phone number way when it is switched on
/// (AppConfig.phoneLogin).
class SignInButtons extends StatefulWidget {
  const SignInButtons({super.key});

  @override
  State<SignInButtons> createState() => _SignInButtonsState();
}

class _SignInButtonsState extends State<SignInButtons>
    with SyncJob<SignInButtons> {
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _code = TextEditingController();

  /// Set once the SMS was sent.
  String? _verificationId;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _google() =>
      run(() => ShopSync.instance.signIn((service) => service.google()));

  Future<void> _sendCode() async {
    final String? number = PakistaniPhone.normalize(_phone.text);
    if (number == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a mobile number like 0300 1234567'),
        ),
      );
      return;
    }
    await run(
      () => ShopSync.instance.signIn((service) async {
        final String? id = await service.sendCode(number);
        if (id == null) return true; // the phone read the SMS by itself
        if (mounted) setState(() => _verificationId = id);
        return false; // not signed in yet: the code comes next
      }),
    );
  }

  Future<void> _confirmCode() => run(
    () => ShopSync.instance.signIn((service) async {
      await service.confirmCode(_verificationId!, _code.text.trim());
      return true;
    }),
  );

  @override
  Widget build(BuildContext context) {
    if (!ShopSync.instance.isReady) {
      return Column(
        children: [
          Text(
            'Sign-in could not start on this phone. Check Google Play '
            'services, then try again.',
            style: AppTextStyles.small,
            textAlign: TextAlign.center,
          ),
          TextButton(
            onPressed: busy ? null : () => run(ShopSync.instance.retryStart),
            child: const Text('Try again'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.md),
        ],
        FilledButton.icon(
          onPressed: busy ? null : _google,
          icon: const Icon(Icons.login),
          label: const Text('Sign in with Google'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
        ),
        if (AppConfig.phoneLogin) ..._phoneWay(),
      ],
    );
  }

  List<Widget> _phoneWay() => [
    const SizedBox(height: AppSpacing.lg),
    Text('or', style: AppTextStyles.small, textAlign: TextAlign.center),
    const SizedBox(height: AppSpacing.md),
    TextField(
      controller: _phone,
      enabled: _verificationId == null,
      keyboardType: TextInputType.phone,
      decoration: const InputDecoration(
        labelText: 'Mobile number',
        hintText: '0300 1234567',
      ),
    ),
    const SizedBox(height: AppSpacing.md),
    if (_verificationId == null)
      OutlinedButton(
        onPressed: busy ? null : _sendCode,
        child: const Text('Send me a code'),
      )
    else ...[
      TextField(
        controller: _code,
        keyboardType: TextInputType.number,
        maxLength: 6,
        decoration: const InputDecoration(labelText: 'Code from the SMS'),
      ),
      OutlinedButton(
        onPressed: busy ? null : _confirmCode,
        child: const Text('Sign in'),
      ),
      TextButton(
        onPressed: busy ? null : () => setState(() => _verificationId = null),
        child: const Text('Change the number'),
      ),
    ],
  ];
}
