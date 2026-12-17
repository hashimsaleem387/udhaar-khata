import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'screens/home_screen.dart';

/// The app starts here.
void main() {
  runApp(const MyApp());
}

/// The root of the app: sets the name, the theme and the first screen.
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // Hides the red "DEBUG" ribbon in the corner.
      debugShowCheckedModeBanner: false,
      title: 'Udhaar Khata',
      // All colours, fonts and button styles come from AppTheme.
      theme: AppTheme.light,
      home: const HomeScreen(),
    );
  }
}
