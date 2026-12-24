import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/theme/app_text_styles.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/crash_guard.dart';
import 'core/utils/safe_log.dart';
import 'models/app_settings.dart';
import 'screens/root_gate.dart';
import 'services/auth_service.dart';
import 'services/background_tasks.dart';
import 'services/notification_router.dart';
import 'services/notification_service.dart';
import 'services/privacy_controller.dart';
import 'services/reminder_scheduler.dart';
import 'services/screen_security.dart';
import 'services/settings_controller.dart';
import 'services/sync/shop_sync.dart';
import 'widgets/app_lock_gate.dart';
import 'widgets/phone_width.dart';

/// Lets code without a screen of its own (a tapped notification) open
/// screens and show messages.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// The app starts here.
Future<void> main() async {
  // Needed before using plugins (the database) before `runApp`.
  WidgetsFlutterBinding.ensureInitialized();
  installCrashGuard(navigatorKey);
  // The Inter font is inside the app (assets/fonts): never download it.
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Inter',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final Future<void> fonts = _waitForFonts();
  // Which khata is open on this phone?
  await ShopSync.instance.prepare();
  // Read the settings first, so the app lock and "hide amounts" are
  // right from the very first frame.
  await SettingsController.instance.load();
  await fonts;
  runApp(const MyApp());
}

/// The Inter font is loaded while the app starts. Screens laid out before
/// it arrives can keep the wrong text widths (e.g. chip labels cut off:
/// "Overdu"), so wait for it. It is read from the app itself, at the same
/// time as the database, so this takes no extra time.
Future<void> _waitForFonts() async {
  try {
    await GoogleFonts.pendingFonts([
      AppTheme.light.textTheme,
      AppTextStyles.title,
      AppTextStyles.body,
      AppTextStyles.bodyBold,
      AppTextStyles.amountLarge,
    ]).timeout(const Duration(seconds: 3));
  } catch (error, stack) {
    logError('Fonts not ready, using the default font', error, stack);
  }
}

/// The root of the app: sets the name, the theme and the first screen,
/// and looks after privacy for the whole app.
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  /// Watches the app going to the background.
  late final AppLifecycleListener _lifecycle;

  /// Decides what a tapped notification (or its buttons) does.
  final NotificationRouter _router = NotificationRouter(navigatorKey);

  /// True while the dark look is in use.
  late bool _dark = _wantDark();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: _onAppHidden,
      onResume: _checkPromises,
    );
    // Turn the screenshot block on/off now and whenever it changes, and
    // switch light/dark when the Theme setting changes.
    SettingsController.instance.addListener(_applyScreenSecurity);
    SettingsController.instance.addListener(_applyLook);
    _applyScreenSecurity();
    // Hear when the phone itself switches light/dark.
    WidgetsBinding.instance.addObserver(this);
    // Start reminders and sync after the first frame, so the app opens
    // fast. Sync works offline; it catches up when the internet is back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startReminders();
      ShopSync.instance.start();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    SettingsController.instance.removeListener(_applyScreenSecurity);
    SettingsController.instance.removeListener(_applyLook);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The phone switched between light and dark.
  @override
  void didChangePlatformBrightness() => _applyLook();

  /// Should the app be dark right now? (Theme setting, or the phone.)
  bool _wantDark() {
    switch (SettingsController.instance.settings.theme) {
      case ThemeChoice.light:
        return false;
      case ThemeChoice.dark:
        return true;
      case ThemeChoice.phone:
        return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    }
  }

  /// Switches light/dark if needed. Many widgets take their colours
  /// straight from AppColors, so EVERY widget is asked to redraw; they
  /// keep their state (open screens, typed text, scroll position).
  void _applyLook() {
    final bool dark = _wantDark();
    if (dark == _dark || !mounted) return;
    setState(() => _dark = dark);
    void redraw(Element element) {
      element.markNeedsBuild();
      element.visitChildren(redraw);
    }

    (context as Element).visitChildren(redraw);
  }

  /// Sets up notifications (Android only; does nothing on the web):
  /// 1. listen for taps on notifications and their buttons
  /// 2. keep planned notifications in step with the database
  /// 3. check promises now (kept? broken?) and once a day in the background
  /// 4. if a notification opened the app, act on it
  /// On the web only step 3 runs (promises and the "Due today" list).
  Future<void> _startReminders() async {
    if (!NotificationService.isSupported) return _checkPromises();
    try {
      final NotificationService notifications = NotificationService.instance;
      notifications.onResponse = _router.handle;
      await notifications.init();
      ReminderScheduler.instance.start();
      await _checkPromises();
      await registerDailyCheck();
      final launch = await notifications.launchResponse();
      if (launch != null) await _router.handle(launch);
    } catch (error, stack) {
      logError('Could not start reminders', error, stack);
    }
  }

  /// Marks promises kept/broken, plans today's automatic reminders and
  /// the notifications. Runs on app open and every time you come back.
  Future<void> _checkPromises() async {
    try {
      await runDailyCheck(notify: false);
    } catch (error, stack) {
      logError('Promise check failed', error, stack);
    }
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
      navigatorKey: navigatorKey,
      // Hides the red "DEBUG" ribbon in the corner.
      debugShowCheckedModeBanner: false,
      title: 'Udhaar Khata',
      // All colours, fonts and button styles come from AppTheme (light
      // or dark).
      theme: AppTheme.forDark(_dark),
      // `builder` wraps EVERY screen: the lock covers the whole app, and on
      // a wide screen the app keeps a phone width (PhoneWidth).
      builder: (context, child) => AppLockGate(
        child: PhoneWidth(child: child ?? const SizedBox.shrink()),
      ),
      home: const RootGate(),
    );
  }
}
