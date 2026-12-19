import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'screens/home_screen.dart';
import 'services/auth_service.dart';
import 'services/privacy_controller.dart';
import 'services/screen_security.dart';
import 'services/settings_controller.dart';
import 'widgets/app_lock_gate.dart';

/// The app starts here.
Future<void> main() async {
  // Needed before using plugins (the database) before `runApp`.
  WidgetsFlutterBinding.ensureInitialized();
  // Read the settings first, so the app lock and "hide amounts" are
  // right from the very first frame.
  await SettingsController.instance.load();
  runApp(const MyApp());
}

/// The root of the app: sets the name, the theme and the first screen,
/// and looks after privacy for the whole app.
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  /// Watches the app going to the background.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _onAppHidden);
    // Turn the screenshot block on/off now and whenever it changes.
    SettingsController.instance.addListener(_applyScreenSecurity);
    _applyScreenSecurity();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    SettingsController.instance.removeListener(_applyScreenSecurity);
    super.dispose();
  }

  /// The app went to the background (home button, another app...):
  /// hide every amount straight away. The fingerprint/PIN screen also
  /// hides the app for a moment; that one is ignored.
  void _onAppHidden() {
    if (AuthService.instance.isAuthenticating) return;
    PrivacyController.instance.onAppHidden();
  }

  void _applyScreenSecurity() {
    ScreenSecurity.setEnabled(
      SettingsController.instance.settings.blockScreenshots,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // Hides the red "DEBUG" ribbon in the corner.
      debugShowCheckedModeBanner: false,
      title: 'Udhaar Khata',
      // All colours, fonts and button styles come from AppTheme.
      theme: AppTheme.light,
      // `builder` wraps EVERY screen, so the lock covers the whole app.
      builder: (context, child) =>
          AppLockGate(child: child ?? const SizedBox.shrink()),
      home: const HomeScreen(),
    );
  }
}
